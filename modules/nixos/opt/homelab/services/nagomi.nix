{
  config,
  lib,
  pkgs,
  inputs,
  ...
}: let
  cfg = config.services.nagomi;
  filesDir = "/var/backup/nagomi";
in {
  options.homelab.nagomi.enable = lib.mkEnableOption "nagomi finance tracker";

  imports = [inputs.nagomi.nixosModules.default];

  config = lib.mkIf config.homelab.nagomi.enable {
    services.nagomi = {
      enable = true;
      emailParser.enable = true;
      statements.enable = true;
      logLevel = "debug";
      secretsFile = config.sops.secrets."env/nagomi/shared".path;
      core.secretsFile = config.sops.secrets."env/nagomi/core".path;
      gateway.secretsFile = config.sops.secrets."env/nagomi/gateway".path;
      gateway.url = "https://api.nagomi.${config.homelab.config.domain}";
      gateway.trustedOrigins = ["https://nagomi.${config.homelab.config.domain}"];
      gateway.cookieDomain = ".nagomi.${config.homelab.config.domain}";
      emailParser.domain = "mail.nagomi.${config.homelab.config.domain}";
      # arashi DNATs :25 here over tailscale, so loopback is not enough
      emailParser.smtpAddress = "0.0.0.0";
      # TLS for SMTP — reuse the ACME wildcard cert
      # emailParser.tls.certFile = "/path/to/fullchain.pem";
      # emailParser.tls.keyFile = "/path/to/privkey.pem";
      receipts.baseUrl = "http://127.0.0.1:${toString config.homelab.cliproxyapi.port}/v1";
      receipts.model = "gemini-3-flash";
      receipts.secretsFile = config.sops.templates."nagomi-receipts.env".path;
      monitoring.enable = true;
      monitoring.url = "https://monitor.nagomi.${config.homelab.config.domain}";
      monitoring.secretsFile = config.sops.secrets."env/nagomi/monitoring".path;
    };

    sops.secrets."env/nagomi/shared" = {}; # API_KEY (loaded by core + email-parser)
    sops.secrets."env/nagomi/core" = {}; # CREDENTIALS_KEY
    sops.secrets."env/nagomi/gateway" = {}; # BETTER_AUTH_SECRET
    sops.templates."nagomi-receipts.env".content = ''
      OPENAI_API_KEY=${config.sops.placeholder."api/cliproxy/nagomi"}
    '';
    sops.secrets."env/nagomi/monitoring" = {}; # GF_SECURITY_ADMIN_PASSWORD, GF_SECURITY_SECRET_KEY

    # loki and grafana keep their stock nixos state dirs
    persist.dirs = ["/var/lib/nagomi" "/var/lib/loki" "/var/lib/grafana" filesDir];

    # parsed data is in the postgres dump; this holds receipt photos and statement pdfs, copied out
    # of garage as plain files since its live metadata db is not safe to back up
    homelab.backup.services.nagomi.paths = [filesDir];

    systemd.tmpfiles.rules = ["d ${filesDir} 0750 nagomi nagomi -"];

    systemd.services.nagomi-files-dump = {
      description = "Copy nagomi receipts and statements out of object storage";
      requires = ["nagomi-storage-setup.service"];
      after = ["nagomi-storage-setup.service"];
      environment = {
        RCLONE_CONFIG = "/dev/null";
        RCLONE_CONFIG_NAGOMI_TYPE = "s3";
        RCLONE_CONFIG_NAGOMI_PROVIDER = "Other";
        RCLONE_CONFIG_NAGOMI_ENDPOINT = "http://127.0.0.1:${toString cfg.storage.s3Port}";
        RCLONE_CONFIG_NAGOMI_REGION = cfg.storage.region;
      };
      serviceConfig = {
        Type = "oneshot";
        User = "nagomi";
        Group = "nagomi";
        UMask = "0027";
        EnvironmentFile = cfg.secretsFile; # S3_ACCESS_KEY, S3_SECRET_KEY
      };
      script = ''
        set -euo pipefail
        export RCLONE_CONFIG_NAGOMI_ACCESS_KEY_ID="$S3_ACCESS_KEY"
        export RCLONE_CONFIG_NAGOMI_SECRET_ACCESS_KEY="$S3_SECRET_KEY"
        ${lib.getExe pkgs.rclone} sync nagomi:${cfg.storage.bucket} ${filesDir}
      '';
    };

    systemd.services.restic-backups-nagomi = {
      requires = ["nagomi-files-dump.service"];
      after = ["nagomi-files-dump.service"];
    };

    # homelab wiring — web frontend public, gateway public (API), SMTP forwarded
    homelab.exposedServices.nagomi.port = config.services.nagomi.web.port;
    homelab.exposedServices."api.nagomi".port = config.services.nagomi.gateway.port;
    # for features/nagomi-mcp.nix
    homelab.exposedServices."core.nagomi".port = config.services.nagomi.core.port;
    homelab.exposedServices."monitor.nagomi".port = config.services.nagomi.monitoring.port;
    homelab.tcpForwards.smtp = {
      listen = 25;
      port = config.services.nagomi.emailParser.smtpPort;
    };
  };
}
