# Keys never go through the store

**Applies to** `installer/iso.nix` and `installer/fresh-emanix-install`.

## Decision

No installer image carries key material, under any option. The image stages
the flake and nothing else. On the default path the target's host key is made
on the target. A fleet install reads keys at install time from a
`<host>-keys/` directory beside the repo, on a medium that the operator mounts
(`resolve_keys`), or from a prompt.

## Why

An image is assembled from `/nix/store`. Every file in it is a store path, the
store is world readable (mode 0555), and `environment.etc` entries are links
into it. A private key staged into an image has a world-readable copy on the
build machine and in every image built from that closure. No option order,
permission bit or `builtins.path` filter changes that.

The committed `keys/<host>_host_ed25519.pub` halves stay in the staged flake.
A public key is not a secret, and `staged_key_matches` verifies a staged
private half against it.

## The guard

`checks/iso-no-keys.nix` reads the two files without their comment lines. It
fails if key material is routed through the image, or if the image stages
more than one path. It fails at evaluation, so the pull request gate reports
it.
