# The minimum that satisfies the root filesystem and boot loader assertions of
# NixOS. The checks evaluate this host and never build it.
_:
{
  fileSystems."/" = {
    device = "/dev/vda1";
    fsType = "ext4";
  };
  boot.loader.grub.enable = false;
  system.stateVersion = "26.11";
}
