#!/usr/bin/env bash
# home/git.nix manages ~/.config/git/config as a read-only store symlink, so
# `git config --global` cannot write it. The fix is a writable ~/.gitconfig
# that includes the managed file. This runs git against a scratch HOME built
# the same way.
set -uo pipefail

fails=0
ok() { printf 'ok   %s\n' "$1"; }
bad() {
  printf 'FAIL %s\n' "$1"
  fails=$((fails + 1))
}

tmp="$(mktemp -d)" || exit 1
trap 'chmod -R u+w "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT

home="$tmp/home"
mkdir -p "$home/.config/git"
printf '[probe]\n\tmanaged = from-managed-file\n' > "$home/.config/git/config"
# A store path is unwritable because its directory is.
chmod 555 "$home/.config/git"

# XDG_CONFIG_HOME is unset so that the developer's own config is not read.
git_in() { env -u XDG_CONFIG_HOME HOME="$home" GIT_CONFIG_NOSYSTEM=1 git "$@"; }

if git_in config --global probe.before 1 >/dev/null 2>&1; then
  bad "the fixture does not reproduce the fault: a global write succeeded with no ~/.gitconfig"
else
  ok "with no ~/.gitconfig, a global write fails against the read-only managed file"
fi

# What home/git.nix's activation writes.
printf '[include]\n\tpath = ~/.config/git/config\n' > "$home/.gitconfig"

if git_in config --global probe.after 1 >/dev/null 2>&1; then
  ok "with ~/.gitconfig present, a global write succeeds"
else
  bad "a global write still fails with ~/.gitconfig present"
fi

origin="$(git_in config --global --show-origin --get probe.after 2>/dev/null | cut -f1)"
case "$origin" in
  *".gitconfig") ok "the write landed in ~/.gitconfig" ;;
  *) bad "the write did not land in ~/.gitconfig (origin: ${origin:-none})" ;;
esac

# Git reads one global file, so without the include the managed defaults vanish.
if [ "$(git_in config --get probe.managed)" = "from-managed-file" ]; then
  ok "the managed defaults still apply"
else
  bad "the managed defaults are gone: ~/.gitconfig shadows them"
fi

if [ "$fails" -eq 0 ]; then
  echo "gitconfig-writable: all good."
  exit 0
fi
printf 'gitconfig-writable: %s failure(s).\n' "$fails"
exit 1
