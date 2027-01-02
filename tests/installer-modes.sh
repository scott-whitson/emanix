#!/usr/bin/env bash
# Behavioural tests for installer/fresh-emanix-install. The script is run with
# --check-only, or sourced and its functions called, with stub programs first
# on PATH. The device guards of installer/emanix-iso are tested the same way.
# Nothing here touches a disk.
#
# Run by hand: ./tests/installer-modes.sh
# shellcheck disable=SC2016,SC2034,SC2329  # t evaluates its snippets later
set -uo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../installer/fresh-emanix-install"
fails=0
tmp="$(mktemp -d)" || exit 1
trap 'chmod -R u+w "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT

t() { # description, shell snippet that succeeds when the behaviour holds
  local o
  if o="$(eval "$2" 2>&1)"; then
    printf '  ok   %s\n' "$1"
  else
    printf '  FAIL %s\n%s\n' "$1" "$o"
    fails=$((fails + 1))
  fi
}

# The "mounted" flag is a file that is non-empty while /mnt counts as mounted.
stub="$tmp/stub"
mkdir -p "$stub"
mkstub() { printf '#!/bin/sh\n%s\n' "$2" > "$1"; chmod +x "$1"; }
mkstub "$stub/ping" 'exit 1'
mkstub "$stub/lspci" 'printf "%s\n" "${LSPCI_OUT:-}"'
mkstub "$stub/lsblk" 'case "$*" in
  *MOUNTPOINTS*) for a; do :; done; cat "${LSBLK_DIR:-/nonexistent}/mounts-${a##*/}" 2>/dev/null ;;
  *) cat "${LSBLK_DIR:-/nonexistent}/table" 2>/dev/null ;;
esac
exit 0'
mkstub "$stub/mountpoint" '[ -s "${MNT_FLAG:-/nonexistent}" ]'
mkstub "$stub/swapoff" 'echo "swapoff $*" >> "$CLEAN_LOG"'
mkstub "$stub/cryptsetup" 'echo "cryptsetup $*" >> "$CLEAN_LOG"'
mkstub "$stub/umount" 'echo "umount $*" >> "$CLEAN_LOG"; [ -n "${UMOUNT_FAILS:-}" ] || : > "$MNT_FLAG"'
mkstub "$stub/nixos-enter" 'printf "%s\n" "$*" >> "${NI_LOG:-/dev/null}"
case "$*" in
  *chpasswd*) cat > "${NI_STDIN:-/dev/null}"; exit "${NI_CHPASSWD_RC:-0}" ;;
  *"passwd -S"*) printf "testuser %s 2026-01-01 -1 -1 -1 -1\n" "${NI_SYMBOL:-P}" ;;
  *"passwd '"'"'"*) [ "$(grep -c "passwd '"'"'" "$NI_LOG")" -ge "${SUCCEED_ON:-1}" ] ;;
esac'

# Run the real script.
run() { PATH="$stub:$PATH" "$SCRIPT" "$@" 2>&1; }
# Run a snippet in a fresh shell with the installer's functions defined.
inst() { PATH="$stub:$PATH" bash -c 'source "$1"; eval "$2"' inst "$SCRIPT" "$1"; }

echo "mode boundary"
out="$(run installer --check-only)"; rc=$?
t "a host the flake declares takes the pre-staged path" \
  '[ "$rc" = 1 ] && grep -q "check-only: missing:" <<<"$out" && grep -q "none staged for installer" <<<"$out"'

mkdir -p "$tmp/envstub"
mkstub "$tmp/envstub/cat" "[ -e \"\$ENV_DUMP\" ] || env > \"\$ENV_DUMP\"; exec $(command -v cat) \"\$@\""
out="$(EMANIX_USER_PASSWORD=secret ENV_DUMP="$tmp/env" PATH="$tmp/envstub:$PATH" run --check-only)"
t "no host argument means a new host" \
  'grep -q "a new host" <<<"$out" && grep -q "generated fresh" <<<"$out"'
t "the password is out of the environment before the first child process" \
  '[ -s "$tmp/env" ] && ! grep -q "^EMANIX_USER_PASSWORD=" "$tmp/env"'

