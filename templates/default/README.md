# An emanix host

`host.nix` and the `username` in `flake.nix` hold the facts about this machine.
All other files read from them.

## Set up

If `fresh-emanix-install` made this repository, both are set. Go to step 3.

1. Set `username` in `flake.nix`.
2. Edit `host.nix`:
   - `gpu`: `"amd"`, `"intel"` or `null`. This loads the graphics driver in the
     initrd. A graphical machine with the wrong value boots to a black screen.
   - `hardwareModule`: optional. The name of a
     [nixos-hardware](https://github.com/NixOS/nixos-hardware) module for your
     machine, such as `"lenovo-thinkpad-t14-amd-gen5"`. Keep `null` if you do
     not know it.
3. Generate the hardware module:

       sudo nixos-generate-config --show-hardware-config > hardware-configuration.nix

4. Rebuild:

       sudo nixos-rebuild switch --flake .#$(nix eval --raw -f host.nix hostName)

## Update emanix

A repository from `fresh-emanix-install` contains `emanix-distro/`, a copy of
the distribution, and its `emanix` input is `path:./emanix-distro`. The machine
rebuilds offline from that copy, and `nix flake update` does not change it.

To follow upstream, set the `emanix` input to `github:scott-whitson/emanix`,
then run `nix flake update emanix`.

A repository from `nix flake init -t github:scott-whitson/emanix` already
follows upstream.

`nixpkgs` and `disko` follow the revisions that emanix pins, so
`nix flake update emanix` is the command that updates them.

Documentation: https://emanix.net
