{
  lib,
  pkgs,
  config,
  inputs,
  ...
}: {
  imports = [inputs.declarr.nixosModules.default];

  options.homelab.media.servarr.enable = lib.mkEnableOption "shared servarr (sonarr/radarr/prowlarr) infrastructure";

  config = lib.mkIf config.homelab.media.servarr.enable {
    # shared media directory
    systemd.tmpfiles.rules = [
      "d /media 0775 root media -"
      "d /media/recycle 0775 root media -"
    ];

    # declarr global config
    services.declarr = {
      enable = true;
      config.declarr = {
        stateDir = "/var/lib/declarr";
        formatDbRepo = "https://github.com/Dictionarry-Hub/Database";
        formatDbBranch = "stable";
        globalResolvePaths = [
          "$.*.config.host.apiKey"
          "$.*.config.host.password"
          "$.*.config.host.passwordConfirmation"
          "$.*.downloadClient.*.fields.password"
          "$.*.applications.*.fields.apiKey"
          "$.*.notification.*.fields.apiKey"
          "$.*.indexer.*.fields.password"
        ];
      };
    };

    # External indexers can be temporarily unavailable; avoid rapid retries.
    # prowlarr validates flaresolverr-tagged indexers through it on every apply
    systemd.services.declarr = {
      serviceConfig.RestartSec = "60s";
      path = [pkgs.git];
      wants = ["flaresolverr.service"];
      after = ["flaresolverr.service"];
      preStart = ''
        for i in $(seq 1 120); do
          ${lib.getExe pkgs.curl} -sf http://127.0.0.1:${toString config.services.flaresolverr.port}/ >/dev/null && exit 0
          sleep 1
        done
      '';
    };

    # shared secrets
    sops.secrets."media/password/qbit" = {
      group = "media";
      mode = "0440";
    };

    # media users and groups
    users = let
      mediaServices = ["sonarr" "radarr" "prowlarr"];
    in {
      users =
        lib.genAttrs mediaServices (name: {
          isSystemUser = true;
          group = name;
          extraGroups = ["media"];
        })
        // {declarr.extraGroups = ["media"];};
      groups = lib.genAttrs (mediaServices ++ ["media"]) (_: {});
    };

    # services without their own file
    services.flaresolverr.enable = true;
    homelab.exposedServices.flaresolverr = {
      port = config.services.flaresolverr.port;
      dashboard.group = null;
    };
  };
}
