{ config, lib, pkgs, ... }:

{
  config.programs.rofi = lib.mkIf config.programs.kitty.enable {
    settings.terminal = "${pkgs.kitty}/bin/kitty";
  } // {
    theme = lib.mkDefault ./theme.rafi;
  };
}
