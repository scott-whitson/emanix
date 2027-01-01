{
  imports = [
    ./theme.nix
    ./emacs.nix
    ./git.nix
    ./zsh.nix
    ./ghostty.nix
    ./packages.nix
    ./xdg.nix
    ./emacs-daemon.nix
    ./firefox.nix
    ./btop.nix
    ./mpv.nix
    ./wireplumber.nix
  ];

  programs.home-manager.enable = true;
}
