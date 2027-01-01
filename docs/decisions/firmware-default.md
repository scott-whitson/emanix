# Redistributable firmware is on for every host

**Applies to** `hardware.enableRedistributableFirmware = lib.mkDefault true` in
`modules/base.nix`.

## Decision

Every host gets the firmware, graphical or not. It adds `linux-firmware`,
about **791 MiB** of closure, to hosts that cannot use it.

## Why

An install onto a laptop that then cannot see its wifi leaves the operator with
no network to fix it. A gate on the kind of host would put a host shape into
the distribution.

## How to decline

A host writes `hardware.enableRedistributableFirmware = false;`. No `mkForce`
is needed. An assertion in `modules/gpu.nix` rejects that value while
`emanix.hardware.gpu` is set, because that combination boots to a black screen.
