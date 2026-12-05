# The Emacs daemon runs under systemd with a minimal PATH. An adapter that
# resolves `node' through PATH -- or relies on the payload's own
# `#!/usr/bin/env node' shebang -- works in a terminal and dies in the daemon.
# That is the same trap that hides ~/.local/bin/claude from the daemon, and
# it is invisible until the day you need the agent.
#
# SPLIT BY WHAT THE ASSERTION NEEDS:
#
#   * The invariant greps below are decided at EVALUATION time and `throw'n
#     there, so `nix flake check --no-build' -- the gate that runs on every
#     pull request -- reports a broken wrapper without building it. Same idiom
#     as checks/retired-names.nix.
#   * The behavioural assertions can only fail when the check is BUILT: they
#     run the wrapper with no payload and require a non-zero exit whose
#     message names the repair command. Execution cannot happen at evaluation,
#     so they stay in the runCommand below.
#
# The greps read the wrapper SOURCE TEXT at evaluation, not a built file:
# pkgs.writeShellScriptBin returns a derivation that carries its script as
# `.text', so `wrappers.adapter.text' is the same text the built
# /bin/claude-agent-acp holds. Reading the built path instead would be
# import-from-derivation, which docs/decisions/ewm-patches.md records this
# repository removing -- it makes `--no-build' unable to evaluate the flake.
{ pkgs, ... }:
let
  inherit (pkgs) lib;

  wrappers = import ../agent-acp/wrappers.nix { inherit pkgs; };
  claudeScript = wrappers.adapter.text;

  # `builtins.match' anchors its pattern at BOTH ends, so a search is written
  # `.*pattern.*' and an alternation must be parenthesised to stay a search.
  #
  # Per LINE, not per script: in Nix a `.` matches a newline, so matching the
  # whole file would let `/nix/store/' on one line and `/bin/node' on another
  # satisfy a must-match assertion that the grep -q it replaces (which is
  # line-based) could not. The name was copied from the three line-based checks;
  # this is what makes it true here.
  lineMatches = re: s: lib.any (l: builtins.match re l != null) (lib.splitString "\n" s);

  # check_adapter's two greps.
  nodeProblems = name: script: [
    # 1. node must be a store path, not a PATH lookup.
    {
      ok = lineMatches ''.*/nix/store/.*/bin/node.*'' script;
      message = "${name} does not exec a store-pinned node";
    }
    {
      ok = !(lineMatches ''.*(env node|exec node ).*'' script);
      message = "${name} resolves node through PATH";
    }
  ];

  problems = nodeProblems "claude-agent-acp" claudeScript;

  failures = builtins.filter (p: !p.ok) problems;

  message = ''
    emanix-agent-acp-wrapper: ${toString (builtins.length failures)}
    assertion(s) over the generated ACP adapter fail, so evaluation stops
    here rather than building:

    ${lib.concatStringsSep "\n" (map (p: "  - ${p.message}") failures)}
  '';
in
if failures != [ ] then
  throw message
else
  pkgs.runCommand "agent-acp-wrapper" { } ''
    # The behavioural half, and the only part left that the PR gate cannot
    # see: it needs the wrapper EXECUTED, which evaluation cannot do. The
    # invariant greps it used to carry are decided above.
    export HOME=$(mktemp -d)
    export XDG_DATA_HOME="$HOME/.local/share"

    check_adapter() {
      adapter="$1"
      name="$2"
      fix="$3"

      # With no payload installed it must fail loudly and name the fix, rather
      # than emitting a node error about a missing file.
      set +e
      msg=$("$adapter" --version 2>&1)
      rc=$?
      set -e
      if [ "$rc" -eq 0 ]; then
        echo "$name reported success with no payload installed" >&2
        exit 1
      fi
      case "$msg" in
        *"$fix"*) : ;;
        *) echo "$name did not name its fix ($fix); it said: $msg" >&2; exit 1 ;;
      esac
    }

    check_adapter ${wrappers.adapter}/bin/claude-agent-acp claude-agent-acp claude-acp-update

    touch $out
  ''
