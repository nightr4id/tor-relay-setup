#!/usr/bin/env bash
# Interactive Tor relay installer: Middle, Guard candidate (non-exit), or Exit.
# Supported: Debian/Ubuntu and derivatives, Fedora/RHEL derivatives, Arch derivatives, Void.
# Usage: sudo bash tor-relay-setup.sh
# Health check only: sudo bash tor-relay-setup.sh --check
set -Eeuo pipefail
umask 077

LOG_FILE=/var/log/tor-relay-setup.log
TORRC=/etc/tor/torrc
KEY_URL=https://deb.torproject.org/torproject.org/A3C4F0F979CAA22CDBA8F512EE8CBC9E886DDD89.asc
G='\033[1;32m'; Y='\033[1;33m'; R='\033[1;31m'; C='\033[1;36m'; M='\033[1;35m'; N='\033[0m'
info(){ printf "${Y}[INFO]${N} %s\n" "$*"; }
ok(){ printf "${G}[ OK ]${N} %s\n" "$*"; }
warn(){ printf "${Y}[WARN]${N} %s\n" "$*"; }
die(){ printf "${R}[FAIL]${N} %s\n" "$*" >&2; exit 1; }
step(){ printf "\n${C}========== %s ==========${N}\n" "$*"; }
trap 'rc=$?; echo "[FAIL] stopped (exit $rc); see $LOG_FILE" >&2; exit "$rc"' ERR

[[ $EUID -eq 0 ]] || die "Run with sudo: sudo bash $0"
command -v systemctl >/dev/null || die "This installer requires systemd."
[[ -r /etc/os-release ]] || die "Cannot identify distribution."
. /etc/os-release
mkdir -p /var/log; touch "$LOG_FILE"; chmod 600 "$LOG_FILE"
exec > >(tee -a "$LOG_FILE") 2>&1
ID_LC=${ID,,}; LIKE=${ID_LIKE:-}; ARCH=$(uname -m)

check_relay() {
  printf "\n${C}========== Tor Relay Health Check ==========${N}\n"
  local service units port

  if ! command -v tor >/dev/null 2>&1; then
    warn 'Tor binary not found.'
    return 1
  fi
  ok "Tor binary: $(tor --version | head -n1)"

  if [[ ! -f $TORRC ]]; then
    warn "Configuration file not found: $TORRC"
    return 1
  fi
  if tor --verify-config -f "$TORRC"; then
    ok 'Tor configuration syntax is valid.'
  else
    warn 'Tor configuration validation failed.'
    return 1
  fi

  units=$(systemctl list-unit-files --type=service --no-legend 'tor*' 2>/dev/null | awk '{print $1}' || true)
  if grep -qx 'tor@default.service' <<< "$units"; then service=tor@default
  elif grep -qx 'tor.service' <<< "$units"; then service=tor
  elif grep -qx 'tor@.service' <<< "$units"; then service=tor@default
  else service=tor; fi

  if systemctl is-active --quiet "$service"; then
    ok "Service $service is active."
  else
    warn "Service $service is not active."
    systemctl --no-pager --full status "$service" || true
    return 1
  fi

  port=$(awk '$1 == "ORPort" {print $2; exit}' "$TORRC")
  if [[ -n ${port:-} ]]; then
    if ss -lnt 2>/dev/null | awk '{print $4}' | grep -Eq "(^|:)$port$"; then
      ok "ORPort $port is listening locally."
    else
      warn "ORPort $port was not found listening locally. Check Tor logs and bind settings."
    fi
  else
    warn 'No ORPort directive found in torrc.'
  fi

  printf '\nRecent Tor log entries:\n'
  journalctl -u "$service" -n 12 --no-pager 2>/dev/null || true
  printf '\nMonitor: sudo journalctl -u %s -f\n' "$service"
  printf 'Relay metrics: https://metrics.torproject.org/rs.html\n'
}

if [[ ${1:-} == '--check' ]]; then
  check_relay
  exit $?
