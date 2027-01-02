{ config, lib, ... }:

{
  # Silences the AMD ACP boot warnings: without split devices WirePlumber does
  # not probe hw:acp. The HDMI and HDA cards still enumerate.
  xdg.configFile."wireplumber/wireplumber.conf.d/50-disable-alsa-split.conf" = lib.mkIf config.emanix.gui {
    text = ''
      monitor.alsa.properties = {
        api.alsa.split-enable = false
      }
    '';
  };
}
