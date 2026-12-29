{
  flake.modules.nixos.kdeconnect = {pkgs, ...}: {
    programs.kdeconnect = {
      enable = true;
      package = pkgs.valent; # starts itself through xdg autostart
    };
  };

  flake.modules.homeManager.kdeconnect = {
    persist.dirs = [".config/valent" ".cache/valent"];
  };
}