elif [[ $# -gt 0 ]]; then
  die "Unknown option: $1 (supported: --check)"
fi

read_secret(){
  local prompt=$1 var=$2 value='' ch
  printf '%s' "$prompt"
  if [[ -r /dev/tty ]]; then
    while IFS= read -r -s -n1 ch </dev/tty; do
      [[ -z $ch ]] && break
      if [[ $ch == $'\177' || $ch == $'\b' ]]; then value=${value%?}; printf '\b \b' >/dev/tty
      else value+=$ch; printf '*' >/dev/tty; fi
    done
    printf '\n' >/dev/tty
  else read -r value; fi
  printf -v "$var" '%s' "$value"
}
valid_int(){ [[ $1 =~ ^[1-9][0-9]*$ ]]; }
valid_quota(){ [[ $1 =~ ^(0|[1-9][0-9]*)$ ]]; }

step 'Select relay type'
printf "${M}╔══════════════════════════════════════════════╗${N}\n"
printf "${C}║              TOR RELAY SETUP                 ║${N}\n"
printf "${M}╠══════════════════════════════════════════════╣${N}\n"
printf "${C}║  [1] Middle Relay (Non-Exit)                 ║${N}\n"
printf "${C}║  [2] Guard Candidate (Non-Exit)             ║${N}\n"
printf "${C}║  [3] Exit Relay (Internet Egress)            ║${N}\n"
printf "${M}╚══════════════════════════════════════════════╝${N}\n"
while :; do read -rp 'Select [1-3]: ' pick; case $pick in 1) TYPE=middle; break;; 2) TYPE=guard; break;; 3) TYPE=exit; break;; *) warn 'Choose 1, 2, or 3.';; esac; done
if [[ $TYPE == exit ]]; then
  printf "\n${R}EXIT RELAY WARNING${N}\n"
  cat <<'TXT'
Exit relays send users' traffic from your server to destination websites.
Your server IP is visible to those destinations. Abuse reports and legal
inquiries are common; many providers prohibit exit relays. Proceed only if
your hosting provider/ISP explicitly permits it and you can handle complaints.
This installer uses Tor's ReducedExitPolicy rather than unrestricted egress.
TXT
  read -rp 'Type ALLOW-EXIT to confirm provider permission: ' confirm
  [[ $confirm == ALLOW-EXIT ]] || die 'Exit relay confirmation not provided.'
fi

step 'Detect distribution and package manager'
case $ID_LC in
  debian|ubuntu) PM=apt; REPO=torproject ;;
  kali|linuxmint) PM=apt; REPO=distro ;;
  fedora) PM=dnf; REPO=fedora ;;
  rhel|rocky|almalinux|centos|ol) PM=dnf; REPO=el ;;
  arch|manjaro|endeavouros) PM=pacman; REPO=arch ;;
  void) PM=xbps; REPO=void ;;
  *)
    if [[ $LIKE == *debian* || $LIKE == *ubuntu* ]]; then PM=apt; REPO=distro
    elif [[ $LIKE == *rhel* || $LIKE == *fedora* ]]; then PM=dnf; REPO=el
    else die "Unsupported distro: $PRETTY_NAME. Supported: Debian/Ubuntu derivatives, Fedora/RHEL derivatives, Arch derivatives, Void."; fi ;;
esac
ok "$PRETTY_NAME ($ARCH), package manager: $PM"

step 'Collect relay settings'
read_secret 'Nickname (1-19 letters/numbers): ' NICK
[[ $NICK =~ ^[A-Za-z0-9]{1,19}$ ]] || die 'Nickname must be 1-19 letters/numbers.'
read_secret 'Contact email (PUBLIC in relay directory): ' CONTACT
[[ $CONTACT =~ ^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$ ]] || die 'Invalid email.'
read -rp 'ORPort [9001]: ' PORT; PORT=${PORT:-9001}
valid_int "$PORT" && (( PORT <= 65535 )) || die 'ORPort must be 1-65535.'
read -rp 'Bandwidth rate, MBytes/s [3]: ' RATE; RATE=${RATE:-3}
valid_int "$RATE" || die 'Bandwidth must be a positive integer.'
read -rp 'Monthly traffic cap in GBytes, in+out (0 = unlimited): ' QUOTA
valid_quota "$QUOTA" || die 'Quota must be 0 or a positive integer.'

