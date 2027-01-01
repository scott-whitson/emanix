{ config, lib, pkgs, emanixLib, ... }:

let
  themeLib = emanixLib.theme { inherit pkgs; };
  inherit (themeLib) palettes ghostty;
in
{
  config = lib.mkIf config.emanix.gui {
    # Every palette is rendered; the runtime switcher links theme.conf to one.
    # theme.conf is not declared here: a second owner would make Home Manager
    # move the runtime symlink aside at every activation.
    home.file = lib.mapAttrs'
      (name: palette: lib.nameValuePair
        ".config/ghostty/themes/${name}.conf"
        { text = ghostty palette; })
      palettes
    // {
      ".config/ghostty/config" = {
        text = ''
          config-file = theme.conf

          font-family = JetBrains Mono
          font-size = 12

          cursor-style = bar
          cursor-style-blink = false

          window-padding-x = 6
          window-padding-y = 6
          window-decoration = false
          confirm-close-surface = false

          working-directory = home
          window-inherit-working-directory = false
          tab-inherit-working-directory = false

          scrollback-limit = 10000

          copy-on-select = clipboard

          keybind = clear
          keybind = super+c=copy_to_clipboard
          keybind = super+v=paste_from_clipboard
          keybind = alt+w=copy_to_clipboard
          keybind = ctrl+y=paste_from_clipboard
        '';
      };
    };
  };
}
