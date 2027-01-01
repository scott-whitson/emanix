{ config, lib, pkgs, ... }:

{
  programs.zsh.enable = true;

  users.users.${config.emanix.username} = {
    isNormalUser = true;
    # No docker group: membership is equivalent to root.
    extraGroups = lib.mkDefault ([ "wheel" "video" ]
      ++ lib.optional config.networking.networkmanager.enable "networkmanager");
    shell = pkgs.zsh;
  };

  time.timeZone = lib.mkDefault "UTC";
  i18n.defaultLocale = lib.mkDefault "en_US.UTF-8";
  console.keyMap = lib.mkDefault "us";

  # Wifi on many laptops needs it. modules/gpu.nix asserts that it stays on
  # when a GPU driver is forced into the initrd.
  hardware.enableRedistributableFirmware = lib.mkDefault true;

  nix.settings = {
    experimental-features = [ "nix-command" "flakes" ];
    auto-optimise-store = true;
    # Below min-free, nix collects garbage during a build until max-free is
    # available. The daily timer does not cover a build that fills the disk.
    min-free = 5368709120; #  5 GiB
    max-free = 21474836480; # 20 GiB
  };

  # 14 days, so a generation to roll back to still exists when a bad update
  # is noticed.
  nix.gc = {
    automatic = true;
    dates = "daily";
    options = "--delete-older-than 14d";
  };
}
