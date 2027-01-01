# Helpers shared by the checks.
{ pkgs, emacsPkgs, mkHost }:
let
  inherit (pkgs) lib;
in
{
  # A host composed by the real mkHost. The username is not the author's, so a
  # module that hardcodes one fails here.
  checkHost = args: mkHost ({
    hostName = "checkhost";
    role = "workstation";
    username = "checkuser";
    hardware = ./stub-hardware.nix;
  } // args);

  # Throws at evaluation, so `nix flake check --no-build` reports a failure.
  assertAll = name: results:
    let failed = map (r: r.name) (lib.filter (r: !r.ok) results); in
    if failed == [ ] then pkgs.runCommand "emanix-${name}" { } "touch $out"
    else throw "${name} failed: ${lib.concatStringsSep "; " failed}";

  # Runs emacs/test/emanix-<test>-test.el in a batch Emacs.
  ert = test: { emacs ? emacsPkgs.emacs31-nox, pre ? "" }:
    pkgs.runCommand "emanix-${test}-tests" { } ''
      ${pre}
      export HOME=$(mktemp -d)
      ${emacs}/bin/emacs -Q --batch -L ${../emacs/lisp} \
        -l ${../emacs/test + "/emanix-${test}-test.el"} \
        -f ert-run-tests-batch-and-exit
      touch $out
    '';
}
