{ lib, ... }:

{
  xdg = {
    enable = true;
    mime.enable = true;
    mimeApps.enable = true;

    # The directories keep Home Manager's defaults. Which directory each one
    # names is a fact about a person's home, so a consumer that wants a
    # different layout sets `xdg.userDirs.<name>` in its own flake.
    userDirs = {
      enable = true;
      # Off: the defaults would mint ~/Desktop, ~/Projects and the rest in every
      # home, beside the lower-case ~/projects the template uses. A consumer
      # that sets its own layout turns this on.
      createDirectories = lib.mkDefault false;
      setSessionVariables = true;
    };
  };
}
