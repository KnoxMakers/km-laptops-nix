{ config, inputs, pkgs, lib, ... }:

{
  # Setup KM WiFi SSID & Password.
  networking.networkmanager = {
    enable = true;

    ensureProfiles = {
      environmentFiles = [
        "/etc/nixos/secrets/km-wifi-pw.env"
      ];

      profiles.km-wifi = {
        connection = {
          id = "km-wifi";
          type = "wifi";
          uuid = "f1d9d39a-bb18-48c4-961c-f15836a75b67";
          autoconnect = true;
        };

        wifi = {
          mode = "infrastructure";
          ssid = "km";
        };

        wifi-security = {
          key-mgmt = "wpa-psk";
          psk = "$KM_WIFI_PSK";
          psk-flags = 0;
        };

        ipv4 = {
          method = "auto";
        };

        ipv6 = {
          addr-gen-mode = "stable-privacy";
          method = "auto";
        };

      };

    };
  };

  # Remove persistent user overrides for the km-wifi SSID on rebuild.
  system.activationScripts.removeKmWifiOverrides =
    lib.stringAfter [ "etc" ] ''
      dir=/etc/NetworkManager/system-connections

      if [ -d "$dir" ]; then
        for profile in "$dir"/*.nmconnection; do
          [ -f "$profile" ] || continue

          # Remove persistent profiles for this exact SSID.
          # Never touch /run, which contains the declarative profile.
          if ${pkgs.gnugrep}/bin/grep -Fqx 'ssid=km' "$profile"; then
            echo "Removing persistent user override for SSID km: $profile"
            ${pkgs.coreutils}/bin/rm -f -- "$profile"
          fi
        done
      fi

      # During nixos-rebuild switch, NetworkManager may already be running.
      # At early boot it normally will not be, which is fine.
      if ${pkgs.systemd}/bin/systemctl is-active --quiet NetworkManager.service; then
        ${pkgs.networkmanager}/bin/nmcli connection reload || \
          echo "Warning: could not reload NetworkManager profiles" >&2
      fi
    '';
}
