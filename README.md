# Emanix, a NixOS distribution

**Emanix** (**Em**acs + **Nix**OS) is a NixOS distribution with Emacs as the
desktop. The manual for the user of a machine is [emanix.net](https://emanix.net).
This file is the reference for the flake.

The distribution supplies one shape: a base system, Emacs, the EWM compositor,
a shell, a terminal, a theme system and a first-boot command. A consumer flake
supplies the facts about each machine.

| The distribution supplies | The consumer supplies |
| --- | --- |
| The NixOS base system | The list of machines |
| Emacs and the EWM compositor | The hardware of each machine |
| The shell and the terminal | The disk device and the encryption decision |
| The theme system | The network, the keys and the secrets |
| The `emanix-firstboot` command | The content of that command, and the personal Home Manager modules |

The distribution holds no host name, user name, key or secret. It selects no
hardware module automatically.

## Install a machine

1. Download the installer image.

   ```bash
   curl -LO https://github.com/scott-whitson/emanix/releases/latest/download/emanix-installer.iso
   curl -LO https://github.com/scott-whitson/emanix/releases/latest/download/SHA256SUMS
   ```

2. Verify the image.

   ```bash
   sha256sum -c SHA256SUMS
   gh attestation verify emanix-installer.iso --repo scott-whitson/emanix
   ```

   The checksum finds a damaged download. The attestation records the
   repository, the workflow and the commit that built the image.

3. Write the image to a USB stick. Replace `/dev/sdX` with the device of the stick.

   ```bash
   sudo dd if=emanix-installer.iso of=/dev/sdX bs=4M status=progress conv=fsync
   ```

4. Start the target machine from the stick.
5. Run the installer.

   ```bash
   sudo fresh-emanix-install
   ```

6. Answer the questions: host name, user name, disk encryption, filesystem,
   swap size and graphics driver.
7. Type `yes` to erase the disk and install.
8. Restart the machine.
9. Log in, then run `emanix-init`. The command copies the generated
   configuration from `/etc/nixos` to `~/flake` as a git repository.

The installer runs only from the Emanix installer image. To select the disk,
add `--disk /dev/X`. To see the preflight checks and stop, add `--check-only`.

The image carries no key. The installer makes the host key on the target. The
installed machine rebuilds from `emanix-distro/`, a copy of the distribution
that the installer puts beside the generated flake.

### Install without a terminal

1. Put the password of the new user in the environment.

   ```bash
   read -rsp 'password for the new user: ' EMANIX_USER_PASSWORD; echo
   export EMANIX_USER_PASSWORD
   ```

2. Send the answers on standard input. Answer `n` to encryption, because LUKS
   asks for its passphrase on the terminal.

   ```bash
   printf 'myhost\nalice\nn\n\n\n\nyes\n' | sudo -E fresh-emanix-install
   ```

## Build the installer image

1. Build the image. The command prints the path of the ISO.

   ```bash
   nix run github:scott-whitson/emanix#iso
   ```

2. To build the image and write it to a device, add the device.

   ```bash
   nix run github:scott-whitson/emanix#iso -- /dev/sdX
   ```

To build an image that carries your own flake:

1. Import `nixosModules.installer` in the image configuration.
2. Set `emanix.installer.flake` to your flake.

To install a host that has secrets:

1. Put the repository on a removable medium.
2. Put the host keys in a `<host>-keys/` directory beside the repository.
3. Start the target machine from the installer image.
4. Run `sudo fresh-emanix-install <host>`.

## Add a host

1. Make a flake from the template.

   ```bash
   nix flake init -t github:scott-whitson/emanix
   ```

2. Follow the steps in the `README.md` that the template writes.

A flake that holds many hosts calls `lib.mkHost` for each one:

```nix
{
  inputs.emanix.url = "github:scott-whitson/emanix";
  outputs = { emanix, ... }: {
    nixosConfigurations.myhost = emanix.lib.mkHost {
      hostName = "myhost";
      role = "workstation";                     # a label; it selects nothing
      username = "alice";
      hardware = ./myhost-hardware.nix;         # optional
      extraModules = [ ./myhost-system.nix ];   # NixOS modules
      homeModules = [ ./alice-home.nix ];       # Home Manager modules for alice
    };
  };
}
```

- Put the Home Manager settings of the user in `homeModules`. Do not write
  `home-manager.users.alice` in `extraModules`.
- For a graphical session, add `emanix.nixosModules.ewm` to `extraModules`.
- For a disk layout, add `disko.nixosModules.disko` and the result of
  `emanix.lib.mkDisk { device, luks, filesystem, swapSize }` to `extraModules`.
- For per-model hardware settings, add
  `emanix.inputs.nixos-hardware.nixosModules.<name>` to `extraModules`.

## Switch the theme

- To switch between the last dark theme and the last light theme, press `C-c v`.
- To select a theme by name, run `M-x emanix/theme-set`.
- To set the theme that a host builds with, set `emanix.theme` to a key in
  `lib/palettes.json`.

`lib/themes.nix` makes the configuration of every themed program (Emacs, EWM,
Ghostty, the text-mode tools) from one palette. `lib/theme-tree.nix` writes one
directory for each palette.

## Flake outputs

| Output | Function |
| --- | --- |
| `lib.mkHost` | Composes a machine |
| `lib.mkDisk` | Makes a disko layout |
| `nixosModules.default` | The core. `mkHost` imports it |
| `nixosModules.ewm` | The compositor |
| `nixosModules.installer` | The installer image, for a consumer's own flake |
| `templates.default` | The template for `nix flake init` |
| `packages.installerIso` | The installer image |
| `packages.iso` | Builds the image, and writes it to a device |
| `packages.emacs` | The distribution's Emacs without a host |

## Options

The Home Manager options go in `homeModules`. The NixOS options go in
`extraModules`. [emanix.net](https://emanix.net/docs/configuration.html) has the
full descriptions.

| Option | Tier | Function |
| --- | --- | --- |
| `emanix.username` | NixOS | The user of the machine. `mkHost` sets it |
| `emanix.hardware.gpu` | NixOS | `"amd"`, `"intel"` or `null`. Loads the driver in the initrd |
| `emanix.firstboot.text`, `emanix.firstboot.runtimeInputs` | NixOS | The body of the `emanix-firstboot` command. The build checks the script |
| `emanix.installer.flake` | NixOS | The flake that an installer image carries |
| `emanix.role` | Home Manager | A label. `mkHost` sets it, and the shell exports it as `EMANIX_ROLE` |
| `emanix.theme` | Home Manager | The name of the palette |
| `emanix.gui` | Home Manager | The machine has a graphical session |
| `emanix.git.userName`, `emanix.git.userEmail` | Home Manager | The git identity |
| `emanix.emacs.extraPackages` | Home Manager | Emacs packages that the consumer adds, as a function: `epkgs: [ epkgs.s ]` |
| `emanix.emacs.neomacs.enable` | Home Manager | Build the Emacs of this host on Neomacs |
| `emanix.emacs.base` | Home Manager | The Emacs build. The distribution sets it. A consumer only reads it |
| `emanix.ewm.enable` | Home Manager | The distribution sets it. Do not set it |
| `emanix.ewm.sessionUnit.enable`, `emanix.ewm.sessionUnit.environment` | Home Manager | Start the EWM session from a user unit, for a host whose EWM runs inside another compositor |
| `emanix.src.path` | Home Manager | The checkout of the distribution |
| `emanix.src.liveElisp` | Home Manager | Link the Emacs Lisp files from `emanix.src.path`. An edit then needs a restart of Emacs and no rebuild |
| `emanix.src.dotfilesPath`, `emanix.src.binDir` | Home Manager | The checkout and the script directory of the consumer. The default is `null` |
| `emanix.src.themesDir` | Home Manager | The theme tree. A consumer with its own palettes sets it |

## Layout

```text
flake.nix            the outputs and the checks
emanix.nix           the core: the NixOS modules that every host imports
modules/             NixOS modules: base, init, firstboot, gpu, ewm
home/                Home Manager modules; home/default.nix imports them
emacs/               init.el, config.el, fallback.el, lisp/, test/, packages.nix
lib/                 mkHost, mkDisk, the palettes and the theme generators
installer/           the image module, fresh-emanix-install, emanix-init
templates/default/   the template for `nix flake init`
checks/              the flake checks
tests/               the scripts that the checks and CI run
docs/decisions/      why a value is what it is
```

## Run the checks

1. Run all checks.

   ```bash
   nix flake check
   ```

2. To evaluate the checks and build nothing, add `--no-build`.

[`CONTRIBUTING.md`](CONTRIBUTING.md) has the linters and the three tests that
are not flake checks.