step 'Install Tor'
case $PM in
  apt)
    export DEBIAN_FRONTEND=noninteractive
    apt-get update
    apt-get install -y --no-install-recommends ca-certificates curl gnupg
    if [[ $REPO == torproject ]]; then
      SUITE=${VERSION_CODENAME:-}; [[ -n ${UBUNTU_CODENAME:-} ]] && SUITE=$UBUNTU_CODENAME
      [[ -n $SUITE ]] || die 'Cannot determine APT suite.'
      if curl -fsSL --max-time 20 -o /dev/null "https://deb.torproject.org/torproject.org/dists/$SUITE/Release"; then
        install -d -m 0755 /usr/share/keyrings
        curl -fsSL "$KEY_URL" | gpg --dearmor --yes -o /usr/share/keyrings/deb.torproject.org-keyring.gpg
        chmod 0644 /usr/share/keyrings/deb.torproject.org-keyring.gpg
        cat > /etc/apt/sources.list.d/tor.sources <<APT
Types: deb
URIs: https://deb.torproject.org/torproject.org/
Suites: $SUITE
Components: main
Signed-By: /usr/share/keyrings/deb.torproject.org-keyring.gpg
APT
        apt-get update
        apt-get install -y tor deb.torproject.org-keyring
      else warn "Tor Project repository unavailable for $SUITE; using distro Tor package."; apt-get install -y tor; fi
    else apt-get install -y tor; fi
    apt-get install -y unattended-upgrades
    cat > /etc/apt/apt.conf.d/20auto-upgrades <<'APT'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
APT
    ;;
  dnf)
    if [[ $REPO == fedora ]]; then BASE='https://rpm.torproject.org/fedora/$releasever/$basearch'; KEY=https://rpm.torproject.org/fedora/public_gpg.key
    else BASE='https://rpm.torproject.org/centos/$releasever/$basearch'; KEY=https://rpm.torproject.org/centos/public_gpg.key; fi
    cat > /etc/yum.repos.d/tor.repo <<RPM
[tor]
name=Tor Project Repository
baseurl=$BASE
enabled=1
gpgcheck=1
repo_gpgcheck=0
gpgkey=$KEY
RPM
    dnf -y makecache
    dnf -y install tor
    if dnf -y install dnf-automatic; then
      [[ ! -f /etc/dnf/automatic.conf ]] || sed -i 's/^apply_updates =.*/apply_updates = yes/' /etc/dnf/automatic.conf
      systemctl enable --now dnf-automatic.timer || warn 'Could not enable dnf-automatic.timer.'
    else warn 'dnf-automatic unavailable; configure security updates manually.'; fi
    ;;
  pacman) pacman -Sy --noconfirm; pacman -S --needed --noconfirm tor; warn 'Configure a safe automatic update policy for Arch.' ;;
  xbps) xbps-install -Sy tor; warn 'Configure a safe automatic update policy for Void.' ;;
esac
command -v tor >/dev/null || die 'Tor binary not found after installation.'
tor --version | head -n1
ok 'Tor installed.'

step 'Memory and swap check'
if [[ -n $(swapon --show --noheadings 2>/dev/null || true) ]]; then ok 'Swap is already active.'
elif [[ -e /swapfile ]]; then warn '/swapfile exists; leaving it untouched.'
elif (( $(df --output=avail -m / | tail -n1 | tr -d ' ') >= 2048 )); then
  if fallocate -l 1G /swapfile && chmod 600 /swapfile && mkswap /swapfile && swapon /swapfile; then
    grep -qE '^/swapfile[[:space:]]' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
    ok '1 GiB swap enabled.'
  else rm -f /swapfile; warn 'Could not enable swap.'; fi
else warn 'Less than 2 GiB free disk; skipping swap creation.'; fi

