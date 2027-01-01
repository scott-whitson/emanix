{ config, lib, ... }:

{
  options.emanix.git = {
    userName = lib.mkOption {
      type = lib.types.str;
      default = "emanix user";
      description = "Git user.name. Set per-host by the consuming flake.";
    };
    userEmail = lib.mkOption {
      type = lib.types.str;
      default = "user@example.invalid";
      description = "Git user.email. Set per-host by the consuming flake.";
    };
  };

  config = {
    programs.git = {
      enable = true;
      lfs.enable = true;
      # For local overrides, such as a work email.
      includes = [{ path = "~/.gitconfig.local"; }];
      settings = {
        user = {
          name = config.emanix.git.userName;
          email = config.emanix.git.userEmail;
        };
        core = { autocrlf = "input"; };
        init = { defaultBranch = "main"; };
        pull = { rebase = true; };
        push = { autoSetupRemote = true; };
        rebase = { autoStash = true; };
        alias = {
          lg = "log --oneline --graph --decorate --all";
          st = "status -s";
          ci = "commit -v";
          co = "checkout";
          br = "branch";
          unstage = "reset HEAD --";
          last = "log -1 HEAD";
          amend = "commit --amend --no-edit";
          fixup = "commit --fixup";
          squash = "commit --squash";
        };
      };
      ignores = [
        ".DS_Store"
        "*.swp"
        "*.swo"
        "*~"
        ".direnv"
        ".envrc"
      ];
    };

    programs.diff-so-fancy = {
      enable = true;
      enableGitIntegration = true;
    };

    # `git config --global` writes ~/.gitconfig when it exists, and otherwise the
    # managed file, which is read-only. Git reads one global file, so the
    # writable file must include the managed one.
    #
    # ponytail: `git config --global --get` does not follow includes, so it
    # sees only this file. Upgrade path: seed the managed values into it.
    home.activation.gitconfigWritable = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      if [[ ! -v DRY_RUN ]] && [[ ! -e "$HOME/.gitconfig" ]]; then
        # Two printfs: only the format string expands \t.
        {
          printf '%s\n' \
            '# Yours: git and anything else is free to write here.' \
            '# emanix manages ~/.config/git/config (read-only) and git reads only' \
            '# ONE global file -- this one -- so the managed file is included' \
            '# below it. Anything set after the include wins over the defaults.' \
            '[include]'
          printf '\t%s\n' 'path = ~/.config/git/config'
        } > "$HOME/.gitconfig"
        chmod 600 "$HOME/.gitconfig"
      fi
    '';
  };
}
