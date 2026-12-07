{ config, lib, utils, ... }:

let
  inherit (lib) mkOption types;

  cfg = config.myorg.ldapNfsHome;

  homeDirectoryTemplate = "${cfg.nfs.mountPoint}/%u";
  mountUnit = "${utils.escapeSystemdPath cfg.nfs.mountPoint}.mount";

  domainSettings =
    {
      id_provider = "ldap";
      auth_provider = "ldap";
      chpass_provider = "ldap";

      # Without an access filter, every usable POSIX LDAP account is permitted.
      access_provider =
        if cfg.ldap.accessFilter == null then "permit" else "ldap";

      ldap_uri = cfg.ldap.uri;
      ldap_search_base = cfg.ldap.searchBase;
      ldap_schema = cfg.ldap.schema;

      # Keep this false for ldaps://. Set it to true for ldap:// + StartTLS.
      ldap_id_use_start_tls = cfg.ldap.startTls;
      ldap_tls_reqcert = "demand";
      ldap_tls_cacert = cfg.ldap.caCertificate;

      use_fully_qualified_names = false;
      enumerate = cfg.ldap.enumerate;
      cache_credentials = true;
      entry_cache_timeout = 300;

      # POSIX LDAP attribute mappings.
      ldap_user_name = "uid";
      ldap_user_uid_number = "uidNumber";
      ldap_user_gid_number = "gidNumber";
      ldap_user_home_directory = "homeDirectory";
      ldap_user_shell = "loginShell";

      # Always use a client-local path on the NFS mount, regardless of any
      # server-specific path stored in LDAP homeDirectory.
      override_homedir = homeDirectoryTemplate;
      default_shell = "/run/current-system/sw/bin/bash";
    }
    // lib.optionalAttrs (cfg.ldap.accessFilter != null) {
      ldap_access_order = "filter";
      ldap_access_filter = cfg.ldap.accessFilter;
    }
    // lib.optionalAttrs (cfg.ldap.bindDn != null) {
      ldap_default_bind_dn = cfg.ldap.bindDn;
      ldap_default_authtok_type = "password";

      # Substituted by the NixOS SSSD service from environmentFile.
      # The password itself is not stored in the Nix store.
      ldap_default_authtok = "$LDAP_BIND_PASSWORD";
    }
    // cfg.ldap.extraSettings;
