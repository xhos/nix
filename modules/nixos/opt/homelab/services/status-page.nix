{
  config,
  lib,
  inputs,
  ...
}: {
  options.homelab.status-page.enable = lib.mkEnableOption "public uptime page, served by this host directly so it outlives the edge";

  config = lib.mkIf config.homelab.status-page.enable (let
    domain = config.homelab.config.domain;
    port = 8090;

    publicServices = lib.concatMap (c:
      lib.mapAttrsToList (name: svc: {
        name =
          if svc.name != ""
          then svc.name
          else name;
        url = "https://${
          if svc.subdomain != ""
          then svc.subdomain
          else name
        }.${domain}";
      }) (lib.filterAttrs (_: s: s.exposed && s.dashboard.monitor) (c.config.homelab.exposedServices or {})))
    (lib.attrValues inputs.self.nixosConfigurations);

    endpoint = extra: svc: {
      inherit (svc) name url;
      interval = "1m";
      conditions = ["[STATUS] < 500"] ++ extra;
      alerts = [{type = "custom";}];
    };
  in {
    homelab.tg-notify.enable = true;
    homelab.firewall.extraInputRules = "tcp dport { 80, 443 } accept";

    services.caddy.virtualHosts."status.${domain}" = {
      useACMEHost = domain;
      extraConfig = ''
        root * ${./status-page}
        handle /css/custom.css {
          rewrite * /theme.css
          file_server
        }
        handle_path /theme/* {
          file_server
        }
        handle {
          reverse_proxy 127.0.0.1:${toString port}
        }
      '';
    };

    users.users.gatus = {
      isSystemUser = true;
      group = "gatus";
    };
    users.groups.gatus = {};
    systemd.services.gatus.serviceConfig.DynamicUser = lib.mkForce false;

    services.gatus = {
      enable = true;
      environmentFile = config.sops.secrets."env/tg-notify".path;
      settings = {
        web = {
          address = "127.0.0.1";
          inherit port;
        };
        storage = {
          type = "sqlite";
          path = "/var/lib/gatus/data.db";
        };
        ui = {
          title = "${domain} status";
          header = domain;
          link = "https://${domain}";
          logo = "/theme/logo.svg";
          favicon = lib.genAttrs ["default" "size16x16" "size32x32"] (_: "/theme/favicon.svg");
          dashboard-heading = "status";
          dashboard-subheading = "is it up?";
        };
        # the telegram provider has emojis baked into its messages
        alerting.custom = {
          url = "https://api.telegram.org/bot\${TELEGRAM_BOT_TOKEN}/sendMessage";
          method = "POST";
          headers.Content-Type = "application/json";
          body = builtins.toJSON {
            chat_id = "\${TELEGRAM_CHAT_ID}";
            text = "[ALERT_TRIGGERED_OR_RESOLVED]: [ENDPOINT_NAME] ([ENDPOINT_URL])";
            link_preview_options.is_disabled = true;
          };
          placeholders.ALERT_TRIGGERED_OR_RESOLVED = {
            TRIGGERED = "down";
            RESOLVED = "resolved";
          };
          default-alert = {
            failure-threshold = 3;
            success-threshold = 2;
            send-on-resolved = true;
          };
        };
        endpoints =
          [
            (endpoint ["[CERTIFICATE_EXPIRATION] > 168h"] {
              name = domain;
              url = "https://${domain}";
            })
          ]
          ++ map (endpoint []) publicServices;
      };
    };
  });
}
