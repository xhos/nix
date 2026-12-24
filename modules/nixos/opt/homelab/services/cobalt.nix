{
  config,
  lib,
  pkgs,
  ...
}: let
  domain = config.homelab.config.domain;
  apiPort = 9000;
  webPort = 8088;
  apiUrl = "https://cobalt-api.${domain}/";
  pkg = import ../../../../../pkgs/cobalt.nix {
    inherit pkgs apiUrl;
    webHost = "cobalt.${domain}";
  };
in {
  options.homelab.cobalt.enable = lib.mkEnableOption "cobalt media downloader";

  config = lib.mkIf config.homelab.cobalt.enable {
    homelab.exposedServices = {
      cobalt = {
        port = webPort;
        dashboard.group = "tools";
      };
      cobalt-api = {
        port = apiPort;
        dashboard.group = null;
      };
    };

    services.caddy.virtualHosts."http://:${toString webPort}" = {
      listenAddresses = ["127.0.0.1"];
      extraConfig = ''
        root * ${pkg.web}
        encode zstd gzip
        header {
          Cross-Origin-Opener-Policy same-origin
          Cross-Origin-Embedder-Policy require-corp
        }

        try_files {path} {path}.html {path}/index.html
        file_server
      '';
    };

    systemd.services.cobalt = {
      description = "cobalt api";
      after = ["network-online.target"];
      wants = ["network-online.target"];
      wantedBy = ["multi-user.target"];

      environment = {
        API_URL = apiUrl;
        API_LISTEN_ADDRESS = "127.0.0.1";
        API_PORT = toString apiPort;
        CUSTOM_INNERTUBE_CLIENT = "VISIONOS";
      };

      serviceConfig = {
        ExecStart = lib.getExe pkg;
        DynamicUser = true;
        Restart = "on-failure";
      };
    };
  };
}