out="$(run brandnewbox --check-only)"
t "an unknown host name is a new host" 'grep -q "generated fresh" <<<"$out"'
out="$(run Not_A_Host --check-only)"; rc=$?
t "an invalid hostname is refused" '[ "$rc" = 1 ] && grep -q "not a valid hostname" <<<"$out"'
t "--disk without a value is refused" '[[ "$(run --disk)" == *"needs a value"* ]]'
t "an unknown option is refused" '[[ "$(run --bogus)" == *"unknown option"* ]]'
t "a second positional argument is refused" '[[ "$(run a b)" == *"unexpected argument"* ]]'
# Something else is mounted at /mnt. An exit before disko must leave it alone.
echo mounted > "$tmp/foreign"; : > "$tmp/early.log"
MNT_FLAG="$tmp/foreign" CLEAN_LOG="$tmp/early.log" run --bogus >/dev/null
MNT_FLAG="$tmp/foreign" CLEAN_LOG="$tmp/early.log" run brandnewbox --check-only >/dev/null
t "an exit before disko unmounts nothing" '[ ! -s "$tmp/early.log" ] && [ -s "$tmp/foreign" ]'

echo "validators"
valid() { V="$2" inst "$1 \"\$V\""; }
for v in none amd intel; do t "validate_gpu accepts $v" "valid validate_gpu $v"; done
for v in nvidia AMD "" "amd; rm -rf /"; do t "validate_gpu rejects '$v'" "! valid validate_gpu '$v'"; done
for v in 0 8G 512M; do t "validate_swapsize accepts $v" "valid validate_swapsize $v"; done
for v in 0G 00G 8 "" '8G"; x'; do t "validate_swapsize rejects '$v'" "! valid validate_swapsize '$v'"; done
for v in btrfs ext4; do t "validate_filesystem accepts $v" "valid validate_filesystem $v"; done
for v in xfs ext3 BTRFS ""; do t "validate_filesystem rejects '$v'" "! valid validate_filesystem '$v'"; done
for v in y Y yes n N no; do t "validate_yes_no accepts $v" "valid validate_yes_no $v"; done
for v in maybe nope yess ""; do t "validate_yes_no rejects '$v'" "! valid validate_yes_no '$v'"; done
t "a wrong answer is asked again, and the default is not taken for it" \
  '[ "$(printf "xfs\next4\n" | inst "ask FS \"\" btrfs validate_filesystem hint >/dev/null; echo \$FS")" = ext4 ]'
for v in a host-1 testuser; do t "validate_name accepts $v" "valid validate_name $v"; done
for v in "" " " Upper -a a- a_b "root; rm -rf /"; do t "validate_name rejects '$v'" "! valid validate_name '$v'"; done
t "validate_name rejects a second line" '! valid validate_name $'"'a\\nb'"

echo "graphics default"
gpu() { LSPCI_OUT="$1" inst detect_gpu_default 2>/dev/null; }
amd='01:00.0 VGA compatible controller [0300]: Advanced Micro Devices [1002:73df]'
intel='00:02.0 VGA compatible controller [0300]: Intel Corporation [8086:9a49]'
nvidia='01:00.0 3D controller [0302]: NVIDIA Corporation [10de:1f95]'
both="$intel"$'\n'"$amd"
t "AMD only is amd" '[ "$(gpu "$amd")" = amd ]'
t "Intel only is intel" '[ "$(gpu "$intel")" = intel ]'
t "NVIDIA only is none" '[ "$(gpu "$nvidia")" = none ]'
t "no display controller is none" '[ "$(gpu "")" = none ]'
t "Intel with NVIDIA is intel" '[ "$(gpu "$intel"$'"'\\n'"'"$nvidia")" = intel ]'
t "AMD with Intel is none" '[ "$(gpu "$both")" = none ]'
t "AMD with Intel says why, on stderr" \
  'LSPCI_OUT="$both" inst detect_gpu_default 2>&1 >/dev/null | grep -qi "two gpu vendors"'

