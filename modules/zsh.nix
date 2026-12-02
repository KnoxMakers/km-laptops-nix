{ config, inputs, pkgs, ... }:
{
  # Set default shell to ZSH.
  users.defaultUserShell = pkgs.zsh;

  # Command Line Tools. PLEASE ADD NON-COMMAND LINE TOOLS IN ./modules/core-config.nix
  environment.systemPackages = with pkgs; [
    neofetch 
    nnn # terminal file manager

    # archives
    zip
    xz
    unzip
    p7zip

    # utils
    ripgrep   # recursively searches directories for a regex pattern
    jq        # A lightweight and flexible command-line JSON processor
    yq-go     # yaml processor https://github.com/mikefarah/yq
    eza       # A modern replacement for 'ls'
    fzf       # A command-line fuzzy finder
    wget      # retreive files from the web using HTTP/HTTPS
    curl      # retreive files from the web using HTTP/HTTPS
    git       # Git CLI
    pwgen     # password generator
    eza       # A modern replacement for 'ls'
    openssl   # OpenSSL (SSL/TLS cryptography)
    pv        # pipe viewer

    # networking tools
    mtr       # A network diagnostic tool
    iperf3    # network performance testing tool
    dnsutils  # `dig` + `nslookup`
    ldns      # replacement of `dig`, it provide the command `drill`
    aria2     # A lightweight multi-protocol & multi-source command-line download utility
    socat     # replacement of openbsd-netcat
    nmap      # A utility for network discovery and security auditing
    ipcalc    # it is a calculator for the IPv4/v6 addresses
    dig       # DNS lookup utility
    iftop     # network monitoring

    # misc
    cowsay    # ASCII art generator
    file      # file type identification
    bat       # A cat replacement with syntax highlighting and Git integration
    which     # locate a command
    tree      # directory tree viewer
    gnused    # sed replacement
    gnutar    # tar replacement
    gawk      # awk replacement
    zstd      # compression utility
    gnupg     # GnuPG (GNU Privacy Guard)

    # nix related
    #
    # it provides the command `nom` works just like `nix`
    # with more details log output
    nix-output-monitor

    # productivity
    glow      # markdown previewer in terminal
    helix     # full-featured terminal-based text editor
    vim       # Vim text editor

    # system call monitoring
    strace    # system call monitoring
    ltrace    # library call monitoring
    lsof      # list open files

    # system tools
    sysstat    # system statistics
    lm_sensors # for `sensors` command
    ethtool    # network tool that displays network interface information
    pciutils   # lspci
    usbutils   # lsusb
    cifs-utils # CIFS utilities
    dua        # disk usage analyzer
    iotop     # io monitoring
    btop      # replacement of htop/nmon
    htop      # replacement of `top`

  ];

  # ZSH configuration.
  programs.zsh = {
    enable = true;
    enableBashCompletion = true;
    histSize = 10000;

    autosuggestions.enable = true;
    shellAliases = {
      # Systemctl Service Management
      startsvc = "sudo systemctl start";
      stopsvc = "sudo systemctl stop";
      restartsvc = "sudo systemctl restart";
      logsvc = "sudo journalctl -xeu";

      # File system aliases
      ls = "ls -lA";
      cat = "bat";
      spf = "superfile";

      # Speed Tests
      speed-atlanta = "iperf3 -c atl.speedtest.clouvider.net -p 5200-5209 && ping -U -c 10 atl.speedtest.clouvider.net";
      speed-germany = "iperf3 -c speedtest.fra1.de.leaseweb.net -p 5201-5210 && ping -U -c 10 speedtest.fra1.de.leaseweb.net";
      speed-amsterdam = "iperf3 -c ams.speedtest.clouvider.net -p 5200-5209 && ping -U -c 10 ams.speedtest.clouvider.net";
      speed-canada = "iperf3 -c speedtest.mtl2.ca.leaseweb.net -p 5201-5210 && ping -U -c 10 speedtest.mtl2.ca.leaseweb.net";

      # Rebuild switch NixOS from the latest commit on GitHub
      rebuild = "sudo systemctl start secrets-zip-sync.service && sudo nixos-rebuild switch --refresh --flake 'github:KnoxMakers/km-laptops-nix#${config.networking.hostName}'";

    };
  };
}
