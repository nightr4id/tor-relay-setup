<p align="center">
  <img src="banner.png" alt="Tor Relay Setup" width="100%">
</p>

<h1 align="center">Tor Relay Setup</h1>

<p align="center">
  An interactive Bash installer for configuring a Tor relay on supported Linux systems.
</p>

<p align="center">
  <strong>Middle Relay · Guard Candidate · Exit Relay · Health Check</strong>
</p>

## Overview

`tor-relay-setup.sh` automates the installation and basic configuration of a Tor relay. It prompts for the relay profile and settings, installs Tor using the system package manager, writes and validates `torrc`, applies a firewall rule when a supported firewall is already active, and starts the Tor systemd service.

It also provides a health-check mode for an existing installation.

## Features

- Interactive selection of Middle, Guard Candidate, or Exit relay profile
- Tor installation using the detected package manager
- Basic relay configuration, including nickname, contact address, ORPort, bandwidth, and monthly traffic accounting
- Configuration validation with `tor --verify-config`
- UFW and firewalld rule handling when either firewall is active
- Optional 1 GiB swap creation when the conditions in the script are met
- `--check` mode for configuration and service health checks
- Setup log written to `/var/log/tor-relay-setup.log`

## Supported systems

The installer contains package-manager support for these Linux distribution families:

- Debian and Ubuntu (including Debian/Ubuntu derivatives)
- Fedora and RHEL-compatible distributions (including Rocky Linux, AlmaLinux, CentOS, and Oracle Linux)
- Arch Linux and derivatives (including Manjaro and EndeavourOS)
- Void Linux (the script also requires `systemd`; standard Void installations generally use runit, so this is not a standard supported setup)

**Important:** The script requires `systemd` and `systemctl`. A distribution may be detected by the installer but still be unsuitable if it does not use systemd. Alpine Linux and openSUSE are not explicitly supported by the current script.

## Requirements

- A supported Linux installation with `systemd`
- Root privileges (`sudo`)
- Internet access for package installation
- An available TCP port for the relay's ORPort
- Inbound TCP access to the selected ORPort in both the host firewall and, where applicable, the VPS/cloud firewall

## Installation and usage

Clone the repository:

```bash
git clone https://github.com/YOUR_USERNAME/tor-relay-setup.git
cd tor-relay-setup
```

Make the script executable and run it:

```bash
chmod +x tor-relay-setup.sh
sudo ./tor-relay-setup.sh
```

To check an existing Tor relay installation:

```bash
sudo ./tor-relay-setup.sh --check
```

The installer asks for a relay nickname, contact email, ORPort, bandwidth rate, and monthly traffic cap. The contact email is published in the Tor relay directory; do not enter a private address you do not want public.

## Relay profiles

| Profile | Description |
| --- | --- |
| Middle Relay | A non-exit relay that forwards traffic within the Tor network. |
| Guard Candidate | Configures a non-exit relay profile. Selecting this option does **not** guarantee the Guard flag; the Tor network assigns flags based on its own criteria and relay history. |
| Exit Relay | Allows traffic to leave the Tor network through your server. The destination sees your server's IP address. |

### Exit relay warning

Run an Exit Relay only if your hosting provider and network operator explicitly permit it and you are prepared to handle abuse reports and possible legal inquiries. Many providers prohibit exit relays. The installer asks for an explicit `ALLOW-EXIT` confirmation and configures Tor's `ReducedExitPolicy`; this does not remove the operational, provider, or legal responsibilities of operating an exit relay.

## Health check

The `--check` option checks for the Tor binary, validates `/etc/tor/torrc`, detects the Tor systemd service, checks whether it is active, looks for the configured ORPort in the local listening sockets, and prints recent service journal entries.

Example:

```bash
sudo ./tor-relay-setup.sh --check
```

## Monitoring

Find the Tor service status and follow its logs:

```bash
sudo systemctl status tor
sudo journalctl -u tor -f
```

Some distributions use the `tor@default` service unit instead. Use the service name reported by the installer. You can also inspect listening TCP sockets with:

```bash
sudo ss -lntp
```

A newly configured relay may take time to appear in the public relay directory. Relay information can be checked at [Tor Metrics](https://metrics.torproject.org/rs.html).

## Security and operational notes

- Review the script before running it, especially on production servers.
- The installer modifies system packages, `/etc/tor/torrc`, firewall rules (when UFW or firewalld is active), and system services.
- An existing `torrc` is backed up before it is replaced.
- The script does not automatically configure provider-level or cloud firewalls.
- Keep the operating system and Tor package updated, and monitor the relay service regularly.
- This project is an installation helper, not a guarantee of anonymity, security, uptime, or compliance with local laws or provider terms.

## License

This project is distributed under the MIT License. See [LICENSE](LICENSE).