in
{
  options.myorg.ldapNfsHome = {
    enable = lib.mkEnableOption "LDAP login with NFS-backed home directories";

    ldap = {
      uri = mkOption {
        type = types.str;
        example = "ldaps://ldap.example.org";
        description = "LDAP server URI.";
      };

      searchBase = mkOption {
        type = types.str;
        example = "dc=example,dc=org";
        description = "LDAP search base DN.";
      };

      schema = mkOption {
        type = types.enum [ "rfc2307" "rfc2307bis" ];
        default = "rfc2307";
        description = "LDAP schema used for users and groups.";
      };

      caCertificate = mkOption {
        type = types.str;
        default = "/etc/ssl/certs/ca-certificates.crt";
        description = "CA bundle used to validate the LDAP server certificate.";
      };

      startTls = mkOption {
        type = types.bool;
        default = false;
        description = "Enable StartTLS. Normally false when using LDAPS.";
      };

      bindDn = mkOption {
        type = types.nullOr types.str;
        default = null;
        example = "cn=sssd,ou=Services,dc=example,dc=org";
        description = ''
          Optional read-only service bind DN. Leave null for anonymous LDAP
          searches. Must be set together with bindPasswordEnvironmentFile.
        '';
      };

      bindPasswordEnvironmentFile = mkOption {
        type = types.nullOr types.str;
        default = null;
        example = "/run/secrets/sssd-ldap.env";
        description = ''
          Runtime environment file containing LDAP_BIND_PASSWORD.
          Provision this through a secret manager, not through the Nix store.
        '';
      };

      accessFilter = mkOption {
        type = types.nullOr types.str;
        default = null;
        example = "(memberOf=cn=desktop-users,ou=Groups,dc=example,dc=org)";
        description = ''
          Optional SSSD LDAP access filter. The example requires memberOf
          support in the directory.
        '';
      };

      enumerate = mkOption {
        type = types.bool;
        default = false;
        description = ''
          Whether SSSD should enumerate all LDAP users. Usually keep this
          false on large directories; SDDM users can type their username.
        '';
      };

      extraSettings = mkOption {
        type = types.attrs;
        default = { };
        example = {
          ldap_user_search_base = "ou=People,dc=example,dc=org";
          ldap_group_search_base = "ou=Groups,dc=example,dc=org";
        };
        description = ''
          Additional settings merged into SSSD's [domain/LDAP] section.
          Do not place secrets directly in this attribute set.
        '';
      };
    };

    nfs = {
      server = mkOption {
        type = types.str;
        example = "nfs.example.org";
        description = "NFS server hostname or address.";
      };

      exportedPath = mkOption {
        type = types.str;
        example = "/srv/homes";
        description = ''
          Exported path containing user home directories. When the server
          uses an NFSv4 pseudo-root, this may instead be something like /homes.
        '';
      };

      mountPoint = mkOption {
        type = types.str;
        default = "/home";
        description = "Local mount point for the shared home directory tree.";
      };

      extraOptions = mkOption {
        type = types.listOf types.str;
        default = [ ];
        example = [ "sec=krb5p" ];
        description = "Additional NFS mount options.";
      };
    };

    home = {
      umask = mkOption {
        type = types.str;
        default = "0077";
        description = "Umask used by pam_mkhomedir; 0077 produces mode 0700.";
      };

      skelDirectory = mkOption {
        type = types.str;
        default = "/var/empty";
        example = "/etc/skel";
        description = "Skeleton directory copied into newly created homes.";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion =
          lib.hasPrefix "ldaps://" cfg.ldap.uri || cfg.ldap.startTls;
        message = ''
          myorg.ldapNfsHome: LDAP authentication must use LDAPS or StartTLS.
        '';
      }
      {
        assertion =
          (cfg.ldap.bindDn == null)
          == (cfg.ldap.bindPasswordEnvironmentFile == null);
        message = ''
          myorg.ldapNfsHome: ldap.bindDn and
          ldap.bindPasswordEnvironmentFile must either both be set or both
          be null.
        '';
      }
      {
        assertion =
          lib.hasPrefix "/" cfg.nfs.mountPoint
          && cfg.nfs.mountPoint != "/";
        message = ''
          myorg.ldapNfsHome: nfs.mountPoint must be an absolute path other
          than /.
        '';
      }
    ];

    # NixOS automatically adds SSS to NSS and the default PAM service stacks.
    services.sssd = {
      enable = true;
      environmentFile = cfg.ldap.bindPasswordEnvironmentFile;

      settings = {
        sssd = {
          config_file_version = 2;
          services = "nss, pam";
          domains = "LDAP";
        };

        nss = {
          filter_users = "root";
          filter_groups = "root";
        };

        pam = { };

        "domain/LDAP" = domainSettings;
      };
    };

    # SDDM includes the login PAM service. sshd is included for installations
    # that also permit SSH logins; this does not enable the SSH server.
    security.pam = {
      makeHomeDir = {
        inherit (cfg.home) umask;
        skelDirectory = cfg.home.skelDirectory;
      };

      services = {
        login.makeHomeDir = true;
        sshd.makeHomeDir = true;
      };
    };

    boot.supportedFilesystems = [ "nfs" ];
    services.rpcbind.enable = true;

    fileSystems.${cfg.nfs.mountPoint} = {
      device = "${cfg.nfs.server}:${cfg.nfs.exportedPath}";
      fsType = "nfs";

      options = [
        "rw"
        "hard"
        "noatime"
        "nfsvers=4.2"
        "_netdev"
        "x-systemd.requires=network-online.target"
        "x-systemd.after=network-online.target"
        "x-systemd.mount-timeout=30s"
      ] ++ cfg.nfs.extraOptions;
    };

    # Do not start the graphical login until the home filesystem is available.
    # A failed NFS mount therefore leaves local TTY/SSH rescue available rather
    # than allowing KDE sessions to start without their home directories.
    systemd.services.display-manager = {
      requires = [ mountUnit ];
      wants = [ "sssd.service" ];
      after = [ mountUnit "sssd.service" ];
    };
  };
}