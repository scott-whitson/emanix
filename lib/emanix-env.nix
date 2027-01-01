# The environment every emanix surface exports: the zsh session, the systemd
# user manager and the EWM login session. Elisp reads these with `getenv`, which
# returns nil without an error for a variable nobody exported.
{ lib }:
{
  mkEmanixEnv =
    { src, role, theme }:
    lib.filterAttrs (_: v: v != null) {
      EMANIX = src.path;
      EMANIX_THEMES_DIR = src.themesDir;
      # The build-time theme. emanix-theme.el reads it once, on a machine with
      # no runtime theme state.
      EMANIX_THEME = theme;
      EMANIX_ROLE = role;
      EMANIX_BIN_DIR = src.binDir;
      EMANIX_DOTFILES = src.dotfilesPath;
    };
}
