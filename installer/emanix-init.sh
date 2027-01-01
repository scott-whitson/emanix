#!/usr/bin/env bash
# emanix-init copies the config the installer generated in /etc/nixos to
# ~/flake as a git repo you own. It never overwrites an existing directory.
set -euo pipefail

say()  { printf '\n\033[1;36m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33mWARNING:\033[0m %s\n' "$*"; }
die()  { printf '\n\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

SRC=/etc/nixos
DEST="$HOME/flake"

[ -f "$SRC/host.nix" ] ||
  die "no $SRC/host.nix — this machine was not installed by
fresh-emanix-install's interactive mode, so there is nothing to adopt. If you
already keep a flake elsewhere, you do not need this command."

[ -e "$DEST" ] && die "$DEST already exists. Move it aside first; this command
will not overwrite a directory it did not create."

say "Copying $SRC to $DEST"
mkdir -p "$DEST"
cp -r "$SRC/." "$DEST/"
chmod -R u+w "$DEST"

say "Adding a keys directory and .gitignore"
mkdir -p "$DEST/keys"
cat > "$DEST/.gitignore" <<'EOF'
# Private host keys. The .pub halves are committed: secrets are encrypted to them.
keys/*_host_ed25519
result
result-*
EOF

# The public half of this machine's host key is the recipient for its secrets.
if [ -f /etc/ssh/ssh_host_ed25519_key.pub ]; then
  host="$(nix eval --raw --file "$DEST/host.nix" hostName 2>/dev/null)" ||
    die "could not read hostName from $DEST/host.nix (nix eval failed) --
refusing to guess a name for the key file."
  cp /etc/ssh/ssh_host_ed25519_key.pub "$DEST/keys/${host}_host_ed25519.pub"
  say "Recorded this host's public key as keys/${host}_host_ed25519.pub"
fi

say "Initialising git"
git -C "$DEST" init -q
git -C "$DEST" add -A
git -C "$DEST" -c user.email=emanix@localhost -c user.name=emanix \
  commit -q -m "initial commit: the config this machine was installed with"

say "Checking it still evaluates"
if nix flake check "$DEST" 2>&1 | tail -20; then
  say "emanix-init complete."
  echo "  Your config now lives in $DEST and is a git repo."
  echo "  Rebuild with:  sudo nixos-rebuild switch --flake $DEST"
  echo "  Documentation: https://emanix.net"
else
  warn "$DEST does not pass 'nix flake check'."
  warn "The files are in place and committed, so nothing is lost — but fix this"
  warn "before relying on it. /etc/nixos is untouched and still builds."
  exit 1
fi