echo "target disk"
disks() { # lsblk table, [device whose tree reports mount points, that report]
  local dir
  dir="$(mktemp -d -p "$tmp")"
  printf '%b\n' "$1" > "$dir/table"
  [ -z "${2:-}" ] || printf '%b' "$3" > "$dir/mounts-$2"
  LSBLK_DIR="$dir" inst 'DISK="${PRESET:-}"; resolve_disk; echo "$DISK"'
}
t "the largest disk is chosen" '[ "$(disks "sda 500 0 disk sata\nnvme0n1 1000 0 disk nvme")" = /dev/nvme0n1 ]'
t "a disk with no transport is eligible" '[ "$(disks "vda 1000 0 disk")" = /dev/vda ]'
t "unmounted partitions do not exclude a disk" '[ "$(disks "sda 500 0 disk sata" sda "\n\n")" = /dev/sda ]'
t "a USB disk is never chosen" '[ "$(disks "sdb 9000 0 disk usb\nsda 500 0 disk sata")" = /dev/sda ]'
t "a read-only disk is never chosen" '[ "$(disks "sdc 9000 1 disk sata\nsda 500 0 disk sata")" = /dev/sda ]'
t "a loop device or an optical drive is never chosen" \
  '[ "$(disks "loop0 9000 0 loop\nsr0 8000 0 rom sata\nsda 500 0 disk sata")" = /dev/sda ]'
t "a disk with a mounted partition is never chosen" \
  '[ "$(disks "nvme0n1 9000 0 disk nvme\nsda 500 0 disk sata" nvme0n1 "\n/data\n")" = /dev/sda ]'
t "a disk with active swap is never chosen" \
  '[ "$(disks "nvme0n1 9000 0 disk nvme\nsda 500 0 disk sata" nvme0n1 "\n[SWAP]\n")" = /dev/sda ]'
t "no eligible disk leaves the target empty" '[ -z "$(disks "sdb 9000 0 disk usb")" ]'
t "--disk is not overridden" '[ "$(PRESET=/dev/x disks "sda 500 0 disk sata")" = /dev/x ]'

echo "disko target cross-check"
mkdir -p "$tmp/nixstub"
mkstub "$tmp/nixstub/nix" '[ -n "$NIX_DECLARED" ] && printf %s "$NIX_DECLARED"'
target() { NIX_DECLARED="$1" PATH="$tmp/nixstub:$PATH" inst 'REPO=r FLAKE_HOST=h DISK=/dev/sda; verify_disko_target' 2>&1; }
t "the device the flake declares passes" 'target /dev/sda'
t "a different declared device is fatal" '! target /dev/sdb >/dev/null && [[ "$(target /dev/sdb)" == *"TARGET MISMATCH"* ]]'
t "an unreadable declared device is fatal" '! target ""'
account() { NIX_DECLARED="$1" PATH="$tmp/nixstub:$PATH" inst 'REPO=r FLAKE_HOST=h; declared_username' 2>&1; }
t "the account is the one the host declares" '[ "$(account alice)" = alice ]'
t "a host with no emanix.username yields nothing, and the run goes on" 'account "" && [ -z "$(account "")" ]'

echo "staged host key"
if command -v ssh-keygen >/dev/null 2>&1; then
  k="$tmp/keys"
  mkdir -p "$k/repo/keys" "$k/norecipient" "$k/staged" "$k/other"
  ssh-keygen -q -t ed25519 -N "" -f "$k/staged/h_host_ed25519"
  ssh-keygen -q -t ed25519 -N "" -f "$k/other/h_host_ed25519"
  cp "$k/staged/h_host_ed25519.pub" "$k/repo/keys/"
  keys() { inst "REPO=$k/$1 FLAKE_HOST=h KEY_DIR=$2; staged_key_matches" 2>&1; }
  t "a staged key with the repo's fingerprint passes" 'keys repo "$k/staged"'
  t "a staged key with another fingerprint fails, and says so" \
    '! keys repo "$k/other" >/dev/null && [[ "$(keys repo "$k/other")" == *"does NOT match"* ]]'
  mkdir -p "$k/junkrepo/keys" "$k/junk"
  echo garbage > "$k/junkrepo/keys/h_host_ed25519.pub"
  echo junk > "$k/junk/h_host_ed25519"; echo junk > "$k/junk/h_host_ed25519.pub"
  t "two unreadable keys do not match" '! keys junkrepo "$k/junk"'
  t "no staged key fails" '! keys repo ""'
  t "a host with no committed recipient fails" '! keys norecipient "$k/staged"'
else
  echo "  skip ssh-keygen is not installed"
fi

