_:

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
      createDirectories = true;
      setSessionVariables = true;
    };
  };
}
