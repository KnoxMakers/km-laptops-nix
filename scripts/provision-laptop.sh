#!/usr/bin/env bash
#
# provision-laptop.sh - point a freshly installed NixOS laptop at the
# KM-Laptops-Nix flake. This is readme steps 5-7, done in one shot.
#
#   sudo ./scripts/provision-laptop.sh                 # prompts for the name
#   sudo ./scripts/provision-laptop.sh KM-Laptop-02
#   sudo ./scripts/provision-laptop.sh --force KM-Laptop-02
#
# Not on the laptop yet? Pipe it:
#   curl -fsSL https://raw.githubusercontent.com/KnoxMakers/km-laptops-nix/main/scripts/provision-laptop.sh | sudo bash -s -- KM-Laptop-02

set -euo pipefail

FLAKE="${KM_FLAKE:-github:KnoxMakers/km-laptops-nix}"
RAW_FLAKE_NIX="https://raw.githubusercontent.com/KnoxMakers/km-laptops-nix/main/flake.nix"
NIX_CONFIG_VALUE="experimental-features = nix-command flakes"
SECRETS_URL="${KM_SECRETS_URL:-http://static.km/codyj/secrets.zip}"
SECRETS_DIR="${KM_SECRETS_DIR:-/etc/nixos/secrets}"

say()  { printf '%s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }
die()  { printf 'error: %s\n' "$*" >&2; exit 1; }

usage() {
  cat <<'EOF'
Usage: provision-laptop.sh [--force] [--skip-secrets] [<laptop-name>]

Provisions this machine from the KM-Laptops-Nix flake.

  <laptop-name>   hostname as it appears in the repo (default: this machine's
                  current hostname)
  -f, --force     skip the pre-flight checks and switch anyway
      --skip-secrets  don't download/extract the secrets bundle
  -h, --help      show this help

Set KM_FLAKE to use a different flake ref (e.g. a branch).
Set KM_SECRETS_URL / KM_SECRETS_DIR to override the secrets bundle location.
EOF
}

for arg in "$@"; do
  case $arg in -h|--help) usage; exit 0 ;; esac
done

# ------------------------------------------------------------ be root -------
if [ "$(id -u)" -ne 0 ]; then
  if [ -f "$0" ]; then
    say "==> re-running with sudo"
    exec sudo -- "$0" "$@"
  fi
  die "run this as root (it calls nixos-rebuild switch) - e.g. pipe it through 'sudo bash -s -- <laptop-name>'"
fi

force=0
skip_secrets=0
host=""
for arg in "$@"; do
  case $arg in
    -f|--force)     force=1 ;;
    --skip-secrets) skip_secrets=1 ;;
    -h|--help)      usage; exit 0 ;;
    -*)             die "unknown option: $arg" ;;
    *)              [ -z "$host" ] || die "only one laptop name, please"; host=$arg ;;
  esac
done

# -------------------------------------------------------------- secrets ----
# Done first: the rest of the provision (and the config we're about to switch
# to) expects the secrets to already be on disk.
fetch() {
  # fetch <url> <dest-file>
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL --retry 3 --connect-timeout 15 -o "$2" -- "$1"
  elif command -v wget >/dev/null 2>&1; then
    wget -q -T 15 -t 3 -O "$2" -- "$1"
  else
    die "neither curl nor wget is available to download $1"
  fi
}

unzip_to() {
  # unzip_to <zip> <dir>
  if command -v unzip >/dev/null 2>&1; then
    unzip -oq "$1" -d "$2"
  elif command -v nix-shell >/dev/null 2>&1; then
    KM_ZIP=$1 KM_DEST=$2 nix-shell -p unzip \
      --run 'unzip -oq "$KM_ZIP" -d "$KM_DEST"'
  elif command -v nix >/dev/null 2>&1; then
    NIX_CONFIG="$NIX_CONFIG_VALUE" nix run nixpkgs#unzip -- -oq "$1" -d "$2"
  else
    die "no unzip available (and no nix to fetch one) - install unzip and re-run"
  fi
}

if [ "$skip_secrets" -eq 1 ]; then
  warn "--skip-secrets: not touching $SECRETS_DIR"
else
  say "==> fetching secrets from $SECRETS_URL"

  old_umask=$(umask)
  umask 077
  install -d -m 700 -o root -g root "$SECRETS_DIR"

  tmpdir=$(mktemp -d)
  trap 'rm -rf "$tmpdir"' EXIT
  zip=$tmpdir/secrets.zip

  if ! fetch "$SECRETS_URL" "$zip"; then
    die "couldn't download $SECRETS_URL - are you on the KM network?"
  fi
  [ -s "$zip" ] || die "$SECRETS_URL gave us an empty file"

  say "==> extracting to $SECRETS_DIR"
  unzip_to "$zip" "$SECRETS_DIR" \
    || die "couldn't extract $SECRETS_URL into $SECRETS_DIR"

  chown -R root:root "$SECRETS_DIR"
  # files 600; directories need the search bit to be usable, so 700
  find "$SECRETS_DIR" -type d -exec chmod 700 {} +
  find "$SECRETS_DIR" ! -type d -exec chmod 600 {} +

  rm -rf "$tmpdir"
  trap - EXIT
  umask "$old_umask"
  say "==> secrets in place (root:root, 600)"
