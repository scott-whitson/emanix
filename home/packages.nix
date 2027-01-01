{ config, lib, pkgs, ... }:

{
  # btop, mpv and firefox are installed by their own programs.* modules.
  home.packages = with pkgs; [
    ripgrep
    fd
    jq
    fastfetch
    unzip
    xz
    file
    usbutils

    gh
    lazygit
    just
    nixpkgs-fmt
    deadnix
    statix

    # ruff is also what the Emacs config runs, so editor and CLI agree.
    python3
    ruff

    ffmpeg
    imagemagick
    # Dirvish preview needs one binary per file type: image, video, audio,
    # pdf, archive.
    vips
    ffmpegthumbnailer
    mediainfo
    poppler-utils
    p7zip

    curl
    wget
    mosh
    nmap
    iperf3

    # The typeface and the icon glyphs as separate fonts: the patched
    # nerd-fonts.jetbrains-mono is 20 times larger for the same rendering.
    jetbrains-mono
    nerd-fonts.symbols-only
    # Has the media-control glyphs (U+23F5, U+23F8, U+23FA) that TUIs use.
    noto-fonts
    # The Latin sub-families only. The `ibm-plex` meta-package adds 334 MB of
    # other scripts.
    ibm-plex.sans
    ibm-plex.serif
    ibm-plex.mono
  ] ++ lib.optionals config.emanix.gui [
    grim
    slurp
    wl-clipboard
    wf-recorder
    swappy
    # Its desktop entry is what EWM's launcher starts.
    ghostty
  ];
}
