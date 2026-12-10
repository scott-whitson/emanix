{ config, lib, pkgs, ... }:

{
  # User-level packages installed via Home Manager.
  # NB: element ORDER below is derivation-load-bearing for emanix — the gui
  # splices sit exactly where those packages originally were. Reordering (or
  # merging the gui blocks) changes the emanix system drv and forces a
  # rebuild; re-check the toplevel drvPath if you restructure.
  # System-level packages (Docker, etc.) live in the NixOS layer.
  home.packages = with pkgs; [
    # CLI essentials
    ripgrep
    fd
    jq
    # NO htop and NO btop here. btop.nix's `programs.btop.enable' installs
    # btop already -- listing it here too put the same derivation in
    # home.packages twice, the same shape as the mpv and firefox overlaps
    # noted below. htop went with it on 2026-09-10: two system monitors for
    # one job, and btop is the one that is actually configured.
    fastfetch
    unzip
    xz
    file
    usbutils # lsusb — camera/device detection

    # Developer tools
    gh
    lazygit
    nodejs # JS runtime for the web toolchain below
    just
    nixpkgs-fmt
    deadnix
    statix

    # Python toolchain. Nothing Python-shaped was installed on this box before
    # 2026-08-07 — not even an interpreter. ruff does lint + format, and is
    # also what the Emacs config drives, so editor and CLI agree.
    python3
    ruff

    # Web toolchain, added 2026-08-20. djlint reformats Jinja2 templates;
    # prettier does HTML and CSS. Both are what the Emacs config drives, so
    # editor and CLI agree — the same arrangement as ruff above.
    #
    # `prettier`, NOT `nodePackages.prettier`: nodePackages was removed from
    # nixpkgs and that attribute no longer evaluates.
    djlint
    prettier

    # Media (CLI)
    ffmpeg
    imagemagick
    # Dirvish's preview pane (emacs/config.el) shells out one binary per file
    # type and this build of dirvish keeps a dispatcher whose binary is missing
    # rather than dropping it, so the pane just fails to render that type. One
    # line below per dispatcher: vipsthumbnail = image (libvips, which nixpkgs
    # builds with libraw, so camera RAW thumbnails work), ffmpegthumbnailer =
    # video, mediainfo = audio, pdftoppm = pdf, 7z = archive.
    vips
    ffmpegthumbnailer
    mediainfo
    poppler-utils
    p7zip

    # Media (GUI): NOT listed here. mpv.nix's `programs.mpv.enable`, gated on
    # the same config.emanix.gui, already supplies it — nixpkgs's top-level
    # `pkgs.mpv` is itself a wrapper with pname "mpv-with-scripts" (even with
    # an empty scripts list), so adding it here too collided with mpv.nix's
    # wrapped derivation in this same buildEnv (two different
    # "mpv-with-scripts" outputs, both providing bin/mpv).
  ] ++ [
    # Network
    curl
    wget
    mosh
    nmap
    iperf3
  ] ++ lib.optionals config.emanix.gui [
    # Wayland tools
    grim
    slurp
    wl-clipboard
    wf-recorder
    swappy

    # No notifications: libnotify was dropped 2026-08-08. There is no daemon to
    # receive them — mako went with the Hyprland stack and EWM implements no
    # org.freedesktop.Notifications service — so notify-send had nothing to talk
    # to. Reinstate libnotify AND a daemon together if desktop notifications
    # are ever wanted back.

    # Terminal — config lives in ghostty.nix; the package (and its XDG
    # desktop entry, which EWM's s-d launcher needs) is installed here.
    ghostty

    # GUI apps. NOT firefox: firefox.nix's programs.firefox installs it (with the
    # catppuccin theming), and listing it here too put two identical firefox
    # entries in home.packages. Same shape as the mpv/mpv-with-scripts overlap.
  ] ++ [
    # Fonts — every node: pgtk emacs under WSLg reads nix-profile fonts
    #
    # jetbrains-mono is the TYPEFACE (11.9 MiB); symbols-only is JUST the Nerd
    # Font icon glyphs (4.7 MiB), reached by fontconfig fallback. This replaced
    # nerd-fonts.jetbrains-mono, which is the same typeface with the icons
    # patched into every weight and style — 222.5 MiB for the identical
    # rendering. emacs/config.el asks for "JetBrains Mono" accordingly; asking
    # for "JetBrainsMono Nerd Font" here would find nothing.
    jetbrains-mono
    nerd-fonts.symbols-only
    # Symbol fallback for TUIs in ghostel (Claude Code's ⏵ ⏸ ⏺). No JetBrains
    # face — nor Nerd Font's symbol set — covers the media-control block
    # U+23F5/23F8/23FA, so emacs drew hex-tofu boxes. NotoSansSymbols2 (in
    # this package) is the only thing in nixpkgs checked that has them.
    # Picked up by fontconfig fallback. Reaching the private-use glyphs needs
    # the fontset wiring in emacs/config.el; a note here once claimed
    # set-fontset-font was inert on this build, and config.el corrects that.
    noto-fonts
    # Prose faces for emanix-prose-mode (markdown/org rendered as documents).
    # Plex Serif for body, Plex Sans for headings — a designed companion to
    # a monospace, so it sits next to JetBrainsMono code blocks without
    # clashing.  Serif body with sans headings is the usual pairing for prose:
    # the serif is the easier of the two to read at a column width.
    #
    # The Latin sub-families ONLY, never the bare `ibm-plex' meta-package:
    # that one joins every script family and closes over 334 MB (Chinese SC
    # 118, Chinese TC 77, Japanese 76, Korean 27, plus Arabic/Devanagari/
    # Hebrew/Thai/Condensed/Math/Mono). These two are the identical OTFs the
    # meta-package symlinks to, at 11.1 MB the pair.
    ibm-plex.sans
    ibm-plex.serif
  ]
  # ghostty for non-gui hosts that opt in (WSLg is the case that motivates it).
  # gui hosts already get it from the gui block above — appended HERE so their
  # list is
  # byte-identical (order is derivation-load-bearing, see the note at the top).
  ++ lib.optional (config.emanix.ghostty.enable && !config.emanix.gui) pkgs.ghostty;
}
