{inputs, ...}: {
  flake.modules.nixos.assetto-garage = {config, ...}: let
    domain = config.homelab.config.domain;
    srp = config.homelab.assetto-server.instances.srp;
    garage = config.services.assetto-garage;
    rconPort = 9610;
  in {
    imports = [inputs.assetto-garage.nixosModules.default];
    system.extraDependencies = [inputs.assetto-garage];

    services.assetto-garage = {
      enable = true;
      url = "https://assetto.${domain}";
      owners = ["76561198866784053"];
      contentDir = srp.contentDir;
      game = "http://127.0.0.1:${toString srp.httpPort}";
      rcon = "127.0.0.1:${toString rconPort}";
      rconPasswordFile = config.sops.secrets."assetto-server/srp/admin-password".path;
      join = "assetto.${domain}:${toString srp.httpPort}";
      lanes = srp.trafficSpline;
    };

    homelab.assetto-server = {
      contentGroup = "assetto-garage";
      instances.srp = {
        picksFile = garage.picksFile;
        extraCfg = {
          RconPort = rconPort;
          EnableLegacyPluginInterface = true; # positions for the live map
        };
        serverCfg.SERVER = {
          UDP_PLUGIN_ADDRESS = "127.0.0.1:${toString garage.telemetryPort}";
          UDP_PLUGIN_LOCAL_PORT = garage.gameTelemetryPort;
        };
      };
    };

    homelab.exposedServices.assetto = {
      port = garage.port;
      exposed = true;
    };

    homelab.backup.services.assetto-garage.paths = ["/var/lib/assetto-garage"];
    persist.dirs = ["/var/lib/assetto-garage"];
  };
}
