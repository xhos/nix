{
  flake.modules.homeManager.blender = {pkgs, ...}: {
    home.packages = [pkgs.blender];

    persist.dirs = [".config/blender"];
  };
}
