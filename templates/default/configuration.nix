# What emanix cannot know about this host.
{ config, ... }:
{
  home-manager.users.${config.emanix.username}.emanix = {
    gui = true;
    # This host has no emanix checkout, so the elisp is copied into the store.
    src.liveElisp = false;
  };

  # Enable autologin only if the disk is encrypted. Without encryption,
  # physical access gives a logged-in session.
  # services.getty.autologinUser = "youruser";

  # mkDisk makes an EFI system partition at /boot, so the loader is systemd-boot.
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  networking.networkmanager.enable = true;
  system.stateVersion = "26.11";
}
