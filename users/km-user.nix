{
  inputs,
  config,
  pkgs,
  ...
}:
{
  users.users."kmuser" = {
    isNormalUser = true;
    description = "KM User";
    extraGroups = [ "networkmanager" ];
    hashedPasswordFile = "/etc/nixos/secrets/kmuser-pw-hash"; # hashed with mkpasswd

    # user specific packages to only install for this user
    packages = with pkgs; [
    #  thunderbird
    ];
  };
}