fi

# ------------------------------------------------------------ preflight -----
[ -e /etc/NIXOS ] || die "this doesn't look like NixOS (/etc/NIXOS is missing)"
command -v nixos-rebuild >/dev/null 2>&1 || die "nixos-rebuild not found - is this a NixOS install?"

if ! id -u kmadmin >/dev/null 2>&1; then
  [ "$force" -eq 1 ] || die "there's no 'kmadmin' user - the readme says to install with username kmadmin and the standard admin password, and the flake does not set that password (or re-run with --force)"
  warn "no kmadmin user on this machine"
elif command -v passwd >/dev/null 2>&1; then
  case $(passwd -S kmadmin 2>/dev/null | awk '{print $2}') in
    P)  : ;;
    NP) [ "$force" -eq 1 ] || die "kmadmin has no password - set one with 'passwd kmadmin' first, or re-run with --force (the flake won't set it, so you'd have no admin login)"
        warn "kmadmin has no password" ;;
    L)  warn "kmadmin's password is locked - you won't be able to log in as kmadmin" ;;
  esac
fi

# --------------------------------------------------------- laptop name ------
if [ -z "$host" ]; then
  current=$(uname -n)
  printf 'Name of this laptop as it appears in the repo (e.g. KM-Laptop-02) [%s]: ' "$current"
  read -r host || host=""
  host=${host:-$current}
fi
host=${host//[[:space:]]/}
if [[ ! $host =~ ^[A-Za-z][A-Za-z0-9-]{0,62}$ || $host == *- ]]; then
  die "'$host' isn't a valid hostname: letters, digits and '-' only, must start with a letter, end with a letter or digit"
fi

# Is this laptop actually in the flake yet?
if [ -z "${KM_FLAKE:-}" ] && command -v curl >/dev/null 2>&1; then
  if ! curl -fsSL "$RAW_FLAKE_NIX" | grep -qE "^[[:space:]]*${host}[[:space:]]*="; then
    die "the repo's flake.nix has no entry for $host - run scripts/add-laptop.sh on your admin machine and push first"
  fi
else
  warn "skipping the check that $host exists in the repo's flake.nix"
fi

# ------------------------------------------------- will this thing boot? ----
say "==> checking the flake defines a root filesystem for $host (this takes a moment)"
if ! fs_json=$(NIX_CONFIG="$NIX_CONFIG_VALUE" nix eval --refresh --json \
      "$FLAKE#nixosConfigurations.$host.config.fileSystems"); then
  [ "$force" -eq 1 ] || die "couldn't evaluate $FLAKE#$host - fix the error above, or re-run with --force to try the rebuild anyway"
  warn "couldn't evaluate $FLAKE#$host"
elif [ "${fs_json:-}" = "{}" ]; then
  warn "the flake defines no fileSystems for $host - switching now would install"
  warn "a system that can't mount its own root disk."
  warn "add this laptop's disk layout to the flake (a shared storage module, or a"
  warn "hosts/$host/hardware-configuration.nix imported from its default.nix)."
  [ "$force" -eq 1 ] || die "refusing to switch; re-run with --force once that's handled"
fi

# ------------------------------------------------------------- provision ----
say "==> nixos-rebuild switch --refresh --flake $FLAKE#$host"
NIX_CONFIG="$NIX_CONFIG_VALUE" nixos-rebuild --refresh --flake "$FLAKE#$host"

if [ "$(uname -n)" = "$host" ]; then
  say "==> hostname is $host"
else
  warn "hostname is $(uname -n) but the flake configures $host"
fi

say ""
say "Done - this laptop is now $host, managed from the repo."
say "Flakes are permanently enabled by the flake config, and core-config.nix"
say "pulls the latest config from GitHub hourly (system.autoUpgrade)."
say "Change things in the repo, not on the laptop."

# --------------------------------------------------------------- reboot -----
say ""
say "Rebooting in 10 seconds. Press Enter to reboot now, or Esc to cancel."
for ((seconds=10; seconds>0; seconds--)); do
  printf '\rRebooting in %2d seconds... ' "$seconds"
  key=""
  # Read the controlling terminal so this also works when the script is piped
  # through bash (in which case stdin is the script itself).
  if IFS= read -rsn1 -t 1 key </dev/tty; then
    case $key in
      ""|$'\n'|$'\r')
        printf '\n'
        say "==> rebooting now"
        exec systemctl reboot
        ;;
      $'\e')
        printf '\n'
        say "Reboot cancelled."
        exit 0
        ;;
    esac
  fi
done
printf '\n'
say "==> rebooting"
exec systemctl reboot
