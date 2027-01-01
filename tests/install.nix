# Runs fresh-emanix-install in a VM against an empty disk, then boots the
# installed system. Build it with `nix build .#install-test -L`. It is a
# package because it builds a whole emanix host, which the checks never do.
#
# The VM has no network. Every flake input and the expected system are in its
# store, so nixos-install rebuilds only what the generated host changes. It
# does not boot the ISO image: the installer node is a plain NixOS VM that
# carries the same script and the same staged flake.
{ pkgs, self, mkHost, disko }:
let
  inherit (pkgs) lib;

  # The installed system needs the test driver's backdoor.
  repo = pkgs.runCommand "emanix-flake" { } ''
    cp -r ${self} $out
    chmod -R u+w $out
    cd $out/templates/default
    cat > test.nix <<'NIX'
    { modulesPath, ... }: { imports = [ (modulesPath + "/testing/test-instrumentation.nix") ]; }
    NIX
    sed -i 's|\./configuration\.nix|& ./test.nix|' flake.nix
    grep -q test.nix flake.nix
  '';

  # What the installer generates for the answers in the test script.
  expected = (mkHost {
    hostName = "testbox";
    role = "workstation";
    username = "tester";
    hardware = { modulesPath, ... }: {
      imports = [
        (modulesPath + "/profiles/qemu-guest.nix")
        (modulesPath + "/testing/test-instrumentation.nix")
      ];
    };
    extraModules = [
      disko.nixosModules.disko
      (import ../lib/disk.nix { device = "/dev/vda"; luks = false; filesystem = "btrfs"; swapSize = "0"; })
      ../templates/default/configuration.nix
      ../modules/ewm.nix
    ];
  }).config.system.build;

  # What nixos-install needs to rebuild the derivations that differ from
  # `expected`: those that name the flake's store path or the detected hardware.
  buildTools = pkgs: with pkgs; [ stdenvNoCC lndir makeShellWrapper libcap-text-verifier ];

  inputsOf = flake: lib.concatMap (i: [ i.outPath ] ++ inputsOf i) (lib.attrValues (flake.inputs or { }));

  common.virtualisation = {
    diskImage = "./target.qcow2"; # /dev/vda on both nodes
    diskSize = 32 * 1024;
    cores = 8;
    memorySize = 8192;
    useEFIBoot = true;
  };
in
pkgs.testers.runNixOSTest {
  name = "emanix-install";

  nodes.installer = { pkgs, modulesPath, ... }: {
    imports = [
      common
      (modulesPath + "/profiles/base.nix")
    ];
    # The installer runs from /dev/vdb and leaves /dev/vda for the target.
    virtualisation = {
      emptyDiskImages = [ 1024 ];
      rootDevice = "/dev/vdb";
      fileSystems."/".autoFormat = true;
    };

    environment.etc."emanix/flake".source = repo;
    environment.systemPackages = [
      disko.packages.${pkgs.stdenv.hostPlatform.system}.default
      (pkgs.writeShellScriptBin "fresh-emanix-install" (builtins.readFile ../installer/fresh-emanix-install))
    ];

    # The installer's network check pings this name.
    networking.hosts."127.0.0.1" = [ "cache.nixos.org" ];
    nix.settings = {
      experimental-features = [ "nix-command" "flakes" ];
      substituters = lib.mkForce [ ];
      # nixos-install copies from this VM's store. Without this it rebuilds
      # every text file of `expected`, and those builds need a compiler.
      always-allow-substitutes = true;
      connect-timeout = 1;
    };

    system.extraDependencies = lib.unique (inputsOf self) ++ [
      expected.toplevel
      expected.destroyFormatMount
      expected.destroyFormatMountNoDeps
    ] ++ buildTools pkgs;
  };

  # Only the QEMU settings matter: it boots whatever the installer wrote.
  nodes.target = {
    imports = [ common ];
    virtualisation = {
      useBootLoader = true;
      useDefaultFilesystems = false;
      efi.keepVariables = false;
      fileSystems."/" = { device = "/dev/disk/by-label/unused"; fsType = "ext4"; };
    };
  };

  testScript = ''
    installer.start()
    installer.wait_for_unit("multi-user.target")
    installer.succeed("udevadm settle")

    # Answers: username, LUKS, filesystem, swap, graphics, wipe, reboot.
    installer.succeed(
        "printf 'tester\\nn\\n\\n\\n\\nyes\\nn\\n'"
        " | EMANIX_USER_PASSWORD=secret fresh-emanix-install testbox --disk /dev/vda >&2"
    )
    installer.shutdown()

    target.state_dir = installer.state_dir
    target.start()
    target.wait_for_unit("multi-user.target")
    assert target.succeed("hostname").strip() == "testbox"
    target.succeed("passwd -S tester | grep -q '^tester P '")
    target.succeed("grep -qF path:./emanix-distro /etc/nixos/flake.nix")
    target.succeed("test -s /etc/nixos/flake.lock")
    target.succeed("su - tester -c 'emacs --version'")
    target.shutdown()
  '';
}
