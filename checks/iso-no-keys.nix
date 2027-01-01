# No key material reaches the store through the installer image. /nix/store is
# world readable, so a key in an image is a key published. Evaluated, so the
# pull request gate reports it. See docs/decisions/keys-never-in-the-store.md.
{ pkgs, ... }:
let
  inherit (pkgs) lib;
  root = ./..;

  # Comment lines are dropped, so a comment can name the removed paths.
  codeLines = file:
    lib.filter (l: !(lib.hasPrefix "#" (lib.trim l)))
      (lib.splitString "\n" (builtins.readFile file));

  iso = codeLines (root + "/installer/iso.nix");
  installer = codeLines (root + "/installer/fresh-emanix-install");

  isoText = lib.concatStringsSep "\n" iso;
  installerText = lib.concatStringsSep "\n" installer;

  # `builtins.path` copies into the store. The flake is the one allowed call.
  copiesIntoStore = lib.count (l: lib.hasInfix "builtins.path" l) iso;

  offences =
    lib.optional (copiesIntoStore != 1)
      "installer/iso.nix copies ${toString copiesIntoStore} paths into the store; exactly one (the flake) is allowed"
    ++ lib.optional (lib.hasInfix "keysDir" isoText)
      "installer/iso.nix names keysDir again"
    ++ lib.optional (lib.hasInfix "tailscale-authkey" isoText)
      "installer/iso.nix stages a tailnet authkey again"
    ++ lib.optional (lib.hasInfix "emanix/keys" isoText)
      "installer/iso.nix mounts a keys directory again"
    ++ lib.optional (lib.hasInfix "emanix/keys" installerText)
      "the installer reads a keys directory out of the image again";
in
pkgs.runCommand "emanix-iso-no-keys" { } (
  if offences == [ ] then "touch $out" else
  throw ''
    emanix-iso-no-keys: key material is being routed through the installer image.

    /nix/store is world readable, so a key in an image is a key published. Keys
    belong on a removable medium, read at install time from <repo>-keys/ beside
    the repo, or typed at the prompt. See
    docs/decisions/keys-never-in-the-store.md.

    ${lib.concatStringsSep "\n" (map (o: "  ${o}") offences)}
  ''
)
