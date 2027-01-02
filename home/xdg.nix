{
  xdg = {
    enable = true;
    mime.enable = true;
    # Home Manager ignores a consumer's xdg.mimeApps.defaultApplications unless
    # this is on.
    mimeApps.enable = true;

    userDirs = {
      enable = true;
      setSessionVariables = true;
    };
  };
}
