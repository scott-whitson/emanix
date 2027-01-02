# What emanix cannot know about this host.
{ config, ... }:
{
  home-manager.users.${config.emanix.username} = {
    # This host has no emanix checkout, so the elisp is copied into the store.
    emanix.src.liveElisp = false;
    home.stateVersion = "26.11";
  };

  # Enable autologin only if the disk is encrypted. Without encryption,
  # physical access gives a logged-in session.
  # services.getty.autologinUser = config.emanix.username;

  # mkDisk makes an EFI system partition at /boot, so the loader is systemd-boot.
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  networking.networkmanager.enable = true;
  system.stateVersion = "26.11";
}
