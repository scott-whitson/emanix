{ config, lib, ... }:

let
  # liveElisp links into the checkout, so elisp edits need no rebuild.
  # Otherwise the elisp is copied into the store.
  link = f:
    if config.emanix.src.liveElisp
    then config.lib.file.mkOutOfStoreSymlink "${config.emanix.src.path}/emacs/${f}"
    else ../emacs + "/${f}";
in
{
  options.emanix.emacs.extraPackages = lib.mkOption {
    type = lib.types.functionTo (lib.types.listOf lib.types.package);
    default = _: [ ];
    description = ''
      Emacs packages the consuming flake adds to the distribution's Emacs
      build, as a function of the package set: `epkgs: [ epkgs.s ]`. A
      function, so the consumer never names the Emacs variant.
    '';
  };

  # No default: a host whose Emacs module sets no base must fail to evaluate.
  options.emanix.emacs.base = lib.mkOption {
    type = lib.types.package;
    description = ''
      The Emacs derivation this host's Emacs packages are built from. Set by
      modules/ewm.nix on EWM hosts and by home/emacs-daemon.nix on the rest.
      A consumer builds its own Emacs packages against it.
    '';
  };

  config = {
    # fallback.el and config.el must be listed: the loader ignores a missing
    # file without an error.
    xdg.configFile = lib.genAttrs'
      [ "early-init.el" "init.el" "lisp" "fallback.el" "config.el" ]
      (f: lib.nameValuePair "emacs/${f}" { source = link f; });

    # A graphical frame on the running daemon, on the Wayland GDK backend.
    xdg.desktopEntries.emacsclient = {
      name = "Emacs Client";
      genericName = "Text Editor";
      comment = "Edit text";
      exec = "env GDK_BACKEND=wayland emacsclient -c %F";
      icon = "emacs";
      categories = [ "Development" "TextEditor" ];
      mimeType = [
        "text/english"
        "text/plain"
        "text/x-makefile"
        "text/x-c++hdr"
        "text/x-c++src"
        "text/x-chdr"
        "text/x-csrc"
        "text/x-java"
        "text/x-moc"
        "text/x-pascal"
        "text/x-tcl"
        "text/x-tex"
        "application/x-shellscript"
        "text/x-c"
        "text/x-c++"
      ];
      settings = {
        Keywords = "Text;Editor;";
        StartupWMClass = "Emacsd";
      };
    };
  };
}
