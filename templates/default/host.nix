# The facts about this machine. `username` is in flake.nix.
{
  hostName = "emanix";
  device = "/dev/vda";
  # Keep this on unless physical access to the machine does not matter.
  luks = true;
  filesystem = "btrfs";
  swapSize = "0";

  # "amd", "intel" or null. A graphical host with the wrong value boots to a
  # black screen. Use null for a headless or virtual host.
  gpu = null;

  # Optional: the name of a nixos-hardware module for this machine, such as
  # "lenovo-thinkpad-t14-amd-gen5". See https://github.com/NixOS/nixos-hardware.
  hardwareModule = null;
}