echo "copy_staged_flake"
csf() { EMANIX_TARGET_ROOT="$2" inst "REPO='$1'; copy_staged_flake testuser" 2>&1; }
# The consuming flake as the ISO presents it: a read-only store tree behind a symlink.
c="$tmp/csf"
mkdir -p "$c/store/emanix-flake/hosts" "$c/t1/home/testuser" "$c/t2/home/testuser" "$c/t3/home/testuser"
echo '{ }' > "$c/store/emanix-flake/flake.nix"
echo marker > "$c/store/emanix-flake/hosts/README"
chmod -R a-w "$c/store/emanix-flake"
ln -s store/emanix-flake "$c/consumer"
chmod 700 "$c/t1/home/testuser"
out="$(csf "$c/consumer" "$c/t1")"
d="$c/t1/home/testuser/consumer"
t "a symlinked repo is staged as a real checkout" \
  '{ [ ! -L "$d" ] && [ "$(cat "$d/hosts/README")" = marker ]; } || { echo "$out"; false; }'
t "the checkout is writable" '[ -w "$d" ] && [ -w "$d/flake.nix" ]'
t "the account home keeps its mode" '[ "$(stat -c %a "$c/t1/home/testuser")" = 700 ]'
t "an existing checkout is left alone" 'csf "$c/consumer" "$c/t1" | grep -q "already exists"'
csf "$c/consumer/" "$c/t2" >/dev/null
t "a trailing slash stages into the same directory, never into HOME" \
  '[ -f "$c/t2/home/testuser/consumer/flake.nix" ] && [ ! -e "$c/t2/home/testuser/flake.nix" ]'

mkdir -p "$c/distro/templates/default" "$c/distro/lib" "$c/distro/.git"
echo '{ }' > "$c/distro/lib/disk.nix"
echo 'url = "github:scott-whitson/emanix";' > "$c/distro/templates/default/flake.nix"
t "the distribution itself is not staged, and nothing is printed" \
  '[ -z "$(csf "$c/distro" "$c/t3")" ] && [ -z "$(ls -A "$c/t3/home/testuser")" ]'
t "a tree with templates/default and lib/disk.nix is the distribution" 'inst "REPO=$c/distro; repo_is_distro"'
t "a consuming flake is not the distribution" '! inst "REPO=$c/consumer; repo_is_distro"'

echo "vendor_distro_into"
mkdir -p "$c/out" "$c/drift"
cp "$c/distro/templates/default/flake.nix" "$c/out/flake.nix"
echo '{ }' > "$c/drift/flake.nix"
t "the distribution is vendored and the emanix input points at it" \
  'inst "REPO=$c/distro; vendor_distro_into $c/out" && [ -f "$c/out/emanix-distro/lib/disk.nix" ] &&
   [ ! -e "$c/out/emanix-distro/.git" ] && grep -qF "path:./emanix-distro" "$c/out/flake.nix" &&
   ! grep -q github:scott-whitson/emanix "$c/out/flake.nix"'
t "a template without the emanix URL is fatal" '! inst "REPO=$c/distro; vendor_distro_into $c/drift"'

# Both need a path that passes `test -b`. Nothing opens it: lsblk is a stub.
blk="$(find /dev -maxdepth 1 -type b -print -quit 2>/dev/null)"

echo "write_generated_flake"
if [ -n "$blk" ]; then
  g="$tmp/gen"
  mkdir -p "$g/repo/templates/default" "$g/repo/lib" "$g/drift/templates/default"
  printf '%s\n' 'url = "github:scott-whitson/emanix";' 'username = "youruser";' > "$g/repo/templates/default/flake.nix"
  echo 'url = "github:scott-whitson/emanix";' > "$g/drift/templates/default/flake.nix"
  echo '{ }' > "$g/repo/lib/disk.nix"
  gen() { # repo, device, graphics
    inst "REPO=$g/$1 FLAKE_HOST=box USERNAME=alice DISK=$2 LUKS=false FSTYPE=ext4 SWAPSIZE=8G GPU=$3
          write_generated_flake $g/out" 2>&1
  }
  out="$(gen repo "$blk" none)"
  t "host.nix carries the answers" \
    '{ grep -qxF "  hostName = \"box\";" "$g/out/host.nix" && grep -qxF "  device = \"$blk\";" "$g/out/host.nix" &&
       grep -qxF "  luks = false;" "$g/out/host.nix" && grep -qxF "  filesystem = \"ext4\";" "$g/out/host.nix" &&
       grep -qxF "  swapSize = \"8G\";" "$g/out/host.nix"; } || { echo "$out"; false; }'
  t "no graphics driver is null, and not a string" 'grep -qxF "  gpu = null;" "$g/out/host.nix"'
  t "the username replaces the placeholder, and the distribution is vendored" \
    'grep -qF "username = \"alice\";" "$g/out/flake.nix" && ! grep -q youruser "$g/out/flake.nix" &&
     grep -qF "path:./emanix-distro" "$g/out/flake.nix" && [ -d "$g/out/emanix-distro/lib" ]'
  t "the hardware configuration is a stub that evaluates" '[ "$(cat "$g/out/hardware-configuration.nix")" = "{ }" ]'
  gen repo "$blk" amd >/dev/null
  t "a graphics driver is a string" 'grep -qxF "  gpu = \"amd\";" "$g/out/host.nix"'
  t "a template without the username placeholder is fatal" \
    '! gen drift "$blk" none >/dev/null && [[ "$(gen drift "$blk" none)" == *"failed to set the username"* ]]'
  t "a device that is not a block device is fatal" \
    '! gen repo "$g/repo" none >/dev/null && [[ "$(gen repo "$g/repo" none)" == *"not a block device"* ]]'
