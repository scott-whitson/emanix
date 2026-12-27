# Emanix — a walkthrough

This document explains the distribution. Read it one time to understand the
distribution. Read `README.md` after that for the interface.
[emanix.net](https://emanix.net) is the manual for the user of a machine.

The text uses Simplified Technical English. Most sentences are shorter than 25
words. The text uses the active voice. One word has one meaning.

## Words used in this document

- **the distribution** — Emanix. This repository.
- **the consumer** — the flake that uses the distribution. A personal
  configuration repository is a consumer.
- **machine** — one computer.
- **module** — one Nix file that adds configuration.
- **option** — one setting with a name, a type, and a default.
- **tier** — one group of modules for one module system.
- **compose** — to build one machine from the modules.

## 1. What the distribution does

The distribution supplies a base system. The base system uses Emacs as the
desktop. The distribution supplies one shape. The consumer composes the shape of
each machine.

The distribution makes one promise:

> Any Emanix machine can be built again from the configuration alone. If a
> setting is not in a flake, the setting does not exist.

## 2. One shape, and the consumer

The distribution does not hold a machine name, a user name, a key, a secret, or
a disk layout. The consumer supplies all of these parts.

The division is one rule:

> A general ability belongs in the distribution. A fact about one machine
> belongs in the consumer.

| The distribution supplies | The consumer supplies |
| --- | --- |
| The NixOS base system | The list of machines |
| Emacs, and the EWM compositor | The hardware of each machine |
| The shell and the terminal | The partition layout of each disk |
| The theme system | The network and the secrets |
| The first-boot convention | The personal Home Manager layer |

### There are no roles

An earlier version had three profiles, one per role. The
files were deleted on 2026-08-30. Each file held the same modules at the end.
What the files held was the SHAPE of a machine. A distribution can supply the
ability to do a thing. A distribution cannot know which machine needs the
thing.

The distribution now supplies one shape. The consumer adds the rest with
`extraModules`. A machine that needs the compositor imports
`nixosModules.ewm` directly.

`role` remains an argument of `mkHost`. The distribution records the value. The
consumer reads the value. The value selects nothing.

## 3. The two tiers

The modules are divided into two tiers. The division is by **module system**.
The module system decides how you import the file. Therefore the division is
useful.

```text
home/       the Home Manager tier: the settings of one user
modules/    the NixOS tier: the settings of the machine
```

**`home/`** holds 13 modules and one aggregate. The aggregate is
`home/default.nix`. The aggregate imports the other 13 modules. The file
`flake.nix` gives the aggregate to Home Manager.

**`modules/`** holds six modules:

| Module | Function |
| --- | --- |
| `base.nix` | The base system: the user, the shell, the Nix settings, and garbage collection. It does not set the network |
| `init.nix` | The `emanix-init` command. The command adopts a generated configuration into a repository |
| `firstboot.nix` | The first-boot convention |
| `gpu.nix` | One option for the graphics hardware. The default is `null` |
| `firmware.nix` | The default for the redistributable firmware |
| `ewm.nix` | The EWM compositor service |

`gpu.nix` and `firmware.nix` supply an ABILITY. They do not hold a hardware
fact. Which graphics card a machine has is a fact about the machine. That fact
belongs in the consumer.

An earlier version called these tiers `ioshi/i-intelligence`,
`ioshi/os-system`, and `ioshi/hi-hardware`. The three names were a story about
what configuration is ABOUT. The story was true, but the division was not
useful: `i-intelligence` held 48 of the 53 files, and `hi-hardware` held no
hardware fact. The names are gone. The story stays in this paragraph.

## 4. How a machine is composed

One function composes every machine. The function is `lib.mkHost`.

```nix
myhost = emanix.lib.mkHost {
  hostName    = "myhost";
  role        = "workstation";   # a label. It selects nothing
  username    = "alice";
  hardware    = ./myhost-hardware.nix;   # optional
  extraModules = [ ./myhost-system.nix ];  # NixOS modules
  homeModules  = [ ./alice-home.nix ];     # Home Manager modules
};
```

`mkHost` does six steps:

1. It loads the distribution core, `emanix.nix`.
2. It sets `emanix.username` from the `username` argument.
3. It sets `emanix.role` from the `role` argument.
4. It loads the Home Manager module and the aggregate in `home/`.
5. It loads the `hardware` file, if the consumer supplies one.
6. It loads each module in `extraModules`.

Use `homeModules` for the settings of the user. Do not write
`home-manager.users.alice` in `extraModules`. `mkHost` knows the user name
already. A second copy of the name is how the two copies become different.

## 5. The public interface

A consumer uses these outputs.

| Output | Function |
| --- | --- |
| `nixosModules.emanix` | The distribution core. `default` is the same module |
| `nixosModules.ewm` | The compositor. Import the module if the machine needs a desktop |
| `nixosModules.installer` | The installer. The consumer supplies the keys |
| `lib.mkHost` | The composer of a machine |
| `lib.mkDisk` | The disk layout builder |
| `templates.default` | The template for `nix flake init` |
| `packages.installerIso` | The installer image |

### The options

The options use the name `emanix.*`. The name tells the reader which repository
holds the option. `emanix.*` is in this repository.

| Option | Function |
| --- | --- |
| `emanix.username` | The user of the machine |
| `emanix.role` | The label, a free string. The default is `workstation` |
| `emanix.theme` | The name of the palette |
| `emanix.gui` | The machine has a screen |
| `emanix.git.userName`, `emanix.git.userEmail` | The git identity |
| `emanix.emacs.extraPackages` | The Emacs packages of the consumer |
| `emanix.emacs.base` | The Emacs build that those packages compile against. The distribution sets it. Do not set it by hand |
| `emanix.hardware.gpu` | The graphics option. The default is `null` |
| `emanix.firstboot.runtimeInputs`, `emanix.firstboot.text` | The first-boot script |
| `emanix.src.*` | The paths of the two checkouts |
| `emanix.ewm.enable` | Set by the distribution. Do not set it by hand |
| `emanix.ewm.sessionUnit.enable`, `emanix.ewm.sessionUnit.environment` | Start the EWM session from a user unit instead of the tty1 login, for a host whose EWM nests in another compositor. The environment names that compositor's socket |
| `emanix.installer.flake` | The flake an installer image carries. It is the only thing the image carries |

## 6. The directory tree

```text
emanix.nix      the core. It imports the modules of the NixOS tier
flake.nix       the outputs, the composer, and the checks
home/           the Home Manager tier. home/default.nix is the aggregate
modules/        the NixOS tier
emacs/          the Emacs configuration: init.el, config.el, lisp/, test/
lib/            mkHost, mkDisk, the palettes, and the theme renderer
installer/      the installer image and the install script
checks/         the tests of the distribution
tests/          the shell and Python tests that the checks call
templates/      the template that `nix flake init` uses
docs/           the maintained records (decisions/) and work in progress (superpowers/)
```

## 7. The theme system

One file holds every palette. The file is `lib/themes.nix`. A palette holds the
colors for every part of the system: Emacs, EWM, Ghostty, and the text-mode
tools. Therefore a color changes in one place.

The file `lib/theme-tree.nix` reads the palettes. It writes one directory for
each palette. Each directory holds every file that the system reads at the
moment of a theme change. The build writes this tree into the store.

The option `emanix.theme` selects the palette of a machine. The option
`emanix.src.themesDir` holds the path of the tree. A consumer with its own
palettes overrides this path.

## 8. The paths, and the two kinds of change

The distribution reads two checkouts. The two paths have different jobs, and
the difference is easy to lose.

**`emanix.src.path`** is the checkout of the DISTRIBUTION. Under `liveElisp`
the default is `~/projects/emanix`; otherwise it is the distribution's own repo
as a store path, so a host with no checkout still names something that exists.

The Emacs Lisp files in `emacs/` are delivered from this checkout through a
symbolic link. The option is `emanix.src.liveElisp`, and the default is `true`.
Therefore an edit to a Lisp file changes the running Emacs after a restart.
You do not rebuild for this.

The Nix modules are different. The flake reads the modules from the PINNED
revision. An edit to a module does nothing until you commit the edit, push it,
and update the input in the consumer.

> A host can therefore run Lisp files that are newer or older than its own pin.
> The screen shows nothing about this. The command `dot-drift-check` in the
> consumer reports the difference.

**`emanix.src.dotfilesPath`** is the checkout of the CONSUMER, WHEN the
consumer keeps one: it is null on a host built from the distribution alone, and
nothing requires it. The distribution ships no `bin/` directory, so a consumer
with helper scripts sets `emanix.src.binDir`.

## 9. The installer

The distribution builds a keyless image. The image holds no key.

```bash
nix run github:scott-whitson/emanix#iso
```

Boot it and install a machine straight from `templates/default`, with no
consumer flake involved:

```bash
sudo fresh-emanix-install
```

No host argument is needed: the target's host key is minted on the target,
which is why carrying no key is correct for this path.

No image carries a key, and none can: a NixOS image is assembled from
`/nix/store`, which is world readable, so a key in an image is a key published.
A fleet that wants its own keys at install time puts them on a removable medium
and stages a `<host>-keys/` directory beside the repo, which is what
`fresh-emanix-install`'s `resolve_keys` reads. The consumer builds its own image
and sets one option:

| Option | Function |
| --- | --- |
| `emanix.installer.flake` | The consumer flake that the image carries, and the only thing it carries |

An interactive install writes a new host, and the flake it writes is pinned to
the distribution in the image: the image's own tree is copied in as
`emanix-distro/` and the `emanix` input points at it by relative path. The
installed machine therefore rebuilds from the distribution it was installed
with, offline, whatever upstream main has moved on to since. A declared host is
unaffected — its flake is the consumer's, and the image carries it as it is.

An install can also run with no terminal at all. The prompts read stdin, and the
password step takes its password from `EMANIX_USER_PASSWORD`, which is fed to
`chpasswd` on a pipe rather than as an argument. It has to work that way: the
interactive step runs `passwd`, which reads /dev/tty and discards queued input at
every prompt, so a scripted run cannot answer it and would block at the final
step — with the machine already installed and nothing on screen to say why.
LUKS still prompts, so an unattended install answers `n` there.

Start THAT image on the target machine. Then run this command:

```bash
sudo fresh-emanix-install <machine>
```

The command does four steps. It partitions the disk. It copies the system. It
puts the host key in the machine. It prepares the first boot.

## 10. The first-boot convention

The distribution supplies a place for the steps, and it supplies nothing else.
The distribution owns the CONVENTION and the build-time check. The consumer owns
the content.

The distribution puts one command on the PATH of the installed system. The name
of the command is `emanix-firstboot`. The operator runs the command one time
after the first boot.

```nix
emanix.firstboot = {
  runtimeInputs = [ pkgs.tailscale ];
  text = '' ... '';
};
```

The build checks the script. A broken script fails the build. A broken script
does not fail the first boot. The first boot is the one moment when nobody can
read a screen.

## 11. The checks

The command `nix flake check` composes one throwaway machine twice — once for
each of two role labels — and runs every check below. The two differ only in
that label: `role` selects no modules, so both evaluate the same system. What
they assert is that the host evaluates, and that the `homeModules` seam is
exercised. The checks test the distribution against itself. Most read a
recorded file. No check reaches a network service. The two `role-*` checks
compute a derivation path and build nothing. `checks/check-index.nix` asserts this table names every check.

| Check | What it finds |
| --- | --- |
| `role-workstation`, `role-server` | The host evaluates under each label (both are one composition — `role` selects no modules); the `homeModules` seam is exercised too |
| `palette-contrast` | The colors of every palette have enough contrast |
| `palette-colour` | Every palette fills the 26-slot contract with distinct colours, ordered ramps and a legible cursor; prints each palette's APCA body-text Lc. Gates the au-themes mapping in `lib/au.nix`. See `tests/theme-colour.py` |
| `palette-freshness` | `lib/au-palettes.json` matches what the pinned au-themes revision regenerates. See `lib/au.nix` for how to refresh it |
| `template-host` | The template evaluates, with the compositor module, and a host built from the distribution alone names no consumer `bin/` or checkout. The template is the only thing a new user has |
| `disk-layout` | The disk layout agrees with the recorded layout |
| `hardware-gpu` | The GPU option reaches the kernel modules |
| `theme-switch` | The theme switch works |
| `prose` | The prose renderer works, including the drawn org table (markdown rendering belongs to `markdown-modern`, which `checks/prose.nix` does not claim) |
| `autoloads` | `emanix-autoloads-load` loads each packaged `<pkg>-autoloads.el` on `load-path`, so packaged commands exist before their libraries load. Emacs here runs without `package.el`, which would otherwise do it |
| `terminal` | `C-c t` opens ghostel where its library is present, `eat` on a build without native modules, and the built-in `ansi-term` after that |
| `welcome` | The welcome buffer finds its dismissal marker and its configuration repository, and shows the EWM keys only under EWM. `emanix-ewm.el` configures no output |
| `modeline-segments` | The extension point for the consumer works |
| `ewm-screenshot` | PrintScreen's capture orchestration (slurp, grim, the save/copy choice). An EWM host has `grim` and `slurp` when `emanix.gui` is false |
| `ewm-session-unit` | With `emanix.ewm.sessionUnit.enable` the session starts from a user unit that restarts on status 15, and the tty1 login hook is gone. Without it the hook stays and no unit exists |
| `welcome-keys` | Every key in the welcome text is a real key |
| `retired-names` | No live `.nix` file names a directory that was renamed on 2026-08-30 |
| `check-index` | Every check is named in this table |
| `decisions-index` | Every decision record is linked from its index |
| `comment-budget` | No comment block runs past 30 consecutive lines |
| `iso-no-keys` | No key material and no second path is staged into the installer image |
| `platform-neutral` | No file outside the history directories names a host platform or one of the author's hosts, no `.el` or `.nix` file names an ordo symbol, and the shared Emacs package list carries none of ordo's dependencies |

The directory `tests/` holds the shell and Python tests. Some are called by a
check. Four are not, and cannot be: they want a live filesystem, a real
subprocess, a scratch `$HOME`, or a nested `nix eval`.

- `disk-layout.sh` — `checks/disk-layout.nix` covers the same fixture diff, so
  this file holds only the cases a build sandbox cannot have.
- `installer-modes.sh` — it runs the real installer script with `--check-only`.
- `init-guard.sh` — it runs Emacs in batch mode. It needs the distribution's own
  Emacs, because it tests the loader against a real `config.el`:
  `EMACS=$(nix build --no-link --print-out-paths .#emacs)/bin/emacs ./tests/init-guard.sh`
- `gitconfig-writable.sh` — it needs a scratch `$HOME` and no store, because it
  pins what happens when home-manager's managed git config is read-only.

The file `.github/workflows/ci.yml` runs all of them. A cheap job runs on every
pull request: it evaluates every check with `nix flake check --no-build`, builds
the one check it names (`retired-names`), and builds no closure. A slow job runs
on `main` and builds every check, because six of them build Emacs.

## 12. How to change the distribution

Use this sequence.

1. Read the file that you will change.
2. Change the file.
3. Run `nix flake check`. This step finds most errors.
4. Run the linters and the shell tests. The commands are in `CONTRIBUTING.md`.
   CI runs the same commands.
5. If the change removes a module or moves a module, update the consumer. The
   consumer names paths in this repository.
6. Commit the change. Push it.
7. In the consumer, update the input:
   `nix flake lock --update-input emanix`.
8. Apply the change to the machines.

Step 5 is the step that is easy to forget. The consumer holds the paths of this
repository in its comments and in its checks. A move in this repository without
a change in the consumer breaks the consumer.

## 13. What the distribution does not own

These parts belong to the consumer. Do not add them here.

- A machine name, a user name, a key, or a secret.
- A disk layout, and the device name of a disk.
- A network name, a tailnet, or a login server.
- The settings of the personal Home Manager layer.
- The list of Emacs packages that one person needs.
- A hardware fact, such as the model of a graphics card.

The reason is one sentence: the distribution does not know the machine.
