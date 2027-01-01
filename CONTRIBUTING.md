# Contributing to emanix

[`README.md`](README.md) is the reference for the flake. You need `nix` with
flakes and `nix-command` enabled, and nothing else. No check builds a host
closure, so you do not need to run emanix or NixOS.

## Where a file goes

The module system decides. A Home Manager module goes in `home/` and in the
`imports` of `home/default.nix`. A NixOS module goes in `modules/`. `emanix.nix`
imports it if every host needs it. If not, it is a `nixosModules` output that
the consumer imports.

Declare an option on the tier that sets it. To read a Home Manager option from
a NixOS module, go through `config.home-manager.users.${config.emanix.username}`.
Do not declare the option twice.

## Rules

1. **One shape.** A fact about a machine or a person goes in the consumer
   flake: a host name, a user name, a key, a secret, a disk device, a hardware
   selection. A general ability goes here.
2. **`mkHost` arguments are invariants.** A value that the distribution sets
   with `mkDefault` is an opinion, and a consumer can replace it. To replace a
   `mkDefault` from nixpkgs, use `lib.mkOverride 500`: a plain definition in a
   consumer still wins. `services.speechd` in `emanix.nix` is the example.
3. **Host checks evaluate and never build.** They compute `toplevel.drvPath`
   under `builtins.unsafeDiscardStringContext`. An EWM host compiles from
   source, and a check must be safe to run on the machine in use.
4. **A check must be able to fail.** Add a case that fails, or say in the
   header why that is not possible.
5. **A comment gives one reason that the code does not show,** in one to three
   lines. Measurements, rejected alternatives and exit conditions go in
   `docs/decisions/<name>.md`, and the comment links to the record. Change the
   record when the decision changes.

## Add a module

1. Put the file in the tier of its module system.
2. Add it to the `imports` of `home/default.nix` or `emanix.nix`, or to the
   `nixosModules` output.
3. Give each new option a `description` that says what the consumer selects.
4. Add the option to the table in `README.md`.
5. Run the checks below. If no check evaluates the module, add one.

An `emanix.*` option for the consumer is correct only when consumers need
different values. For one host, use an argument of `mkHost` or a module in
`extraModules`.

## Names

- Files: `kebab-case.nix`.
- Nix attributes: `camelCase`.
- Options: lower case, under `emanix.`.
- NixOS settings keep the spelling of nixpkgs.

## Before a pull request

```bash
nix develop -c tests/static.sh
nix flake check
EMACS=$(nix build --no-link --print-out-paths .#emacs)/bin/emacs ./tests/init-guard.sh
```

`tests/static.sh` runs the linters, `tests/comment-tells.py`,
`nix flake check --no-build`, `tests/installer-modes.sh` and
`tests/gitconfig-writable.sh`. To run it before each push:

```bash
git config core.hooksPath .githooks
```

`tests/comment-tells.py` reports the marks of machine-written prose in comments
and Markdown, such as filler words, dashes used as punctuation, banner
lines and a comment longer than 15 lines. The rules are at the top of the file. To exempt a line, put `tell-ok`
on it or on the line before it.

These tests are not flake checks, because each needs something that a build
sandbox does not have:

| Test | Needs |
| --- | --- |
| `tests/installer-modes.sh` | The installer script and stub programs on `PATH` |
| `tests/gitconfig-writable.sh` | A scratch `$HOME` |
| `tests/init-guard.sh` | The distribution's Emacs, because it loads the real `config.el` |
| `nix build .#install-test -L` | KVM. It runs `fresh-emanix-install` in a VM against an empty disk, then boots the installed system |

`.github/workflows/ci.yml` runs `tests/static.sh` on each pull request. On
`main` it also builds every check, runs `init-guard.sh` and runs the install
test. If you change what CI runs, change this list.

`.github/workflows/release-watch.yml` runs `tests/release-watch.sh` each week.
It fails when nixpkgs has a stable branch newer than the one `flake.nix` names.

Write an imperative commit subject, one concern for each commit, and a body
that gives the reason. In the pull request, state what you measured and what
you rejected.
