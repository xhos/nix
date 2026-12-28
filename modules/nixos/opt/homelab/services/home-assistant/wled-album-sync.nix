{
  config,
  inputs,
  lib,
  ...
}: {
  imports = [inputs.wled-album-sync.nixosModules.default];

  config = lib.mkIf config.homelab.home-assistant.enable {
    sops.secrets."env/wled-album-sync".restartUnits = ["wled-album-sync.service"];

    services.wled-album-sync = {
      enable = true;
      wledUrls = ["http://10.0.0.32" "http://10.0.0.132" "http://10.0.0.133"];
      ledfxUrls = ["http://vyverne.ts.xhos.dev:8888" "http://averne.ts.xhos.dev:8888"];
      port = 9123;

      homeAssistant = {
        url = "http://${config.homelab.config.homelabLocalIP}:8123";
        entity = "media_player.yandex_station_xk0000000000000286720000e2296918";
      };

      spotify.clientId = "27bab5ed9bd8438a801980f52ba273ce";

      envFile = config.sops.secrets."env/wled-album-sync".path;
    };
  };
}
