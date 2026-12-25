{ config, lib, ... }:

let
  # The env every emanix surface exports, defined once (lib/emanix-env.nix) and
  # used by the two surfaces this file owns: the login shell's variables and the
  # systemd user manager's.
  emanixEnv = (import ../lib/emanix-env.nix { inherit lib; }).mkEmanixEnv {
    src = config.emanix.src;
    role = config.emanix.role;
    theme = config.emanix.theme;
  };
  # ec's extra step on a host that starts EWM from the session unit
  # (emanix.ewm.sessionUnit). A session that ended cleanly stays down: the unit
  # restarts only on a failure or a restart request, and gives up after a
  # burst of failures. So start it and wait for EWM's socket.
  ecStartSession = lib.optionalString (config.emanix.ewm.enable && config.emanix.ewm.sessionUnit.enable) ''
    if ! emacsclient -e t >/dev/null 2>&1; then
      echo "ec: starting the EWM session..." >&2
      # The unit fails for good after five starts in a minute.
      systemctl --user reset-failed ewm-session.service 2>/dev/null
      systemctl --user start ewm-session.service
      local tries=0
      until [[ "$(emacsclient -e '(and (fboundp (quote ewm-socket)) (ewm-socket))' 2>/dev/null)" == \"* ]]; do
        if (( ++tries > 30 )); then
          echo "ec: the EWM session did not come up in 30s. See ~/.local/state/ewm/session.log, and session.log.crash for the first failure." >&2
          return 1
        fi
        sleep 1
      done
    fi
  '';
in

{
  programs.zsh = {
    enable = true;
    # Lock the legacy dotDir (home dir) to silence the 26.05 default-change
    # warning without moving zsh's dotfiles. Revisit (XDG) in emanix v2.
    dotDir = config.home.homeDirectory;
    enableCompletion = true;
    autosuggestion.enable = true;
    syntaxHighlighting.enable = true;

    oh-my-zsh = {
      enable = true;
      theme = "robbyrussell";
      plugins = [
        "git"
        "sudo"
        "systemd"
        "command-not-found"
      ];
      custom = "$ZSH/custom";
    };

    sessionVariables = {
      EDITOR = "emacsclient";
      VISUAL = "emacsclient";
      PAGER = "less";
    } // emanixEnv;

    initContent = ''
      # Prepend hostname in parentheses when SSH'd in, so you always
      # know which machine you're on.
      if [[ -n "$SSH_CLIENT" ]]; then
        PROMPT='(%m) %{$fg_bold[green]%}%p %{$fg[cyan]%}%c %{$fg_bold[blue]%}$(git_prompt_info) %{$reset_color%}'
      fi

      # Helper scripts live in the CONSUMER's checkout, not the distro's —
      # the distro ships no bin/. UNSET on a host built from the
      # distribution alone; a consumer that keeps helper scripts sets
      # emanix.src.binDir and gets them first on PATH.
      ${lib.optionalString (config.emanix.src.binDir != null) ''
        export PATH="$EMANIX_BIN_DIR:$PATH"
      ''}

      # Local bin
      export PATH="$HOME/.local/bin:$PATH"

      # NO fzf, zoxide or starship hooks. All three were `command -v' (or
      # /usr/share) guarded sources carried over from the stow/apt era, and
      # none of the three has ever been in this flake -- so all three were
      # guards that could only ever take their false branch. "If it is not in
      # the flake, it does not exist" has to cut both ways or the shell init
      # becomes a list of things that might be true somewhere. Removed
      # 2026-09-10. Reinstate the hook and the package together, or neither.
      #
      # starship additionally contradicted the oh-my-zsh robbyrussell theme
      # set above: had it ever been installed, the last prompt assignment
      # would have won and the declared theme would have been a no-op.

      # Theme state markers. The new path first, then the pre-rename one
      # (migrated by emanix/theme-init) so a shell that starts before Emacs
      # has migrated the marker does not lose the theme.
      if [[ -f "$HOME/.config/emanix/active-theme" ]]; then
        export ACTIVE_THEME="$(cat "$HOME/.config/emanix/active-theme")"
      elif [[ -f "$HOME/.config/dotfiles/active-theme" ]]; then
        export ACTIVE_THEME="$(cat "$HOME/.config/dotfiles/active-theme")"
      fi

      # Refresh PATH from Nix profiles on every shell
      if [[ -d /nix/var/nix/profiles/default/bin ]]; then
        export PATH="/nix/var/nix/profiles/default/bin:$PATH"
      fi

      # Emacs clients. ec opens a GUI frame on the display Emacs should draw
      # on: EWM's own socket when the daemon runs the compositor, so a shell
      # outside the session still lands inside it, and this shell's Wayland
      # display otherwise. Wayland is preferred because a GUI Emacs over X11
      # warns and crashes, and $DISPLAY is often set beside $WAYLAND_DISPLAY.
      #
      # A consumer may define ec_precheck to refuse a frame its host cannot
      # show; ec runs it first and stops if it fails.
      ec() {
        if (( $+functions[ec_precheck] )); then ec_precheck || return 1; fi
        ${ecStartSession}
        local display
        display=$(emacsclient -e '(and (fboundp (quote ewm-socket)) (ewm-socket))' 2>/dev/null)
        display=''${display//\"/}
        [[ "$display" == nil ]] && display=
        display=''${display:-$WAYLAND_DISPLAY}
        if [[ -n "$display" ]]; then
          # Reuse a visible frame instead of paying for a new one: measured
          # 2026-10-27, make-frame cost 274 ms cold against 34 ms warm,
          # and the cold frame is the whole wait before the first keypress.
          # `framep' is `t' for a tty frame, so the predicate skips tty and
          # invisible frames -- the daemon keeps a stale invisible one.
          local raise='(let ((f (seq-find (lambda (f) (and (not (eq (framep f) (quote t))) (eq (frame-parameter f (quote visibility)) (quote t)))) (frame-list)))) (if f (progn (select-frame-set-input-focus f) (raise-frame f) t) (error "ec: no frame")))'
          if emacsclient -d "$display" -e "$raise" >/dev/null 2>&1; then
            [[ $# -eq 0 ]] || emacsclient -d "$display" "$@"
          else
            emacsclient -c -d "$display" "$@"
          fi
        else
          emacsclient -c "$@"
        fi
      }
      et() { emacsclient -t "$@"; }
    '';
  };

  # The same values, exported to the SYSTEMD USER MANAGER as well as the
  # shell. A systemd user service does not start from a login shell, so
  # programs.zsh.sessionVariables above never reaches one — and the Emacs
  # daemon is exactly such a service. Without this, elisp that resolves
  # $EMANIX_BIN_DIR (the EWM firefox slot) gets an empty string and expands
  # to a bare relative path — and emanix-welcome.el's $EMANIX_DOTFILES read
  # would go the same way for a daemon-only session.
  #
  # The daemon is the case that must work, not the one that may be missed, so
  # the reason is a property of the daemon rather than of any one reader. Both
  # EMANIX_BIN_DIR and EMANIX_DOTFILES are UNSET when their option is null —
  # a host built from the distribution alone — and a consumer that keeps
  # helper scripts sets emanix.src.binDir to get them first on PATH.
  #
  # The list itself is in lib/emanix-env.nix, shared with the shell's copy
  # above and with the EWM login session in modules/ewm.nix. It used to be
  # spelled out three times, and the copies had already drifted: this one was
  # missing EMANIX_ROLE, and the EWM session was missing EMANIX and
  # EMANIX_ROLE too. The failure is silent, because every reader is an elisp
  # `getenv' that returns nil for a variable nobody exported.
  #
  # HM writes these to ~/.config/environment.d/, which the user manager reads
  # at start: changing them needs `systemctl --user daemon-reload` plus a
  # restart of the affected service, not just a rebuild.
  systemd.user.sessionVariables = emanixEnv;
}
