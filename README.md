# Mersana-Tunnel

MTUN Standalone v0.1 is an experimental, independent private IPv4 link between two authorized Ubuntu hosts using OpenSSH point-to-point TUN interfaces.

## Scope

- Ubuntu 22.04 or 24.04, systemd and /dev/net/tun
- Dedicated SSH listener and ED25519 authentication
- Explicit host-key verification, configurable private /30 and MTU
- Persistent systemd services, automatic client reconnect and peer ping
- No default-route, forwarding, NAT, firewall or management-SSH configuration changes

## Installation

Download and review install.sh, then run it with sudo bash install.sh on each host.
Start the client installer first to obtain its public key. Run the listener installer on the other host and supply that public key. Return the listener host public key to the waiting client via a trusted channel. Choose matching tunnel numbers, MTU and TCP ports, and complementary addresses in an unused RFC1918 /30. The listener port must be permitted by the existing authorized network policy.

Run sudo bash install.sh status on both hosts to check the private link. The listener may report NOT CONNECTED if the client has not completed installation yet; rerun status after both sides are configured. Run sudo bash install.sh remove to remove managed services while retaining the dedicated account and keys.

## Status

Baseline preview: the installer has not yet completed end-to-end validation on two clean Ubuntu VMs. It establishes private peer connectivity only; applications and additional network policy are outside its scope. SSH transports IP packets over TCP, with the corresponding performance limitations.

Never commit private keys, credentials or host-specific runtime configuration.
