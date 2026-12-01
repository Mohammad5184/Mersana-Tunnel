# Mersana-Tunnel

**MTUN Standalone v0.1 — private SSH Layer 3 link**

An independent installer for an authenticated, point-to-point IPv4 link between two authorized Ubuntu hosts using OpenSSH TUN interfaces.

![Installer menu preview](assets/installer-menu.svg)

*Illustrated preview of the installer menu, not a screenshot of a completed installation.*

## Features

- Dedicated SSH listener and ED25519 key authentication.
- Explicit host-key verification and configurable private IPv4 subnet, TUN number, MTU and listener port.
- Persistent systemd services with automatic client reconnection.
- Interactive status checks and peer ping.
- No changes to the default route, IP forwarding, NAT, existing firewall rules or management SSH configuration.

## Requirements

- Two authorized Ubuntu 22.04 or 24.04 hosts with root access and systemd.
- A working `/dev/net/tun` device on both hosts.
- Bash, curl and an interactive terminal. The installer offers to install missing runtime dependencies using apt.
- An unused RFC1918 /30 subnet that does not overlap existing routes.
- An available listener TCP port that the client is authorized to reach under the existing network policy.

## Installation

### Quick start

Run the same command in a root Bash shell on each host:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Mohammad5184/Mersana-Tunnel/main/install.sh)
```

If you are not already root, enter a root shell with `sudo -i` first. The command opens the interactive installer directly. It retrieves the current `main` version, so review the script before running it with root privileges.

### Install after reviewing the script

```bash
curl -fsSL https://raw.githubusercontent.com/Mohammad5184/Mersana-Tunnel/main/install.sh -o install.sh
less install.sh
sudo bash install.sh
```

### Installer menu

| Option | Purpose |
| --- | --- |
| 1 — Client | Initiate the SSH peer connection and generate the client public key. Start here. |
| 2 — Listener | Configure the dedicated SSH listener and authorize the client key. |
| 3 — Status and peer ping | Check service status and reachability of the private peer. |
| 4 — Remove managed services | Stop and remove the managed link services. Keep the dedicated account and keys. |

### Configure the two private peers

1. Open administrative terminals on both hosts. Run the installer on the initiating host and select **1 — Client**. Copy the displayed ED25519 **public** key, leaving that installer open.
2. On the other host, run the installer and select **2 — Listener**. Enter the requested link parameters, the client's source IPv4 address as seen by the listener, and the client public key.
3. The listener creates its dedicated SSH service and prints its host public key and fingerprint. Transfer that public key using a trusted administrative channel.
4. Return to the waiting client installer. Enter the matching TUN number, MTU and port, the complementary private addresses, the reachable listener IPv4 address and the verified listener host public key.
5. Allow both installers to finish. Run the status check on both hosts once the link is configured. If the listener's initial check finishes before the client is ready, rerun the check.

Never copy a private key between hosts or disable host-key verification.

## Check status

Run the quick-start command and select option **3**, or use the downloaded script:

```bash
sudo bash install.sh status
```

The installer checks its services and attempts three ICMP echo requests to the private peer. Its result is one of:

```text
SUCCESS: Private Layer 3 peer reachable.
NOT CONNECTED: Peer ping or service check failed.
```

On failure, inspect the service journal indicated by the installer. A successful peer ping confirms private connectivity at the time of the test, not application throughput or long-term stability.

## Remove

Select option **4** and enter `REMOVE` when prompted. Alternatively, use `sudo bash install.sh remove` with the downloaded script. Managed services and runtime configuration are removed; the dedicated account and keys are intentionally retained.

## Version and limitations

**v0.1 — baseline preview.** The Bash syntax check passed, but a complete installation on two clean Ubuntu VMs has not yet been verified. The menu image is illustrative.

MTUN provides private peer connectivity only. Application configuration and additional network policy are outside its scope. SSH transports IP packets over TCP, so head-of-line blocking and throughput limitations may occur.

Never commit private keys, credentials or host-specific runtime configuration.
