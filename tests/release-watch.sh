#!/usr/bin/env bash
# Fails when nixpkgs has a stable branch newer than the one flake.nix names.
set -euo pipefail
cd "$(dirname "$0")/.."

ours="$(grep -o 'nixpkgs/nixos-[0-9][0-9]\.[0-9][0-9]' flake.nix | head -1 | cut -d/ -f2 || true)"
[ -n "$ours" ] || { echo "no nixos-YY.MM branch in flake.nix" >&2; exit 1; }
newest="$(git ls-remote --heads https://github.com/NixOS/nixpkgs 'refs/heads/nixos-??.??' |
  sed 's|.*refs/heads/||' | sort | tail -1 || true)"
[ -n "$newest" ] || { echo "could not list the nixpkgs branches" >&2; exit 1; }

if [ "$ours" != "$newest" ]; then
  echo "flake.nix follows $ours, and nixpkgs has $newest. $ours loses support one month after $newest is released." >&2
  exit 1
fi
echo "$ours is the newest stable branch."
