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
    # managed file, which is read-only. Git reads both files, and ~/.gitconfig
    # wins, so an empty one is enough.
    home.activation.gitconfigWritable = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      if [[ ! -v DRY_RUN ]] && [[ ! -e "$HOME/.gitconfig" ]]; then
        install -m 600 /dev/null "$HOME/.gitconfig"
      fi
    '';
  };
}
