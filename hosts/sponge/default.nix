{
  lib,
  ...
}:
{
  system = "arm64-darwin";
  username = "andrey";
  publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICISXN76Z8A910ttATq46VO/KY1Qw5zOIua04oSZbDe3";
  desktopBackground = "/System/Library/Desktop Pictures/Solid Colors/Black.png";
  theme = {
    colorscheme = {
      name = "randomhue";
      lighterShade = 30;
      blackBg = false;
    };
    tmux = {
      pane = "subtle";
      border = "all";
      bg = "inactive";
    };
  };
  extraModules = with lib.extras; [
    unattended
    dev
  ];
}
