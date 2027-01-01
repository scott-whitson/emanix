{ config, lib, pkgs, emanixLib, ... }:

let
  themeLib = emanixLib.theme { inherit pkgs; };
  # The build-time theme. The runtime theme switcher does not change Firefox.
  activePalette = themeLib.palettes.${config.emanix.theme};
in
{
  programs.firefox = lib.mkIf config.emanix.gui {
    enable = true;

    # The existing profile is at the legacy path, and the new default warns.
    configPath = ".mozilla/firefox";

    profiles.default = {
      userChrome = themeLib.firefoxChrome activePalette;

      settings = {
        "ui.systemUsesDarkTheme" = if activePalette.variant == "dark" then 1 else 0;
        "browser.tabs.firefoxview.enableCache" = true;

        "widget.use-xdg-desktop-portal.file-picker" = 1;
        "widget.use-xdg-desktop-portal.mime-handler" = 1;

        "browser.newtabpage.activity-stream.showSponsored" = false;
        "browser.newtabpage.activity-stream.showSponsoredTopSites" = false;
        "browser.newtabpage.activity-stream.default.sites" = "";

        # Without this Firefox ignores userChrome.css.
        "toolkit.legacyUserProfileCustomizations.stylesheets" = true;
      };
    };
  };
}
