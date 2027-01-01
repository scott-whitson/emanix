# The emanix installer ISO: a minimal NixOS live system that carries the flake
# and the install script. It carries no keys, because every file in an image is
# in /nix/store, which is world readable. See
# docs/decisions/keys-never-in-the-store.md.
#
# A consuming flake imports this module and sets emanix.installer.flake to its
# own repo.
{ pkgs, lib, nixpkgs, disko, config, ... }:

let
  cfg = config.emanix.installer;

  # `keys` stays: it holds only the public halves the installer verifies a
  # staged private key against.
  stagedRepo = builtins.path {
    name = "emanix-flake";
    path = cfg.flake;
    filter = p: _t:
      let b = builtins.baseNameOf p;
      in b != ".git" && b != "result" && b != ".superpowers";
  };

  diskoPkg = disko.packages.${pkgs.system}.default or pkgs.disko;
in
{
  imports = [ "${nixpkgs}/nixos/modules/installer/cd-dvd/installation-cd-minimal.nix" ];

  options.emanix.installer = {
    flake = lib.mkOption {
      type = lib.types.path;
      default = ../.;
      description = "Path to the flake repo the ISO stages at /etc/emanix/flake.";
    };
  };

  config = {
    isoImage.volumeID = "emanix"; # boot menu + mount label

    # Under /etc, not /mnt: disko mounts the target at /mnt and would hide it.
    environment.etc = {
      "emanix/flake".source = stagedRepo;
      "issue".text = ''
        ══ emanix installer ════════════════════════════════════════════
          flake : /etc/emanix/flake
          keys  : minted on the target, or read from <repo>-keys/ beside a
                  repo you staged yourself -- never from this image
          install a host:  sudo fresh-emanix-install <host> [--disk /dev/X]
            new machine:     sudo fresh-emanix-install        (asks, then installs)
            unattended:      EMANIX_USER_PASSWORD=... sudo -E fresh-emanix-install
                             (answers from stdin; LUKS must be answered 'n')
            check only:      sudo fresh-emanix-install <host> --check-only
            remote access:   set one at the console, then ssh nixos@<ip>
                             (sudo passwd nixos -- the kernel cmdline is
                             world-readable, so it is not offered here)
          ═════════════════════════════════════════════════════════════════
      '';
    };

    environment.systemPackages = with pkgs; [
      exfatprogs # mounting arbitrary USB sticks
      dosfstools
      diskoPkg
      (pkgs.writeShellScriptBin "fresh-emanix-install" (builtins.readFile ./fresh-emanix-install))
    ];

    # iwd as the NetworkManager backend, so nmtui and iwctl both work.
    networking.networkmanager.wifi.backend = "iwd";

    # Neither module orders the pair, and NetworkManager reports wlan0
    # unavailable when it starts before iwd.
    systemd.services.NetworkManager = {
      wants = [ "iwd.service" ];
      after = [ "iwd.service" ];
    };

    # The nixos user has an empty password, so nothing can log in over ssh
    # until one is set at the console.
    services.openssh = {
      enable = true;
      settings.PasswordAuthentication = true;
    };

    nix.settings.experimental-features = [ "nix-command" "flakes" ];
  };
}
