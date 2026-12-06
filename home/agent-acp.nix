# The ACP adapter ordo drives to reach Claude Code.
#
# No `emanix.*' option: these are two small scripts, and the adapter refuses
# to run without its payload and names the fix, so a host with no Claude
# subscription loses an agent rather than failing to build. Same shape as the
# guard that used to wrap the claude-code-ide checkout.
{ pkgs, ... }:
let
  wrappers = import ../agent-acp/wrappers.nix { inherit pkgs; };
in
{
  home.packages = [
    wrappers.adapter
    wrappers.updater
  ];
}