else
  echo "  skip this machine has no block device in /dev"
fi

echo "emanix-iso device guards"
i="$tmp/iso"
mkdir -p "$i/stub" "$i/out/iso"
: > "$i/out/iso/emanix.iso"
mkstub "$i/stub/nix" "echo $i/out"
# The confirmation is never typed here, so this stub must never run.
mkstub "$i/stub/sudo" "echo \"\$*\" >> $i/sudo.log"
iso() { # lsblk TYPE, lsblk MOUNTPOINTS, then the arguments of emanix-iso
  local dir type="$1" mounts="$2"
  shift 2
  dir="$(mktemp -d -p "$tmp")"
  echo "$type" > "$dir/table"
  [ -z "${1:-}" ] || printf '%b' "$mounts" > "$dir/mounts-${1##*/}"
  echo no | LSBLK_DIR="$dir" EMANIX_ISO_FLAKE=/fake PATH="$i/stub:$stub:$PATH" bash "${SCRIPT%/*}/emanix-iso" "$@" 2>&1
}
t "the source copy refuses to run outside the flake wrapper" \
  '! out="$(env -u FLAKE bash "${SCRIPT%/*}/emanix-iso" 2>&1)" && grep -qF "nix run .#iso" <<<"$out"'
t "no device builds and flashes nothing" 'iso disk "" | grep -q "Flash it"'
t "a path that is not a block device is refused" '[[ "$(iso disk "" "$i/out")" == *"is not a block device"* ]]'
if [ -n "$blk" ]; then
  t "a partition is refused" '[[ "$(iso part "" "$blk")" == *"not a whole disk"* ]]'
  t "the disk under / is refused" '[[ "$(iso disk "/boot\n/\n" "$blk")" == *"backs the running system"* ]]'
  t "a disk in use is refused" '[[ "$(iso disk "\n/data\n" "$blk")" == *"is in use at /data"* ]]'
  t "a wrong confirmation aborts" '! iso disk "" "$blk" >/dev/null && [[ "$(iso disk "" "$blk")" == *"aborted"* ]]'
else
  echo "  skip this machine has no block device in /dev"
fi
t "nothing reached the flash command" '[ ! -e "$i/sudo.log" ]'

echo "cleanup after a failure"
flag="$tmp/mounted"
clean() { # mounted (1 or 0), shell assignments to make before cleanup_target runs
  : > "$tmp/clean.log"
  if [ "$1" = 1 ]; then echo mounted > "$flag"; else : > "$flag"; fi
  MNT_FLAG="$flag" CLEAN_LOG="$tmp/clean.log" inst "$2; cleanup_target" 2>&1
}
released() {
  grep -qx 'swapoff -a' "$tmp/clean.log" && grep -qx 'umount -R /mnt' "$tmp/clean.log" &&
    grep -qx 'cryptsetup close cryptroot' "$tmp/clean.log"
}
out="$(clean 1 :)"
t "a failed install releases the target for a retry" 'released && grep -q "retry" <<<"$out"'
out="$(clean 1 'SYSTEM_INSTALLED=1 FLAKE_HOST=testbox')"
t "a failure after nixos-install says the machine is installed and not to re-run" \
  'released && grep -q "testbox IS INSTALLED" <<<"$out" && grep -q "Do NOT re-run" <<<"$out"'
