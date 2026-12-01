#!/usr/bin/env bash
# MTUN Standalone v0.1.1 Preview - private IPv4 peer-to-peer link, Ubuntu 22.04/24.04/26.04.
# No default-route, forwarding, NAT, firewall or management-sshd changes.
set -Eeuo pipefail
umask 077
BASE=/etc/mtun-peer
HOME_DIR=/var/lib/mtun-peer
ACCOUNT=mtun-peer
UNIT=/etc/systemd/system
IFUNIT=mtun-peer-interface.service
SERVERUNIT=mtun-peer-listener.service
CLIENTUNIT=mtun-peer-client.service
die() { echo "ERROR: $*" >&2; exit 1; }
trap 'echo "FAILED at line $LINENO. Inspect the relevant service journal." >&2' ERR
[ "$(id -u)" = 0 ] || die "Run with sudo."
ask() {
    local ans
    read -r -p "$1 [$2]: " ans </dev/tty
    printf '%s\n' "${ans:-$2}"
}
num() {
    [[ "$1" =~ ^[0-9]{1,5}$ ]] || die "Invalid number: $1"
    local n=$((10#$1))
    (( n >= $2 && n <= $3 )) || die "Number out of range: $1"
    printf '%s\n' "$n"
}
ipv4() {
    python3 - "$1" <<'PY'
import ipaddress, sys
a = ipaddress.IPv4Address(sys.argv[1])
if a.is_unspecified or a.is_multicast or a.is_loopback or a.is_link_local or a.is_reserved:
    raise SystemExit("Use a unicast IPv4 address.")
print(a)
PY
}
keycheck() {
    local typ blob rest tmp
    read -r typ blob rest <<<"$1"
    [[ "$typ" == ssh-ed25519 && "$blob" =~ ^[A-Za-z0-9+/]+={0,2}$ ]] ||
        die "Expected an ED25519 public key, not a private key."
    tmp=$(mktemp)
    printf '%s %s\n' "$typ" "$blob" > "$tmp"
    if ! ssh-keygen -lf "$tmp" >/dev/null; then
        rm -f "$tmp"; die "Invalid public key."
    fi
    rm -f "$tmp"
    printf '%s %s\n' "$typ" "$blob"
}
status_link() {
    [ -f "$BASE/state" ] || die "No configured link."
    local role dev localip peer port unit
    read -r role dev localip peer port < "$BASE/state"
    unit=$CLIENTUNIT
    [ "$role" != listener ] || unit=$SERVERUNIT
    echo "Role: $role | Interface: $dev | Local: $localip | Peer: $peer"
    systemctl is-enabled "$IFUNIT" "$unit" || true
    if systemctl is-active --quiet "$IFUNIT" "$unit" &&
       systemctl is-active --quiet "$IFUNIT" &&
       systemctl is-active --quiet "$unit" &&
       ping -4 -I "$dev" -c 3 -W 2 "$peer"; then
        echo "SUCCESS: Private Layer 3 peer reachable."
        return 0
    fi
    echo "NOT CONNECTED: Peer ping or service check failed."
    echo "Inspect: journalctl -u $unit -u $IFUNIT -n 50 --no-pager"
    return 2
}
action=${1:-}
if [ -z "$action" ]; then
    echo "MTUN Standalone v0.1.1 Preview"
    echo "1) Client (initiates SSH; run first to obtain public key)"
    echo "2) Listener (accepts SSH)"
    echo "3) Status and peer ping"
    echo "4) Remove managed services (retain keys/account)"
    action=$(ask "Select 1-4" 3)
fi
case "$action" in
    1|client) role=client ;;
    2|listener) role=listener ;;
    3|status) status_link; exit $? ;;
    4|remove)
        [ -f "$BASE/managed" ] || die "No managed installation."
        [ "$(ask "Type REMOVE to stop and remove the link" NO)" = REMOVE ] || exit 0
        for u in "$CLIENTUNIT" "$SERVERUNIT" "$IFUNIT"; do
            systemctl disable --now "$u" 2>/dev/null || true
            rm -f "$UNIT/$u"
        done
        rm -f "$BASE/state" "$BASE/ifup.sh" "$BASE/sshd_config" \
            "$BASE/authorized_keys" "$BASE/known_hosts"
        systemctl daemon-reload
        echo "Managed services removed. Keys and dedicated account retained."
        exit 0 ;;
    *) die "Choose client, listener, status, or remove." ;;
esac

. /etc/os-release
[ "$ID" = ubuntu ] || die "Ubuntu required."
case "$VERSION_ID" in
    22.04|24.04) ;;
    26.04) echo "Ubuntu 26.04 detected: experimental compatibility preview." ;;
    *) die "Target releases: Ubuntu 22.04 / 24.04 / 26.04." ;;
