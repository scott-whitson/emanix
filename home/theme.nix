{ config, lib, pkgs, emanixSrc, ... }:

{
  options.emanix = {
    theme = lib.mkOption {
      # An enum, because every reader of this key falls back without an error
      # on a name that matches no palette.
      type = lib.types.enum (lib.attrNames (import ../lib/themes.nix { inherit pkgs; }).palettes);
      default = "catppuccin-mocha";
      description = "Build-time theme name. A key in lib/palettes.json.";
    };

    gui = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Machine has a graphical session. Gates Wayland tools, GUI apps, and ghostty config.";
    };

    role = lib.mkOption {
      type = lib.types.str;
      default = "workstation";
      description = ''
        A label for the kind of host, set by mkHost from its `role` argument
        and exported as EMANIX_ROLE. The distribution selects nothing on it;
        the consumer's modules do.
      '';
    };

    src = {
      path = lib.mkOption {
        type = lib.types.str;
        # Without liveElisp there may be no checkout, so name the store copy.
        default =
          if config.emanix.src.liveElisp
          then "${config.home.homeDirectory}/projects/emanix"
          else emanixSrc;
        description = "Path to the emanix source checkout (used for live-editable config).";
      };
      dotfilesPath = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "/home/alice/projects/dotfiles";
        description = "Path to the consumer's checkout, exported as EMANIX_DOTFILES. Null when the host has none.";
      };
      themesDir = lib.mkOption {
        type = lib.types.str;
        default = toString (import ../lib/theme-tree.nix { inherit pkgs; });
        description = "Path to the themes directory the active-theme tooling reads from.";
      };
      binDir = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Path to the helper-script directory put first on PATH by the shell, and resolved from elisp through $EMANIX_BIN_DIR.";
      };
      liveElisp = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Symlink emacs elisp out-of-store from the emanix checkout for live editing. Disable on hosts with no checkout; elisp is then copied into the store (edits need a rebuild).";
      };
    };
  };
}
