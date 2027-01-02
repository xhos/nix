{
  config,
  lib,
  pkgs,
  inputs,
  ...
}: {
  options.homelab.monitoring.enable = lib.mkEnableOption "metrics, dashboards and alerts for every tailnet host";

  config = lib.mkIf config.homelab.monitoring.enable (let
    domain = config.homelab.config.domain;
    grafana = "grafana.${domain}";
    victoria = "http://127.0.0.1:8428";
    disks = ''fstype=~"ext4|btrfs|xfs|zfs|bcachefs|vfat"'';

    nodes = lib.filterAttrs (_: c: c.config.services.prometheus.exporters.node.enable or false) inputs.self.nixosConfigurations;

    dashboards = pkgs.linkFarm "grafana-dashboards" {
      "overview.json" = ./monitoring/overview.json;
      "minecraft.json" = ./monitoring/minecraft.json;
      "node.json" = pkgs.fetchurl {
        name = "node-exporter-full.json";
        url = "https://grafana.com/api/dashboards/1860/revisions/46/download";
        hash = "sha256-5Y3cXcU11MkB+U2pZIvD49Wue2946Y4YW86LKJlhzqM=";
      };
    };

    alert = name: wait: expr: summary: {
      alert = name;
      inherit expr;
      "for" = wait;
      annotations = {inherit summary;};
    };
  in {
    homelab.tg-notify.enable = true;

    homelab.exposedServices.grafana = {
      port = config.services.grafana.settings.server.http_port;
      dashboard.group = "home";
    };

    services.victoriametrics = {
      enable = true;
      listenAddress = "127.0.0.1:8428";
      retentionPeriod = "1y";
      extraOptions = ["-memory.allowedPercent=25"];
      prometheusConfig = {
        global.scrape_interval = "30s";
        scrape_configs = [
          {
            job_name = "node";
            static_configs =
              lib.mapAttrsToList (_: c: {
                targets = ["${c.config.networking.hostName}.ts.${domain}:9100"];
                labels = {
                  instance = c.config.networking.hostName;
                  role =
                    if c.config.profile == "desktop"
                    then "desktop"
                    else "server";
                };
              })
              nodes;
          }
          {
            job_name = "minecraft";
            static_configs =
              lib.mapAttrsToList (_: c: {
                targets = ["${c.config.networking.hostName}.ts.${domain}:9225"];
                labels.instance = c.config.networking.hostName;
              })
              (lib.filterAttrs (_: c: c.config.homelab.minecraft.enable or false) inputs.self.nixosConfigurations);
          }
        ];
      };
    };

    # minecraft metrics only, for the dashboard guests can open on enrai
    networking.firewall.interfaces.tailscale0.allowedTCPPorts = [8429];
    services.caddy.virtualHosts."http://:8429".extraConfig = ''
      @read path /api/v1/query /api/v1/query_range /api/v1/labels /api/v1/label/*/values /api/v1/series
      handle @read {
        uri query +extra_label job=minecraft
        reverse_proxy 127.0.0.1:8428
      }
      respond 403
    '';

    services.vmalert.instances.homelab = {
      enable = true;
      settings = {
        "httpListenAddr" = "127.0.0.1:8880";
        "datasource.url" = victoria;
        "remoteWrite.url" = victoria;
        "remoteRead.url" = victoria;
        "notifier.url" = ["http://127.0.0.1:9093"];
        "external.url" = "https://${grafana}";
      };
      rules.groups = [
        {
          name = "hosts";
          interval = "1m";
          rules = [
            (alert "HostDown" "5m" ''up{job="node",role="server"} == 0''
              "{{ $labels.instance }} is down")
            (alert "UnitFailed" "10m" ''node_systemd_unit_state{state="failed",role="server"} == 1''
              "{{ $labels.name }} failed on {{ $labels.instance }}")
            (alert "DiskFull" "15m" ''max by (instance, device) (100 * (1 - node_filesystem_avail_bytes{role="server",${disks}} / node_filesystem_size_bytes{role="server",${disks}})) > 90''
              "{{ $labels.device }} on {{ $labels.instance }} is {{ $value | printf \"%.0f\" }}% full")
            (alert "MemoryLow" "10m" ''100 * node_memory_MemAvailable_bytes{role="server"} / node_memory_MemTotal_bytes{role="server"} < 5''
              "{{ $labels.instance }} has {{ $value | printf \"%.0f\" }}% memory left")
            (alert "Hot" "10m" ''max by (instance) (node_hwmon_temp_celsius{role="server"}) > 90''
              "{{ $labels.instance }} is at {{ $value | printf \"%.0f\" }}°C")
          ];
        }
      ];
    };

    services.prometheus.alertmanager = {
      enable = true;
      listenAddress = "127.0.0.1";
      extraFlags = ["--cluster.listen-address="];
      environmentFile = config.sops.secrets."env/tg-notify".path;
      # chat_id has to be a number, which it only is after substitution
      checkConfig = false;
      configText = ''
        route:
          receiver: telegram
          group_by: [alertname, instance]
          repeat_interval: 12h
        receivers:
          - name: telegram
            telegram_configs:
              - bot_token: "''${TELEGRAM_BOT_TOKEN}"
                chat_id: ''${TELEGRAM_CHAT_ID}
                parse_mode: ""
                message: '{{ range .Alerts }}{{ if eq .Status "firing" }}{{ .Annotations.summary }}{{ else }}resolved: {{ .Annotations.summary }}{{ end }}{{ "\n" }}{{ end }}'
      '';
    };

    sops.secrets."monitoring/grafana-secret-key".owner = "grafana";

    systemd.services.grafana.environment.GOMEMLIMIT = "200MiB";

    services.grafana = {
      enable = true;
      # not built in since 13, and otherwise downloaded at startup
      declarativePlugins = [pkgs.grafanaPlugins.prometheus];
      settings = {
        server = {
          http_addr = "127.0.0.1";
          http_port = 3000;
          domain = grafana;
          root_url = "https://${grafana}";
        };
        security.secret_key = "$__file{${config.sops.secrets."monitoring/grafana-secret-key".path}}";
        # tailnet-gate only lets the owner and servers in, a second login adds nothing
        auth.disable_login_form = true;
        "auth.anonymous" = {
          enabled = true;
          org_role = "Admin";
        };
        analytics = {
          reporting_enabled = false;
          check_for_updates = false;
          check_for_plugin_updates = false;
        };
        unified_alerting.enabled = false;
        dashboards.default_home_dashboard_path = "${dashboards}/overview.json";
      };
      provision = {
        enable = true;
        datasources.settings.datasources = [
          {
            name = "VictoriaMetrics";
            uid = "victoria";
            type = "prometheus";
            url = victoria;
            isDefault = true;
          }
        ];
        dashboards.settings.providers = [
          {
            name = "nix";
            options.path = dashboards;
          }
        ];
      };
    };
  });
}
