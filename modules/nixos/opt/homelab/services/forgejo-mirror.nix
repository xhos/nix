{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.homelab.forgejo.mirror;
  forgejo = config.services.forgejo.settings.server;

  script = pkgs.writeShellApplication {
    name = "forgejo-mirror";
    runtimeInputs = with pkgs; [git age curl jq coreutils gawk gnugrep gnused findutils];
    text = builtins.readFile ./forgejo-mirror.sh;
  };
in {
  # tag a repo `mirror` or `mirror-encrypted` in forgejo, the rest happens here
  options.homelab.forgejo.mirror = {
    enable = lib.mkEnableOption "mirror topic-tagged forgejo repos to github";
    owner = lib.mkOption {
      type = lib.types.str;
      default = "xhos";
      description = "forgejo and github user; repo names match on both";
    };
    authorEmail = lib.mkOption {
      type = lib.types.str;
      default = "60789741+xhos@users.noreply.github.com";
      description = "author of encrypted mirror commits, must belong to the github account for them to count";
    };
  };

  config = lib.mkIf (config.homelab.forgejo.enable && cfg.enable) {
    sops.secrets = {
      # fine-grained, all repositories: administration + contents read/write
      "forgejo-mirror/github-token" = {};
      # forgejo scopes: repository read, user read
      "forgejo-mirror/forgejo-token" = {};
      # only the public half is needed here; the installer restores with it
      "forgejo-mirror/age-key" = {};
    };

    # static user keeps the state out of /var/lib/private, see features/binary-cache.nix
    users.users.forgejo-mirror = {
      isSystemUser = true;
      group = "forgejo-mirror";
    };
    users.groups.forgejo-mirror = {};

    persist.dirs = [
      {
        directory = "/var/lib/forgejo-mirror";
        user = "forgejo-mirror";
        group = "forgejo-mirror";
        mode = "0700";
      }
    ];

    systemd.services.forgejo-mirror = {
      description = "mirror forgejo repos to github";
      after = ["forgejo.service" "network-online.target"];
      wants = ["network-online.target"];
      environment = {
        FORGEJO_URL = "http://${forgejo.HTTP_ADDR}:${toString forgejo.HTTP_PORT}";
        OWNER = cfg.owner;
        AUTHOR_NAME = cfg.owner;
        AUTHOR_EMAIL = cfg.authorEmail;
      };
      serviceConfig = {
        Type = "oneshot";
        User = "forgejo-mirror";
        Group = "forgejo-mirror";
        StateDirectory = "forgejo-mirror";
        RuntimeDirectory = "forgejo-mirror";
        LoadCredential = [
          "github-token:${config.sops.secrets."forgejo-mirror/github-token".path}"
          "forgejo-token:${config.sops.secrets."forgejo-mirror/forgejo-token".path}"
          "age-key:${config.sops.secrets."forgejo-mirror/age-key".path}"
        ];
        ExecStart = lib.getExe script;
      };
    };

    systemd.timers.forgejo-mirror = {
      wantedBy = ["timers.target"];
      timerConfig = {
        OnCalendar = "*:0/10";
        Persistent = true;
      };
    };
  };
}
