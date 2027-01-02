{inputs, ...}: {
  hosts.enrai = {
    features = with inputs.self.modules.nixos; [tailnet garage niks3 kodama assetto-garage];

    nixos = {
      inputs,
      lib,
      ...
    }: {
      imports = [
        inputs.disko.nixosModules.disko
        inputs.vpn-confinement.nixosModules.default
        ./hardware-configuration.nix
        ./disko.nix
        ./kodama.nix
      ];

      users.users.root.initialHashedPassword = "$y$j9T$iDTgP1si33HTwRpAPY2r1/$y1LJRFAgrqAgXhCH/Y/pvYu.X0snt306UZmoGksWhR4";
      networking.hostName = "enrai";
      networking.hostId = "8a1e0ee2";
      nixpkgs.hostPlatform = "x86_64-linux";

      impermanence.enable = true;
      profile = "full";

      # gateway node, routes s3 requests to the magi nodes that hold the data
      services.garage.settings.rpc_public_addr = "10.0.0.10:3901";

      # bbr copes with lossy/reordered remote links far better than cubic
      boot.kernelModules = ["tcp_bbr"];
      boot.kernel.sysctl."net.ipv4.tcp_congestion_control" = "bbr";

      # long builds (cef) only get cpu and disk the services leave idle
      nix.daemonCPUSchedPolicy = "idle";
      nix.daemonIOSchedClass = "idle";

      homelab = {
        enable = true;
        baremetal = {
          enable = true;
          gateway = "10.0.0.1";
        };

        docker.enable = true;
        tg-notify.enable = true;
        sops-sync.enable = true;
        postgres.enable = true;

        valheim = {
          enable = true;
          code = "01a17a01-5ffd-7866-8ba2-3d085bad96cc";
          hash = "sha256-T+ya763onyBjwquRs31WRxkwkfsjU3stSWSngs/0Gls=";
          requirePassword = false;
          allowedInterfaces = ["zt*" "lan0"];
          modifiers.resources = "more"; # 1.5x
          admins = [
            "76561198866784053"
            "76561198174117583"
            "76561198246931306"
          ];
        };

        minecraft = {
          enable = true;
          dataDir = "/storage/minecraft";
        };

        assetto-server.contentOwner = "xhos";
        assetto-server.instances.srp = {
          enable = true;
          public = true;
          # friends whose ISP won't do UDP to arashi join over zerotier instead
          allowedInterfaces = ["zt*"];
          contentDir = "/storage/assetto/content";
          track = "shutoko_revival_project_094_ptb1";
          trackLayout = "main_layout";
          pitBoxes = 170;
          trafficSpline = "/storage/assetto/splines/srp-094ptb1-plot3sale-v6.aip";
          maxPlayers = 8;
          downloadSpeedLimit = 0;

          # until the garage writes its picks
          playerCars.nohesi_porsche_gt3rs = 8;

          extraCfg.IgnoreConfigurationErrors.MissingCarChecksums = true;
          # not default_admins, those could also join in traffic cars
          extraCfg.UserGroups = {
            default_blacklist = "blacklist.txt";
            default_whitelist = "admins.txt";
            default_admins = "full_admins.txt";
          };
          extraCfg.UserGroupCommandPermissions = [
            {
              UserGroup = "default_whitelist";
              Commands = [
                "ballast"
                "ban"
                "cspweather"
                "distance"
                "forcelights"
                "kick"
                "next_session"
                "noclip"
                "pit"
                "restart_session"
                "restrict"
                "say"
                "set"
                "setcspweather"
                "setgrip"
                "setrain"
                "settime"
                "setweather"
                "whitelist"
                "whois"
              ];
            }
          ];
          extraCfg.AiParams = {
            MaxSpeedKph = 100;
            MaxSpeedVariationPercent = 0.3;
            MinAiSafetyDistanceMeters = 15;
            MaxAiSafetyDistanceMeters = 30;
            # Override the wider default spacing on one- and two-lane roads too.
            LaneCountSpecificOverrides = {
              "1" = {
                MinAiSafetyDistanceMeters = 20;
                MaxAiSafetyDistanceMeters = 35;
              };
              "2" = {
                MinAiSafetyDistanceMeters = 15;
                MaxAiSafetyDistanceMeters = 30;
              };
            };
          };
          extraCfg.EnablePlugins = ["FastTravelPlugin" "AtmospherePlugin"];
          serverCfg.WEATHER_0 = {
            GRAPHICS = "3_clear_type=15"; # clear: falling snow glows at night
            BASE_TEMPERATURE_AMBIENT = 0;
            BASE_TEMPERATURE_ROAD = 0;
            VARIATION_AMBIENT = 0;
            VARIATION_ROAD = 0;
          };
          cspExtraOptions.SCRIPT_1.SCRIPT = "'http://{ServerIP}:{ServerHTTPPort}/static/FastTravelPlugin/snow.lua'";
          cspExtraOptions.SCRIPT_2.SCRIPT = "'http://{ServerIP}:{ServerHTTPPort}/static/FastTravelPlugin/overtake.lua'";
          cspExtraOptions.EXTRA_TWEAKS.CUSTOM_MOTION = "1, RESET";
          cspExtraOptions.CUSTOM_PHYSICS = {
            REAL_MASS = 1;
            NEW_MOTION_PREDICTION = 1;
          };
          # Freeroam: suppress false wrong-way penalties and control lockouts.
          serverCfg.SERVER.PENALTIES = false;
          cspExtraOptions.EXTRA_RULES = {
            SLIPSTREAM_MULT = 1.5;
            ALLOW_WRONG_WAY = true;
            ENFORCE_BACK_TO_PITS_PENALTY = false;
            LIMIT_LOCK_CONTROLS_TIME = 0;
            LIMIT_LOCK_CONTROLS_TOTAL_TIME = 0;
          };

          trafficCars =
            lib.genAttrs [
              "traffic_aegis_toyota_prius"
              "traffic_aegis_toyota_markii_taxi"
              "traffic_aegis_suzuki_alto_works"
              "traffic_aegis_toyota_vellfire"
              "traffic_aegis_izuzu_npr_box"
              "traffic_aegis_ud_quon"
              "traffic_isuzu_tanker"
              "traffic_toyota_camry"
              "traffic_nissan_leaf"
              "traffic_volvo_v70jp"
            ] (_: 4)
            # 45 entries: one extra slot for the five most common models
            // lib.genAttrs [
              "traffic_aegis_toyota_prius"
              "traffic_aegis_toyota_markii_taxi"
              "traffic_aegis_suzuki_alto_works"
              "traffic_toyota_camry"
              "traffic_nissan_leaf"
            ] (_: 5);
        };

        atuin.enable = true;
        bentopdf.enable = true;
        cobalt.enable = true;
        cwa.enable = true;
        cliproxyapi = {
          enable = true;
          clients = ["kodama" "nagomi"];
        };
        dawarich.enable = true;
        forgejo = {
          enable = true;
          mirror.enable = true;
        };
        glance.enable = true;
        immich.enable = true;
        nagomi.enable = true;
        syncthing.enable = true;
        trek.enable = true;
        wakapi.enable = true;
        xray.enable = false;
        zipline.enable = true;
        home-assistant.enable = true;

        media = {
          servarr.enable = true;
          jellyfin.enable = true;
          prowlarr.enable = true;
          radarr.enable = true;
          sonarr.enable = true;
          seerr.enable = true;
          maintainerr.enable = true;
          qbittorrent = {
            enable = true;
            proton-vpn.enable = true;
          };
        };
      };

      services.gvfs.enable = true;
      services.udisks2.enable = true;

      users.users.xhos.openssh.authorizedKeys.keyFiles = [./enrai.pub];

      services.openssh.settings.AcceptEnv = lib.mkForce ["LANG" "LC_*"];

      boot.loader.systemd-boot.enable = true;
      boot.loader.efi.canTouchEfiVariables = true;

      # gaming lan with friends (assetto corsa server)
      services.zerotierone = {
        enable = true;
        joinNetworks = ["abfd31bd47fb27ef"];
      };
      persist.dirs = ["/var/lib/zerotier-one"];
      homelab.firewall.extraInputRules = ''
        udp dport 9993 accept
        iifname "lan0" ip saddr 10.0.0.15-10.0.0.17 tcp dport 3901 accept
      '';

      zramSwap = {
        enable = true;
        algorithm = "zstd";
        memoryPercent = 25;
      };

      # TODO: use disko nodev on next install
      fileSystems."/" = {
        device = "none";
        fsType = "tmpfs";
        options = [
          "defaults"
          "size=25%"
          "mode=755"
        ];
      };

      system.stateVersion = "25.05";
    };

    home = {pkgs, ...}: {
      impermanence.enable = true;
      headless = true;
      modules.secrets.enable = true;

      shell = "zsh";
      prompt = "starship";
      stylix.base16Scheme = "${pkgs.base16-schemes}/share/themes/tokyo-night-storm.yaml";
    };
  };
}
