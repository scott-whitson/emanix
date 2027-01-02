{ config, lib, ... }:

let
  emanixEnv = (import ../lib/emanix-env.nix { inherit lib; }).mkEmanixEnv {
    inherit (config.emanix) src role theme;
  };
  # On a host that starts EWM from the session unit, a session that ended
  # cleanly stays down. ec starts it and waits for EWM's socket.
  ecStartSession = lib.optionalString (config.emanix.ewm.enable && config.emanix.ewm.sessionUnit.enable) ''
    if ! emacsclient -e t >/dev/null 2>&1; then
      echo "ec: starting the EWM session..." >&2
      systemctl --user reset-failed ewm-session.service 2>/dev/null
      systemctl --user start ewm-session.service
      local tries=0
      until [[ "$(_ec_ewm_socket)" == \"* ]]; do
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
    # Keeps zsh's files in $HOME and silences the default-change warning.
    dotDir = config.home.homeDirectory;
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
    };

    initContent = ''
      # Show the hostname in the prompt over SSH.
      if [[ -n "$SSH_CLIENT" ]]; then
        PROMPT='(%m) %{$fg_bold[green]%}%p %{$fg[cyan]%}%c %{$fg_bold[blue]%}$(git_prompt_info) %{$reset_color%}'
      fi

      # Prints EWM's socket as a Lisp string, or nil when the daemon does not
      # run the compositor.
      _ec_ewm_socket() {
        emacsclient -e '(and (fboundp (quote ewm-socket)) (ewm-socket))' 2>/dev/null
      }

      # ec opens a GUI frame on EWM's socket when the daemon runs the
      # compositor, and on this shell's Wayland display otherwise. A consumer
      # may define ec_precheck to refuse a frame its host cannot show.
      ec() {
        if (( $+functions[ec_precheck] )); then ec_precheck || return 1; fi
        ${ecStartSession}
        local display
        display=$(_ec_ewm_socket)
        display=''${display//\"/}
        [[ "$display" == nil ]] && display=
        display=''${display:-$WAYLAND_DISPLAY}
        if [[ -n "$display" ]]; then
          # Reuse a visible GUI frame: a new frame costs about 270 ms.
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

  home.sessionVariables = {
    EDITOR = lib.mkDefault "emacsclient";
    VISUAL = lib.mkDefault "emacsclient";
  } // emanixEnv;

  # mkBefore keeps these ahead of a consumer's entries, with ~/.local/bin first.
  home.sessionPath = lib.mkBefore ([ "$HOME/.local/bin" ]
    ++ lib.optional (config.emanix.src.binDir != null) config.emanix.src.binDir);

  # The Emacs daemon is a user service and does not start from a login shell,
  # so it needs the same variables from the user manager.
  systemd.user.sessionVariables = emanixEnv;
}
