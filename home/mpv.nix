{ config, lib, ... }:

{
  programs.mpv = lib.mkIf config.emanix.gui {
    enable = true;
    config.ytdl-format = "bestvideo[height<=?1080][vcodec!=?vp9]+bestaudio/best";
  };
}
