{ lib, ... }:

{
  xdg = {
    enable = true;
    mime.enable = true;
    mimeApps.enable = true;

    userDirs = {
      enable = true;
      # Off, so Home Manager does not create ~/Desktop and the rest.
      createDirectories = lib.mkDefault false;
      setSessionVariables = true;
    };
  };
}
