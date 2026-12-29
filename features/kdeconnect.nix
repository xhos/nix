{
  flake.modules.nixos.kdeconnect = {pkgs, ...}: {
    programs.kdeconnect = {
      enable = true;
      package = pkgs.valent;
    };
  };

  flake.modules.homeManager.kdeconnect = {
    persist.dirs = [".config/valent" ".cache/valent"];
  };
}
