{
  config,
  pkgs,
  lib,
  ...
}: let
  pkg = import ../../../../../pkgs/trek.nix {inherit pkgs;};
  dir = "/var/lib/trek";
  appDir = "${dir}/app";
in {
  options.homelab.trek.enable = lib.mkEnableOption "enable trek";

  config = lib.mkIf config.homelab.trek.enable {
    sops.secrets."env/trek".restartUnits = ["trek.service"];

    homelab.exposedServices.trek = {
      port = 3001;
      exposed = true;
    };

    homelab.backup.services.trek = {
      paths = [
        "${dir}/data"
        "${dir}/uploads"
        "/var/backup/trek"
      ];
    };

    users.users.trek = {
      isSystemUser = true;
      group = "trek";
      home = dir;
    };
    users.groups.trek = {};

    persist.dirs = [
      dir
      "/var/backup/trek"
    ];

    systemd.services.trek = {
      description = "TREK travel planner";
      after = ["network-online.target"];
      wants = ["network-online.target"];
      wantedBy = ["multi-user.target"];

      environment = {
        NODE_ENV = "production";
        HOST = "127.0.0.1";
        PORT = "3001";
        APP_URL = "https://trek.${config.homelab.config.domain}";
        ALLOWED_ORIGINS = "https://trek.${config.homelab.config.domain}";
        FORCE_HTTPS = "true";
        TRUST_PROXY = "1";
        ALLOW_INTERNAL_NETWORK = "false";
        KITINERARY_EXTRACTOR_PATH = "${pkgs.kdePackages.kitinerary}/libexec/kf6/kitinerary-extractor";
      };

      serviceConfig = {
        ExecStart = lib.getExe pkg;
        EnvironmentFile = config.sops.secrets."env/trek".path;
        User = "trek";
        Group = "trek";
        StateDirectory = ["trek" "trek/app" "trek/data" "trek/uploads"];
        StateDirectoryMode = "0700";
        BindReadOnlyPaths = ["${pkg}/share/trek:${appDir}"];
        WorkingDirectory = "${appDir}/server";
        Restart = "on-failure";
        RestartSec = 5;

        CapabilityBoundingSet = "";
        LockPersonality = true;
        NoNewPrivileges = true;
        PrivateDevices = true;
        PrivateTmp = true;
        ProtectClock = true;
        ProtectControlGroups = true;
        ProtectHome = true;
        ProtectHostname = true;
        ProtectKernelLogs = true;
        ProtectKernelModules = true;
        ProtectKernelTunables = true;
        ProtectProc = "invisible";
        ProtectSystem = "strict";
        RemoveIPC = true;
        RestrictAddressFamilies = ["AF_INET" "AF_INET6" "AF_UNIX"];
        RestrictNamespaces = true;
        RestrictRealtime = true;
        RestrictSUIDSGID = true;
        SystemCallArchitectures = "native";
        SystemCallFilter = ["@system-service"];
        SystemCallErrorNumber = "EPERM";
      };
    };

    systemd.services.restic-dump-trek = {
      description = "Dump Trek SQLite database before backup";
      requiredBy = ["restic-backups-trek.service"];
      before = ["restic-backups-trek.service"];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = pkgs.writeShellScript "dump-trek" ''
          set -eu
          ${pkgs.sqlite}/bin/sqlite3 ${dir}/data/travel.db ".backup '/var/backup/trek/travel.db.tmp'"
          mv /var/backup/trek/travel.db.tmp /var/backup/trek/travel.db
        '';
      };
    };

    systemd.tmpfiles.rules = ["d /var/backup/trek 0750 root root -"];
  };
}
