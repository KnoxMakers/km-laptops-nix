{
  description = "Knox Makers NixOS configuration for community laptops";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs?ref=nixos-unstable";

    # Hardware-specific NixOS modules
    # https://github.com/NixOS/nixos-hardware
    nixos-hardware = {
      url = "github:NixOS/nixos-hardware";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # manage flatpak apps declaratively
    # https://wiki.nixos.org/wiki/Flatpak
    nix-flatpak.url = "github:gmodena/nix-flatpak/?ref=v0.7.0";

    # KM-Laser Inkscape extension bundle (pinned via flake.lock)
    # https://github.com/KnoxMakers/KM-Laser
    km-laser = {
      url = "github:KnoxMakers/KM-Laser";
      flake = false;
    };

    # Home manager
    home-manager = {
      url = "github:nix-community/home-manager/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    plasma-manager = {
      url = "github:nix-community/plasma-manager";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };

    nix-vscode-extensions.url = "github:nix-community/nix-vscode-extensions";
  };

  outputs = { self, nixpkgs, nixos-hardware, nix-flatpak, ... }@inputs: {
    nixosConfigurations = {
      KM-Laptop-01 = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux"; # match the laptop's architecture (x86_64-linux / aarch64-linux)
        specialArgs = { inherit inputs; };
        modules = [
          nix-flatpak.nixosModules.nix-flatpak
          nixos-hardware.nixosModules.lenovo-thinkpad-t14s # see https://github.com/NixOS/nixos-hardware
          ./hosts/KM-Laptop-01
          ./modules/core-config.nix
        ];
      };
      KM-Laptop-02 = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux"; # match the laptop's architecture (x86_64-linux / aarch64-linux)
        specialArgs = { inherit inputs; };
        modules = [
          nix-flatpak.nixosModules.nix-flatpak
          nixos-hardware.nixosModules.lenovo-thinkpad-t14s # see https://github.com/NixOS/nixos-hardware
          ./hosts/KM-Laptop-02
          ./modules/core-config.nix
        ];
      };
      KM-Laptop-03 = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux"; # match the laptop's architecture (x86_64-linux / aarch64-linux)
        specialArgs = { inherit inputs; };
        modules = [
          nix-flatpak.nixosModules.nix-flatpak
          nixos-hardware.nixosModules.lenovo-thinkpad-t14s # see https://github.com/NixOS/nixos-hardware
          ./hosts/KM-Laptop-03
          ./modules/core-config.nix
        ];
      };
    };
  };

}
