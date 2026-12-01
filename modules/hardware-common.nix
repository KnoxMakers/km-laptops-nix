# Shared hardware configuration for every Knox Makers community laptop.
#
# All of these machines are identical Intel ThinkPads with a single internal
# NVMe SSD, so instead of the per-machine UUIDs that nixos-generate-config
# emits, we mount the drive's partitions directly.  With exactly one NVMe
# controller in the system the kernel always names it nvme0n1, which makes
# this file portable across the whole fleet.
#
# Expected disk layout (GPT / UEFI):
#
#   /dev/nvme0n1p1   EFI System partition   vfat   -> /boot
#   /dev/nvme0n1p2   Root filesystem        ext4   -> /
#   /dev/nvme0n1p3   Linux swap             swap
#
# Confirm a machine matches before rebuilding:  lsblk -o NAME,FSTYPE,SIZE,MOUNTPOINT
{ config, lib, modulesPath, ... }:

let
  # The one internal NVMe drive.  Change here if the layout ever changes.
  disk = "/dev/nvme0n1";
in
{
  imports = [
    (modulesPath + "/installer/scan/not-detected.nix")
  ];

  # NVMe only -- no SATA/ahci needed for the internal disk.  usb_storage and
  # sd_mod are kept so USB install/recovery media still works from initrd.
  boot.initrd.availableKernelModules = [ "xhci_pci" "thunderbolt" "nvme" "usb_storage" "sd_mod" ];
  boot.initrd.kernelModules = [ ];
  boot.kernelModules = [ "kvm-intel" ];
  boot.extraModulePackages = [ ];

  fileSystems."/" = {
    device = "${disk}p2";
    fsType = "ext4";
  };

  fileSystems."/boot" = {
    device = "${disk}p1";
    fsType = "vfat";
    options = [ "fmask=0077" "dmask=0077" ];
  };

  swapDevices = [
    { device = "${disk}p3"; }
  ];

  # Periodic TRIM for the NVMe SSDs (preferred over the `discard` mount option).
  services.fstrim.enable = lib.mkDefault true;

  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
  hardware.cpu.intel.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;
}
