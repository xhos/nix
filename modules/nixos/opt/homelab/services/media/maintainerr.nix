{
  config,
  lib,
  pkgs,
  ...
}: let
  port = 6246;
in {
  options.homelab.media.maintainerr.enable = lib.mkEnableOption "maintainerr cleanup of watched media";

  config = lib.mkIf config.homelab.media.maintainerr.enable {
    homelab.exposedServices.maintainerr = {
      inherit port;
      dashboard.group = "media";
    };

    persist.dirs = ["/var/lib/maintainerr"];

    systemd.services.maintainerr = {
      description = "Maintainerr";
      wantedBy = ["multi-user.target"];
      after = ["network.target" "jellyfin.service" "sonarr.service" "radarr.service"];
      environment = {
        DATA_DIR = "/var/lib/maintainerr";
        UI_HOSTNAME = "127.0.0.1";
        UI_PORT = toString port;
      };
      serviceConfig = {
        ExecStart = lib.getExe pkgs.maintainerr;
        User = "maintainerr";
        Group = "maintainerr";
        StateDirectory = "maintainerr";
        Restart = "on-failure";
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectHome = true;
        ProtectSystem = "strict";
      };
    };

    users.users.maintainerr = {
      isSystemUser = true;
      group = "maintainerr";
    };
    users.groups.maintainerr = {};
  };
}
