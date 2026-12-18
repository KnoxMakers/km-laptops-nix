{ config, lib, pkgs, ... }:

let
  cfg = config.services.secretsZipSync;

  syncScript = pkgs.writeShellScript "secrets-zip-sync" ''
    set -euo pipefail
    umask 077

    archiveUrl=${lib.escapeShellArg cfg.archiveUrl}
    hashUrl=${lib.escapeShellArg cfg.hashUrl}
    destination=${lib.escapeShellArg cfg.destination}
    destParent=${lib.escapeShellArg (builtins.dirOf cfg.destination)}

    stateDir="/var/lib/secrets-zip-sync"
    lastHashFile="$stateDir/last-sha256"

    mkdir -p -- "$stateDir" "$destParent"

    # Protect against concurrent timer or manual invocations.
    exec 9>"$stateDir/lock"
    flock -n 9 || exit 0

    # Accept either a bare hash or standard sha256sum output:
    #   <hash>  secrets.zip
    remoteHash="$(
      curl \
        --fail \
        --silent \
        --show-error \
        --connect-timeout 10 \
        --max-time 60 \
        "$hashUrl" |
        awk 'NR == 1 { hash = $1 } END { print hash }'
    )"

    if ! printf '%s\n' "$remoteHash" |
      grep -Eq '^[0-9a-fA-F]{64}$'; then
      echo "Invalid SHA-256 received from $hashUrl" >&2
      exit 1
    fi

    remoteHash="$(printf '%s' "$remoteHash" | tr 'A-F' 'a-f')"

    lastHash=""
    if [[ -f "$lastHashFile" ]]; then
      lastHash="$(cat "$lastHashFile")"
    fi

    if [[ "$lastHash" == "$remoteHash" ]]; then
      echo "Secrets archive is unchanged: $remoteHash"
      exit 0
    fi

    # Stage on the destination filesystem so the final renames work.
    workDir="$(mktemp -d "$destParent/.secrets-zip-sync.XXXXXX")"
    trap 'rm -rf -- "$workDir"' EXIT

    echo "Downloading $archiveUrl"

    curl \
      --fail \
      --silent \
      --show-error \
      --connect-timeout 10 \
      --max-time 300 \
      --output "$workDir/archive.zip" \
      "$archiveUrl"

    actualHash="$(
      sha256sum "$workDir/archive.zip" | awk '{ print $1 }'
    )"

    if [[ "$actualHash" != "$remoteHash" ]]; then
      echo \
        "Archive hash mismatch: expected $remoteHash, got $actualHash" >&2
      exit 1
    fi

    mkdir -- "$workDir/new"
    unzip -q "$workDir/archive.zip" -d "$workDir/new"

    # Do not install links, devices, FIFOs, or other special entries.
    specialEntry="$(
      find "$workDir/new" -mindepth 1 \
        ! -type d ! -type f -print -quit
    )"

    if [[ -n "$specialEntry" ]]; then
      echo \
        "Refusing archive containing non-regular entry: $specialEntry" >&2
      exit 1
    fi

    chown -R root:root "$workDir/new"
    find "$workDir/new" -type d -exec chmod 700 {} +
    find "$workDir/new" -type f -exec chmod 600 {} +

    hadOld=0
    if [[ -e "$destination" || -L "$destination" ]]; then
      mv -- "$destination" "$workDir/old"
      hadOld=1
    fi

    if ! mv -- "$workDir/new" "$destination"; then
      # Attempt to restore the previous installation.
      if [[ "$hadOld" -eq 1 ]]; then
        mv -- "$workDir/old" "$destination" || true
      fi
      exit 1
    fi

    rm -rf -- "$workDir/old"

    # Only record the hash after a fully successful installation.
    tmpHash="$stateDir/.last-sha256.$$"
    printf '%s\n' "$remoteHash" >"$tmpHash"
    chmod 600 "$tmpHash"
    mv -f -- "$tmpHash" "$lastHashFile"

    echo "Installed secrets archive $remoteHash into $destination"
  '';
in
{
  options.services.secretsZipSync = {
    enable = lib.mkEnableOption "synchronization of a secrets ZIP over HTTP";

    archiveUrl = lib.mkOption {
      type = lib.types.str;
      default = "http://static.km/codyj/secrets.zip";
      description = "URL of the secrets ZIP archive.";
    };

    hashUrl = lib.mkOption {
      type = lib.types.str;
      default = "http://static.km/codyj/secrets.zip.sha256";
      description = ''
        URL of the archive's SHA-256 file. It may contain either a bare hash
        or standard sha256sum output.
      '';
    };

    destination = lib.mkOption {
      type = lib.types.str;
      default = "/etc/nixos/secrets";
      description = "Directory whose contents will be replaced.";
    };

    checkInterval = lib.mkOption {
      type = lib.types.str;
      default = "15min";
      example = "1min";
      description = "How often to check the remote hash, in systemd time syntax.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion =
          lib.hasPrefix "/" cfg.destination && cfg.destination != "/";
        message =
          "services.secretsZipSync.destination must be an absolute, non-root path.";
      }
    ];

    systemd.services.secrets-zip-sync = {
      description = "Synchronize secrets ZIP over HTTP";

      # Run once during startup; the timer handles subsequent checks.
      wantedBy = [ "multi-user.target" ];
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];

      path = with pkgs; [
        coreutils
        curl
        findutils
        gawk
        gnugrep
        unzip
        util-linux
      ];

      serviceConfig = {
        Type = "oneshot";
        ExecStart = syncScript;
        StateDirectory = "secrets-zip-sync";
        StateDirectoryMode = "0700";
        UMask = "0077";
      };
    };

    systemd.timers.secrets-zip-sync = {
      description = "Check for an updated secrets ZIP";
      wantedBy = [ "timers.target" ];

      timerConfig = {
        OnBootSec = cfg.checkInterval;
        OnUnitInactiveSec = cfg.checkInterval;
        AccuracySec = "30s";
      };
    };
  };
}
