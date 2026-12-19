{ config, lib, ... }:

{
  # GUI-only: programs.mpv.enable unconditionally pulls in the mpv package,
  # which would put it on headless hosts.
  #
  # The distribution installs the player and sets one line. Volume, cache,
  # scaling, key bindings and scripts are a person's taste, and a consumer
  # sets them through the same `programs.mpv` options.
  config = lib.mkIf config.emanix.gui {
    programs.mpv = {
      enable = true;
      # The distribution's one mpv.conf line.
      config.ytdl-format = "bestvideo[height<=?1080][vcodec!=?vp9]+bestaudio/best";
    };
  };
}