esac
echo "Detected Ubuntu $VERSION_ID"
[ "$(ps -p 1 -o comm=)" = systemd ] || die "systemd required."
[ -c /dev/net/tun ] || die "/dev/net/tun unavailable. Ask your VM provider."
[ ! -f "$BASE/state" ] || die "Link already configured. Use status or remove."

# Install only missing prerequisites. Existing administrative SSH is not edited.
packages=()
command -v ip >/dev/null || packages+=(iproute2)
command -v ping >/dev/null || packages+=(iputils-ping)
command -v python3 >/dev/null || packages+=(python3)
command -v ssh >/dev/null && command -v ssh-keygen >/dev/null || packages+=(openssh-client)
if [ "$role" = listener ] && [ ! -x /usr/sbin/sshd ]; then packages+=(openssh-server); fi
if [ "${#packages[@]}" -gt 0 ]; then
    echo "Missing packages: ${packages[*]}"
    [ "$(ask "Install packages using apt? (yes/no)" yes)" = yes ] || die "Dependencies required."
    apt-get update
    apt-get install -y "${packages[@]}"
fi
if getent passwd "$ACCOUNT" >/dev/null; then
    [ -f "$BASE/managed" ] || die "Dedicated account name already in use."
    [ "$(getent passwd "$ACCOUNT" | cut -d: -f6)" = "$HOME_DIR" ] ||
        die "Unexpected existing account home."
else
    useradd --system --user-group --no-create-home --home-dir "$HOME_DIR" \
        --shell /usr/sbin/nologin "$ACCOUNT"
fi
install -d -m 0755 -o root -g root "$BASE"
touch "$BASE/managed"
install -d -m 0700 -o "$ACCOUNT" -g "$ACCOUNT" "$HOME_DIR"
if [ "$role" = client ]; then
    if [ ! -f "$HOME_DIR/id_ed25519" ]; then
        runuser -u "$ACCOUNT" -- ssh-keygen -q -t ed25519 -N '' \
            -f "$HOME_DIR/id_ed25519" -C mtun-private-peer
    fi
    echo "=== CLIENT PUBLIC KEY (copy to listener; never share private key) ==="
    cat "$HOME_DIR/id_ed25519.pub"
    echo "Now run the installer in listener mode on the other server."
fi

idnum=$(num "$(ask 'TUN number (same on both hosts)' 77)" 0 9999)
dev=tun$idnum
mtu=$(num "$(ask 'MTU (same on both hosts)' 1400)" 1280 1500)
port=$(num "$(ask 'Dedicated listener TCP port' 2222)" 1 65535)
if [ "$role" = listener ]; then
    localip=$(ipv4 "$(ask 'Local private tunnel IPv4' 10.250.77.1)")
    peer=$(ipv4 "$(ask 'Remote private tunnel IPv4' 10.250.77.2)")
    allowed=$(ipv4 "$(ask 'Client source IPv4 as seen by this server' '')")
    clientkey=$(keycheck "$(ask 'Paste client ED25519 PUBLIC key' '')")
    if ss -Hlnpt "sport = :$port" | grep -q .; then die "TCP port already in use."; fi
else
    localip=$(ipv4 "$(ask 'Local private tunnel IPv4' 10.250.77.2)")
    peer=$(ipv4 "$(ask 'Remote private tunnel IPv4' 10.250.77.1)")
    endpoint=$(ipv4 "$(ask 'Listener reachable IPv4' '')")
    hostkey=$(keycheck "$(ask 'Paste listener HOST PUBLIC key from trusted console' '')")
fi
ip link show dev "$dev" >/dev/null 2>&1 && die "$dev already exists."
for u in "$IFUNIT" "$SERVERUNIT" "$CLIENTUNIT"; do
    [ ! -e "$UNIT/$u" ] || die "Unit already exists: $u"
done