step 'Write and validate torrc'
install -d -m 0755 /etc/tor
if [[ -f $TORRC ]]; then cp -a "$TORRC" "$TORRC.bak.$(date +%Y%m%d-%H%M%S)"; warn 'Previous torrc backed up.'; fi
ACCOUNTING=''
if (( QUOTA > 0 )); then ACCOUNTING="AccountingMax ${QUOTA} GBytes
AccountingRule sum
AccountingStart month 1 00:00"; fi
if [[ $TYPE == exit ]]; then ROLE_CONFIG=$'ExitRelay 1\nReducedExitPolicy 1'
else ROLE_CONFIG=$'ExitRelay 0\nExitPolicy reject *:*\nSocksPort 0'; fi
cat > "$TORRC" <<TORRC_EOF
# Generated by Tor Relay Setup
# Selected profile: $TYPE
Nickname $NICK
ContactInfo $CONTACT
ORPort $PORT

$ROLE_CONFIG

RelayBandwidthRate $RATE MBytes
RelayBandwidthBurst $(( RATE * 2 )) MBytes
$ACCOUNTING

# Conservative settings for small VPS instances
MaxMemInQueues 256 MBytes
NumCPUs 1
Log notice syslog
TORRC_EOF
chmod 0644 "$TORRC"
tor --verify-config -f "$TORRC"
ok 'Tor configuration is valid.'

step 'Configure firewall'
if command -v ufw >/dev/null && ufw status 2>/dev/null | grep -q 'Status: active'; then
  ufw allow "$PORT/tcp"; ok "UFW allows inbound TCP $PORT."
elif command -v firewall-cmd >/dev/null && systemctl is-active --quiet firewalld; then
  firewall-cmd --permanent --add-port="$PORT/tcp"; firewall-cmd --reload; ok "firewalld allows inbound TCP $PORT."
else info 'No active UFW/firewalld rule changed.'; fi
warn "Open inbound TCP $PORT in your VPS/cloud firewall too."
[[ $TYPE != exit ]] || warn 'Exit relay also requires outbound connectivity; check provider policy and egress firewall.'

step 'Start Tor and check service'
UNITS=$(systemctl list-unit-files --type=service --no-legend 'tor*' 2>/dev/null | awk '{print $1}' || true)
if grep -qx 'tor@default.service' <<< "$UNITS"; then SERVICE=tor@default
elif grep -qx 'tor.service' <<< "$UNITS"; then SERVICE=tor
elif grep -qx 'tor@.service' <<< "$UNITS"; then SERVICE=tor@default
else SERVICE=tor; fi
systemctl cat "$SERVICE.service" >/dev/null 2>&1 || die "No Tor systemd unit found. Run: systemctl list-unit-files | grep tor"
systemctl enable "$SERVICE"
systemctl restart "$SERVICE"
sleep 3
systemctl is-active --quiet "$SERVICE" || { systemctl --no-pager --full status "$SERVICE" || true; die "Tor service failed; inspect journalctl -u $SERVICE"; }
ok "Tor service is active ($SERVICE)."

printf "\n${G}============= SETUP COMPLETE =============${N}\n"
printf 'Distro : %s\nType   : %s\nORPort : %s/tcp\nRate   : %s MBytes/s\nQuota  : %s GBytes\nService: %s\nConfig : %s\nLog    : %s\n' "$PRETTY_NAME" "$TYPE" "$PORT" "$RATE" "$QUOTA" "$SERVICE" "$TORRC" "$LOG_FILE"
printf '\nMonitor commands:\n  sudo systemctl status %s\n  sudo journalctl -u %s -f\n  sudo ss -lntp | grep tor\n' "$SERVICE" "$SERVICE"
printf 'Relay details (may take hours to appear): https://metrics.torproject.org/rs.html\n'
if [[ $TYPE == guard ]]; then warn 'Guard is only a non-exit configuration profile. The Tor network may assign the Guard flag after sufficient stable operation; this selection cannot force it.'
elif [[ $TYPE == exit ]]; then warn 'ExitRelay is enabled with ReducedExitPolicy. Monitor abuse contacts and provider policy continuously.'
else ok 'Middle/non-exit relay profile configured.'; fi
printf "${G}==========================================${N}\n"
