{
  config,
  inputs,
  pkgs,
  ...
}: {
  sops.secrets = {
    "api/kodama/token" = {};
    "api/kodama/ha" = {};
    "api/kodama/telegram" = {};
    "api/kodama/telegram-user-id" = {};
    "api/kodama/claude" = {}; # claude setup-token, good for a year
  };
  sops.templates = {
    "kodama.env".restartUnits = ["kodama.service"];
    "kodama-telegram.env".restartUnits = ["kodama-telegram.service"];
    "kodama-ha.env".restartUnits = ["kodama-ha.service"];
    "kodama.env".content = ''
      KODAMA_TOKEN=${config.sops.placeholder."api/kodama/token"}
      CLAUDE_CODE_OAUTH_TOKEN=${config.sops.placeholder."api/kodama/claude"}
      HA_TOKEN=${config.sops.placeholder."api/kodama/ha"}
      SONARR_API_KEY=${config.sops.placeholder."media/api/sonarr"}
      RADARR_API_KEY=${config.sops.placeholder."media/api/radarr"}
      PROWLARR_API_KEY=${config.sops.placeholder."media/api/prowlarr"}
      JELLYFIN_API_KEY=${config.sops.placeholder."media/api/jellyfin"}
    '';
    "kodama-telegram.env".content = ''
      KODAMA_TOKEN=${config.sops.placeholder."api/kodama/token"}
      TELEGRAM_TOKEN=${config.sops.placeholder."api/kodama/telegram"}
      TELEGRAM_USER_ID=${config.sops.placeholder."api/kodama/telegram-user-id"}
    '';
    "kodama-ha.env".content = ''
      KODAMA_TOKEN=${config.sops.placeholder."api/kodama/token"}
      HA_URL=http://127.0.0.1:8123
      HA_TOKEN=${config.sops.placeholder."api/kodama/ha"}
    '';
    "kodama-agent.env" = {
      owner = "xhos";
      mode = "0400";
      content = ''
        KODAMA_TOKEN=${config.sops.placeholder."api/kodama/token"}
      '';
    };
  };

  services.kodama.agent = {
    enable = true;
    url = "ws://127.0.0.1:7777/ws";
    environmentFile = config.sops.templates."kodama-agent.env".path;
    user = "xhos";
  };

  services.kodama = {
    enable = true;
    environmentFile = config.sops.templates."kodama.env".path;
    telegram = {
      enable = true;
      environmentFile = config.sops.templates."kodama-telegram.env".path;
    };
    ha = {
      enable = true;
      listen = "127.0.0.1:11435"; # HA is on this box
      environmentFile = config.sops.templates."kodama-ha.env".path;
    };
  };

  systemd.services.kodama = {
    path = [inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.claude-code];
    after = ["home-assistant.service"];
    wants = ["home-assistant.service"];
    preStart = "for i in $(seq 120); do (exec 3<>/dev/tcp/127.0.0.1/8123) 2>/dev/null && exit 0; sleep 1; done";
  };

  persist.dirs = ["/var/lib/kodama"];
}
