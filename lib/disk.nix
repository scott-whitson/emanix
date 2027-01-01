# The emanix disk layout: an ESP at /boot, optional swap, and one root
# partition (btrfs subvolumes or ext4), optionally inside LUKS. Returns a NixOS
# module to list beside disko.nixosModules.disko.
{ device
, luks ? false
, filesystem ? "btrfs"
, swapSize ? "0"
}:
let
  rootContent =
    if filesystem == "btrfs" then {
      type = "btrfs";
      extraArgs = [ "-f" ];
      subvolumes = {
        "@" = { mountpoint = "/"; mountOptions = [ "compress=zstd" ]; };
        "@nix" = { mountpoint = "/nix"; mountOptions = [ "compress=zstd" "noatime" ]; };
        "@home" = { mountpoint = "/home"; mountOptions = [ "compress=zstd" ]; };
      };
    } else {
      type = "filesystem";
      format = "ext4";
      mountpoint = "/";
    };

  rootPartition =
    if luks then {
      type = "luks";
      name = "cryptroot";
      settings.allowDiscards = true;
      content = rootContent;
    } else rootContent;
in

# disko destroys the disk before it formats, so a bad argument must fail at
  # evaluation. "0G" would otherwise create a zero-length swap partition, and a
  # misspelt filesystem would fall through to ext4.
assert swapSize == "0"
  || builtins.match "[1-9][0-9]*[MG]" swapSize != null
  || throw ''mkDisk: swapSize must be "0" (no swap) or a positive size such as "8G" or "512M"; got "${toString swapSize}".'';
assert builtins.elem filesystem [ "btrfs" "ext4" ]
  || throw ''mkDisk: filesystem must be "btrfs" or "ext4"; got "${toString filesystem}".'';

_: {
  disko.devices.disk.main = {
    type = "disk";
    inherit device;
    content = {
      type = "gpt";
      partitions = {
        boot = {
          size = "1G";
          type = "EF00";
          content = {
            type = "filesystem";
            format = "vfat";
            mountpoint = "/boot";
            mountOptions = [ "fmask=0077" "dmask=0077" ];
          };
        };
      } // (if swapSize == "0" then { } else {
        swap = {
          size = swapSize;
          content = { type = "swap"; };
        };
      }) // {
        root = {
          size = "100%";
          content = rootPartition;
        };
      };
    };
  };
}
