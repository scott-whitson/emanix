#!/usr/bin/env bash
# A broken config.el must not take the desktop down: init.el falls back to
# fallback.el, which still defines the bar, the launcher and window navigation.
#
# It needs the distribution's Emacs, so it is not a flake check:
#   EMACS=$(nix build --no-link --print-out-paths .#emacs)/bin/emacs ./tests/init-guard.sh
#
# Everything runs in emacs --batch against a temp directory. Never point this
# at ~/.config/emacs and never use emacsclient: a live EWM session is the desktop.
set -uo pipefail

EMACS="${EMACS:-emacs}"
SRC="$(cd "$(dirname "$0")/.." && pwd)/emacs"
FAILURES=0
T="$(mktemp -d)" || exit 1
trap 'rm -rf "$T"' EXIT

PROBE='(message "PROBE fellback=%s fallbackloaded=%s modeline=%s launch=%s ewmgoto=%s theme=%s"
         (if emanix/init-error "yes" "no")
         (if (featurep (quote fallback)) "yes" "no")
         (fboundp (quote emanix/modeline-mode))
         (fboundp (quote emanix/launch-app))
         (fboundp (quote emanix/ewm--goto))
         (if custom-enabled-themes "yes" "no"))'

layout() {  # $1 = destination dir; build a deployed-shaped config tree
  mkdir -p "$1"
  cp "$SRC/early-init.el" "$SRC/init.el" "$SRC/config.el" "$SRC/fallback.el" "$1/"
  cp -r "$SRC/lisp" "$1/lisp"
}

probe() {   # $1 = init dir
  # --batch does not load init.el, so -l loads it. The match is not anchored to
  # the line start: Emacs prints progress text and escapes before the message.
  timeout 240 "$EMACS" --batch --init-directory "$1" -l "$1/init.el" --eval "$PROBE" 2>&1 \
    | grep -o 'PROBE fellback=.*' | tail -1
}

check() {   # $1 = label, $2 = expected substring, $3 = actual
  if [[ "$3" == *"$2"* ]]; then
    echo "  PASS  $1"
  else
    echo "  FAIL  $1"
    echo "        expected to contain: $2"
    echo "        got:                 $3"
    FAILURES=$((FAILURES + 1))
  fi
}

expect_fallback() {  # $1 = label, $2 = init dir
  local r
  r=$(probe "$2")
  check "$1: fell back"       "fellback=yes"       "$r"
  check "$1: fallback loaded" "fallbackloaded=yes" "$r"
  check "$1: modeline"        "modeline=t"         "$r"
  check "$1: launcher"        "launch=t"           "$r"
  check "$1: ewm commands"    "ewmgoto=t"          "$r"
  # theme= is the last field, so a truncated payload fails here.
  check "$1: payload intact"  "theme="             "$r"
}

echo "1. healthy path — no fallback"
layout "$T/healthy"
R=$(probe "$T/healthy")
check "healthy: no fallback"         "fellback=no"       "$R"
# fallback.el defines the same commands, so only this tells the two boots apart.
check "healthy: fallback not loaded" "fallbackloaded=no" "$R"
check "healthy: modeline"            "modeline=t"        "$R"
check "healthy: launcher"            "launch=t"          "$R"
check "healthy: ewm commands"        "ewmgoto=t"         "$R"
check "healthy: theme"               "theme=yes"         "$R"

echo "2. read-time failure — unbalanced paren"
layout "$T/paren"
printf '\n(when t\n' >> "$T/paren/config.el"
expect_fallback paren "$T/paren"

echo "3. load-time failure — a require that signals"
layout "$T/require"
sed -i "1a (require 'a-package-that-does-not-exist)" "$T/require/config.el"
expect_fallback require "$T/require"

echo "4. missing config.el — a deploy failure"
# Only this case needs the loader to call `load' with NOERROR nil.
layout "$T/missing"
rm "$T/missing/config.el"
expect_fallback missing "$T/missing"

echo
if (( FAILURES == 0 )); then
  echo "init-guard: all checks passed"
else
  echo "init-guard: $FAILURES check(s) failed"
  exit 1
fi
