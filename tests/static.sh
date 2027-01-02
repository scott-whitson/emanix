#!/usr/bin/env bash
# The checks that build nothing. CI and .githooks/pre-push run this file inside
# the devShell, so both use the same linter versions.
set -euo pipefail
cd "$(dirname "$0")/.."

nixpkgs-fmt --check .
deadnix --fail .
statix check .
git ls-files -z | xargs -0 tests/comment-tells.py
# Import-from-derivation in the flake breaks this step.
nix flake check --no-build
shellcheck installer/fresh-emanix-install installer/emanix-iso installer/*.sh tests/*.sh .githooks/*
tests/installer-modes.sh
