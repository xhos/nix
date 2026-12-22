{inputs, ...}: {
  flake.modules.homeManager.desktop = {
    config,
    lib,
    ...
  }: {
    imports = [inputs.aard.homeManagerModules.default];

    config = lib.mkIf (config.bar == "aard") {
      persist.dirs = [".config/aard"];

      programs.aard = {
        enable = true;
        # live checkout, so qml edits hot-reload without a rebuild
        source = "${config.home.homeDirectory}/Projects/aard";
      };
    };
  };
}
