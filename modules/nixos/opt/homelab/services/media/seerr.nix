{
  config,
  lib,
  ...
}: {
  options.homelab.media.seerr.enable = lib.mkEnableOption "seerr media requests";

  config = lib.mkIf config.homelab.media.seerr.enable {
    homelab.exposedServices.seerr = {
      port = config.services.seerr.port;
      dashboard.group = "media";
    };

    persist.dirs = ["/var/lib/seerr"];

    services.seerr = {
      enable = true;
      stateRevision = 1;
    };

    systemd.services.seerr.environment.HOST = "127.0.0.1";

    systemd.services.seerr.serviceConfig = {
      DynamicUser = lib.mkForce false;
      User = "seerr";
      Group = "seerr";
      ExecStart = lib.mkOverride 40 (lib.getExe config.services.seerr.package);
    };

    users.users.seerr = {
      isSystemUser = true;
      group = "seerr";
    };
    users.groups.seerr = {};
  };
}
