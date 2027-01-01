# The distribution does not ship text-to-speech

**Applies to** `config.services.speechd` in `emanix.nix`.

## Decision

`services.speechd.enable = lib.mkOverride 500 false`. A host that needs a
screen reader writes `services.speechd.enable = true;`.

## Why

`nixos/modules/services/misc/graphical-desktop.nix` enables `services.speechd`
on every graphical desktop, which every EWM host is. The chain is
speech-dispatcher, espeak-ng, mbrola, mbrola-voices, and the voice data alone
is **645 MiB**. Nothing in the distribution calls it.

Measured with `nix path-info --closure-size -h` on a server toplevel:

| State | Closure |
| --- | --- |
| before importing `modules/ewm.nix` | 6.2 GiB |
| with `ewm.nix` imported | 7.4 GiB |
| with this override | 6.7 GiB |

## Why mkOverride 500

- `mkDefault` ties with that module's own `mkDefault true` and fails with
  "conflicting definition values".
- `mkForce` stops a host from disagreeing without its own `mkForce`.
- `mkOverride 500` outranks that module's `1000` and loses to a plain
  definition (`100`).
