# The disk layout lib/disk.nix generates. disko destroys before it formats, so
# a wrong layout is found only after the data is gone.
#
# Each layout is diffed against its committed fixture, and `literalFailures`
# asserts the values that matter by name at evaluation: the fixtures come from
# the generator, so a diff alone cannot catch a fixture regenerated from a
# broken one.
{ pkgs, ... }:
let
  inherit (pkgs) lib;
  mkDisk = import ../lib/disk.nix;

  # mkDisk returns a NixOS module; apply it as the module system would.
  devicesFor = args: ((mkDisk args) { }).disko.devices;

  json = name: args: pkgs.writeText "emanix-disk-${name}.json"
    (builtins.toJSON (devicesFor args));

  layouts = {
    workstation = { device = "/dev/nvme0n1"; luks = true; filesystem = "btrfs"; swapSize = "0"; };
    server = { device = "/dev/nvme0n1"; luks = false; filesystem = "btrfs"; swapSize = "16G"; };
    ext4 = { device = "/dev/vda"; luks = false; filesystem = "ext4"; swapSize = "0"; };
  };
  workstation = json "workstation" layouts.workstation;
  server = json "server" layouts.server;

  # The values a machine needs to boot. EF00 makes firmware treat /boot as the
  # EFI System Partition.
  literalFailures = label: args:
    let
      disk = (devicesFor args).disk.main;
      parts = disk.content.partitions;
      boot = parts.boot.content;
      wrapped = parts.root.content;
      root = if wrapped.type == "luks" then wrapped.content else wrapped;
      mountOf = subvolume: root.subvolumes.${subvolume}.mountpoint or null;
    in
    map (what: "${label}: ${what}") (lib.attrNames (lib.filterAttrs (_: holds: !holds) ({
      "the device is the one asked for" = disk.type == "disk" && disk.device == args.device;
      "the partition table is gpt" = disk.content.type == "gpt";
      "boot is a 1G EF00 partition" = parts.boot.type == "EF00" && parts.boot.size == "1G";
      "boot is vfat at /boot" = boot.format == "vfat" && boot.mountpoint == "/boot";
      "boot is mounted with fmask=0077 and dmask=0077" =
        lib.all (o: lib.elem o boot.mountOptions) [ "fmask=0077" "dmask=0077" ];
      "root takes the rest of the disk" = parts.root.size == "100%";
      "root is in LUKS only when asked, as cryptroot" =
        if args.luks then wrapped.type == "luks" && wrapped.name == "cryptroot" else wrapped.type != "luks";
      "swap exists only when asked, at the size asked" =
        (parts.swap.size or "0") == args.swapSize;
    } // (if args.filesystem == "btrfs" then {
      "btrfs subvolumes mount at /, /nix and /home" =
        root.type == "btrfs" && mountOf "@" == "/" && mountOf "@nix" == "/nix" && mountOf "@home" == "/home";
    } else {
      "ext4 root mounts at /" = (root.format or null) == "ext4" && (root.mountpoint or null) == "/";
    }))));
  wrongLiterals = lib.concatLists (lib.mapAttrsToList literalFailures layouts);

  # mkDisk must reject these at evaluation, and accept the controls.
  evaluates = args: (builtins.tryEval (devicesFor ({ device = "/dev/vda"; } // args))).success;
  wronglyAccepted = lib.filter evaluates [
    { swapSize = "0G"; }
    { swapSize = "0M"; }
    { filesystem = "brtfs"; }
    { filesystem = "BTRFS"; }
  ];
  wronglyRejected = lib.filter (a: !(evaluates a)) [
    { swapSize = "0"; }
    { swapSize = "8G"; }
    { swapSize = "512M"; }
    { filesystem = "ext4"; }
  ];
in
assert lib.assertMsg (wronglyAccepted == [ ])
  "mkDisk accepted arguments it must reject: ${builtins.toJSON wronglyAccepted}";
assert lib.assertMsg (wronglyRejected == [ ])
  "mkDisk rejected valid arguments: ${builtins.toJSON wronglyRejected}";
assert lib.assertMsg (wrongLiterals == [ ])
  "lib/disk.nix no longer produces a bootable layout: ${builtins.toJSON wrongLiterals}";
pkgs.runCommand "emanix-disk-layout" { } ''
  py=${pkgs.python3}/bin/python3
  fail=0

  # The fixtures are in `python3 -m json.tool --sort-keys` form.
  norm() { "$py" -m json.tool --sort-keys < "$1" > "$2"; }

  norm ${workstation} workstation.json
  norm ${server} server.json

  for c in workstation server; do
    if diff -u ${../tests/fixtures}/disk-$c.json $c.json; then
      echo "ok   fixture $c"
    else
      echo "FAIL fixture $c: lib/disk.nix no longer produces the committed layout" >&2
      fail=1
    fi
  done

  [ "$fail" -eq 0 ] || { echo "emanix-disk-layout: failed" >&2; exit 1; }
  echo ok > $out
''
