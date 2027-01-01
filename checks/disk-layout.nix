# The disk layout lib/disk.nix generates. disko destroys before it formats, so
# a wrong layout is found only after the data is gone.
#
# Each layout is diffed against its committed fixture, and
# tests/disk-layout-literals.py asserts the values that matter by name: the
# fixtures come from the generator, so a diff alone cannot catch a fixture
# regenerated from a broken one.
{ pkgs, ... }:
let
  inherit (pkgs) lib;
  mkDisk = import ../lib/disk.nix;

  # mkDisk returns a NixOS module; apply it as the module system would.
  devicesFor = args: ((mkDisk args) { }).disko.devices;

  json = name: args: pkgs.writeText "emanix-disk-${name}.json"
    (builtins.toJSON (devicesFor args));

  workstation = json "workstation" {
    device = "/dev/nvme0n1";
    luks = true;
    filesystem = "btrfs";
    swapSize = "0";
  };
  server = json "server" {
    device = "/dev/nvme0n1";
    luks = false;
    filesystem = "btrfs";
    swapSize = "16G";
  };
  ext4 = json "ext4" { device = "/dev/vda"; filesystem = "ext4"; };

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
pkgs.runCommand "emanix-disk-layout" { } ''
  py=${pkgs.python3}/bin/python3
  lit=${../tests/disk-layout-literals.py}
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
    "$py" "$lit" "$c" $c.json || fail=1
  done
  "$py" "$lit" ext4 ${ext4} || fail=1
  grep -q '"format":"ext4"' ${ext4} || { echo "FAIL ext4: the root is not ext4" >&2; fail=1; }

  [ "$fail" -eq 0 ] || { echo "emanix-disk-layout: failed" >&2; exit 1; }
  echo ok > $out
''
