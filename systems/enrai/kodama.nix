{config, ...}: {
  sops.secrets = {
    "api/kodama/token" = {};
    "api/kodama/ha" = {};
    "api/kodama/telegram" = {};
    "api/kodama/telegram-user-id" = {};
    "api/kodama/anthropic" = {};
  };
  sops.templates = {
    "kodama.env".content = ''
      KODAMA_TOKEN=${config.sops.placeholder."api/kodama/token"}
      ANTHROPIC_API_KEY=${config.sops.placeholder."api/kodama/anthropic"}
      HA_TOKEN=${config.sops.placeholder."api/kodama/ha"}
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

  # kodama connects to HA's mcp once at startup and never retries, so wait for HA to listen
  systemd.services.kodama = {
    after = ["home-assistant.service"];
    wants = ["home-assistant.service"];
    preStart = "for i in $(seq 120); do (exec 3<>/dev/tcp/127.0.0.1/8123) 2>/dev/null && exit 0; sleep 1; done";
  };

  persist.dirs = ["/var/lib/kodama"];
}