# A new, non-overlapping RFC1918 /30 is required.
python3 - "$localip" "$peer" <<'PY'
import ipaddress as i, json, subprocess, sys
a, b = map(i.IPv4Address, sys.argv[1:])
n = i.IPv4Network(f"{a}/30", strict=False)
private = [i.IPv4Network(x) for x in ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")]
if not any(n.subnet_of(x) for x in private) or a == b or set(n.hosts()) != {a,b}:
    raise SystemExit("Addresses must be the two usable hosts of one RFC1918 /30.")
for r in json.loads(subprocess.check_output(["ip","-j","-4","route","show","table","all"])):
    d = r.get("dst", "default")
    if d in ("default","0.0.0.0/0"):
        continue
    try:
        existing = i.IPv4Network(d, strict=False)
    except ValueError:
        continue
    if n.overlaps(existing):
        raise SystemExit(f"Tunnel subnet overlaps existing route {existing}.")
print("Private subnet check OK:", n)
PY

# Private interface lifecycle, no forwarding/NAT.
cat > "$BASE/ifup.sh" <<EOF
#!/bin/bash
set -Eeuo pipefail
/usr/sbin/ip tuntap add dev $dev mode tun user $ACCOUNT
trap '/usr/sbin/ip link del dev $dev || true' ERR
/usr/sbin/ip addr add $localip/30 dev $dev
/usr/sbin/ip link set dev $dev mtu $mtu up
EOF
chmod 0755 "$BASE/ifup.sh"
cat > "$UNIT/$IFUNIT" <<EOF
[Unit]
Description=MTUN Private Peer Interface
After=network-online.target
Wants=network-online.target
[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=$BASE/ifup.sh
ExecStop=/usr/sbin/ip link del dev $dev
[Install]
WantedBy=multi-user.target
EOF

if [ "$role" = listener ]; then
    [ -f "$BASE/host_ed25519" ] ||
        ssh-keygen -q -t ed25519 -N '' -f "$BASE/host_ed25519" -C mtun-private-listener
    printf 'from="%s",tunnel="%s",no-agent-forwarding,no-port-forwarding,no-pty,no-user-rc,no-X11-forwarding %s\n' \
        "$allowed" "$idnum" "$clientkey" > "$BASE/authorized_keys"
    chmod 0644 "$BASE/authorized_keys"
    cat > "$BASE/sshd_config" <<EOF
Port $port
AddressFamily inet
ListenAddress 0.0.0.0
HostKey $BASE/host_ed25519
PidFile /run/mtun-peer-sshd.pid
AuthorizedKeysFile $BASE/authorized_keys
AllowUsers $ACCOUNT
StrictModes yes
UsePAM yes
PubkeyAuthentication yes
AuthenticationMethods publickey
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin no
AllowTcpForwarding no
AllowStreamLocalForwarding no
AllowAgentForwarding no
X11Forwarding no
PermitTTY no
PermitUserRC no
MaxSessions 0
PermitTunnel point-to-point
ClientAliveInterval 15
ClientAliveCountMax 3
LogLevel VERBOSE
EOF
    install -d -m 0755 -o root -g root /run/sshd
    /usr/sbin/sshd -t -f "$BASE/sshd_config"
    cat > "$UNIT/$SERVERUNIT" <<EOF
[Unit]
Description=MTUN Dedicated Private SSH Listener
Requires=$IFUNIT
After=$IFUNIT
StartLimitIntervalSec=0
[Service]
Type=simple
ExecStartPre=/usr/bin/install -d -m 0755 -o root -g root /run/sshd
ExecStart=/usr/sbin/sshd -D -e -f $BASE/sshd_config
Restart=on-failure
RestartSec=15
[Install]
WantedBy=multi-user.target
EOF
    unit=$SERVERUNIT
else
    printf '[%s]:%s %s\n' "$endpoint" "$port" "$hostkey" > "$BASE/known_hosts"
    # OpenSSH uses the bare hostname in known_hosts for port 22.
    if [ "$port" = 22 ]; then printf '%s %s\n' "$endpoint" "$hostkey" > "$BASE/known_hosts"; fi
    chmod 0644 "$BASE/known_hosts"
    cat > "$UNIT/$CLIENTUNIT" <<EOF
[Unit]
Description=MTUN Private SSH Peer Client
Requires=$IFUNIT
After=$IFUNIT
StartLimitIntervalSec=0
[Service]
Type=simple
User=$ACCOUNT
NoNewPrivileges=yes
ExecStart=/usr/bin/ssh -F /dev/null -4 -NT -p $port -i $HOME_DIR/id_ed25519 -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile=$BASE/known_hosts -o GlobalKnownHostsFile=/dev/null -o HostKeyAlgorithms=ssh-ed25519 -o ExitOnForwardFailure=yes -o ConnectTimeout=10 -o ServerAliveInterval=15 -o ServerAliveCountMax=3 -o Tunnel=point-to-point -w $idnum:$idnum $ACCOUNT@$endpoint
Restart=always
RestartSec=15
[Install]
WantedBy=multi-user.target
EOF
    unit=$CLIENTUNIT
fi
printf '%s %s %s %s %s\n' "$role" "$dev" "$localip" "$peer" "$port" > "$BASE/state"
systemctl daemon-reload
systemd-analyze verify "$UNIT/$IFUNIT" "$UNIT/$unit"
systemctl enable --now "$IFUNIT" "$unit"

if [ "$role" = listener ]; then
    echo "=== LISTENER HOST PUBLIC KEY (copy using trusted console) ==="
    cat "$BASE/host_ed25519.pub"
    ssh-keygen -lf "$BASE/host_ed25519.pub"
    echo "Listener TCP port: $port | Allowed client source: $allowed"
    echo "Use the existing authorized network/firewall policy for this port."
    echo "Finish the client installer now."
fi
echo "Waiting up to 120 seconds for the private peer..."
for ((n=0; n<40; n++)); do
    if ping -4 -I "$dev" -c 1 -W 2 "$peer" >/dev/null 2>&1; then
        status_link
        exit $?
    fi
    sleep 1
done
status_link
