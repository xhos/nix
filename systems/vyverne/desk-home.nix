{pkgs, ...}: {
  stylix.image = pkgs.fetchurl {
    url = "http://pics.xhos.dev/u/qdoTSk.png";
    sha256 = "sha256-erGaHT7ElOBFn4uHAMoHEhujgP+B6UVnYO4jAgYxObc=";
  };
  stylix.base16Scheme = "${pkgs.base16-schemes}/share/themes/material-darker.yaml";

  impermanence.enable = true;

  modules = {
    rofi.enable = true;
    spicetify.enable = true;
    discord.enable = true;
    secrets.enable = true;
    telegram.enable = true;
    fonts.enable = true;
    rclone.enable = true;
  };

  wm = "hyprland";
  bar = "aard";
  shell = "zsh";
  prompt = "starship";
  browser = "zen";

  mainMonitor = "Microstep MAG 274UPF E2 0x00000001";

  hyprland.execOnce = [
    "spotify"
    "materialgram"
  ];
}