out="$(UMOUNT_FAILS=1 clean 1 :)"
t "an unmount that fails is reported" 'grep -q "STILL mounted" <<<"$out"'
out="$(clean 1 INSTALL_OK=1)"
t "a finished install is not unmounted" '[ ! -s "$tmp/clean.log" ] && [ -z "$out" ]'
out="$(clean 0 :)"
t "nothing mounted means nothing to do" '[ ! -s "$tmp/clean.log" ] && [ -z "$out" ]'
out="$(UMOUNT_FAILS=1 clean 1 'trap cleanup_target EXIT; trap "exit 1" HUP INT TERM; kill -TERM $$; echo RESUMED; INSTALL_OK=1')"; rc=$?
t "a signal releases the target once and stops the install" \
  '[ "$rc" = 1 ] && released && [ "$(grep -c umount "$tmp/clean.log")" = 1 ] && ! grep -q RESUMED <<<"$out"'

echo "password"
ni() { # snippet; prints its output, leaves the stub's log and stdin in $tmp
  : > "$tmp/ni.log"; : > "$tmp/ni.stdin"
  NI_LOG="$tmp/ni.log" NI_STDIN="$tmp/ni.stdin" inst "FLAKE_HOST=testbox; $1" 2>&1
}
attempts() { grep -c "passwd 'testuser'" "$tmp/ni.log"; }
repair="nixos-enter --root /mnt -c \"passwd 'testuser'\""
out="$(ni 'set_password_interactively testuser; echo SURVIVED')"
t "passwd succeeding first time is not retried" \
  'grep -q SURVIVED <<<"$out" && ! grep -q WARNING <<<"$out" && [ "$(attempts)" = 1 ]'
out="$(SUCCEED_ON=2 ni 'set_password_interactively testuser; echo SURVIVED')"
t "a failed passwd is retried" 'grep -q SURVIVED <<<"$out" && [ "$(attempts)" = 2 ]'
out="$(SUCCEED_ON=99 ni 'set_password_interactively testuser; echo SURVIVED')"; rc=$?
t "passwd retries stop at three, with the repair command" \
  '[ "$rc" = 1 ] && ! grep -q SURVIVED <<<"$out" && [ "$(attempts)" = 3 ] &&
   grep -q "NO password" <<<"$out" && grep -qF "$repair" <<<"$out"'

out="$(ni 'pw_from_env=secret; set_password testuser')"; rc=$?
t "a password from the environment reaches chpasswd on stdin, and passwd is not run" \
  '[ "$rc" = 0 ] && grep -qxF testuser:secret "$tmp/ni.stdin" && [ "$(attempts)" = 0 ]'
out="$(ni 'pw_from_env=$'"'a\\nb'"'; set_password testuser')"; rc=$?
t "a password with a newline is refused before chpasswd runs" \
  '[ "$rc" = 1 ] && grep -q "must not contain a newline" <<<"$out" && ! grep -q chpasswd "$tmp/ni.log"'
out="$(NI_CHPASSWD_RC=1 ni 'pw_from_env=secret; set_password testuser')"; rc=$?
t "a failing chpasswd is fatal, with the repair command" \
  '[ "$rc" = 1 ] && grep -q "chpasswd failed" <<<"$out" && grep -q "nixos-enter --root /mnt" <<<"$out"'
out="$(NI_SYMBOL=L ni 'pw_from_env=secret; set_password testuser')"; rc=$?
t "a chpasswd that did not take effect is caught" '[ "$rc" = 1 ] && grep -q "still not set" <<<"$out"'
out="$(ni 'pw_from_env=; set_password testuser' < /dev/null)"; rc=$?
t "no terminal and no password fails at once, naming the repair and the variable" \
  '[ "$rc" = 1 ] && grep -q "stdin is not a terminal" <<<"$out" && grep -q EMANIX_USER_PASSWORD <<<"$out" &&
   grep -qF "$repair" <<<"$out" && [ ! -s "$tmp/ni.log" ]'
out="$(ni 'pw_from_env=secret; set_password ""')"; rc=$?
t "an empty account name never reaches passwd or chpasswd" '[ "$rc" = 1 ] && [ ! -s "$tmp/ni.log" ]'

[ "$fails" -eq 0 ] && { echo "installer-modes: all good."; exit 0; }
echo "installer-modes: $fails failure(s)."; exit 1
