{inputs, ...}: {
  hosts.vyverne = {
    features = with inputs.self.modules.nixos; [tailnet kodama desktop games assetto-corsa beammp clips kdeconnect obs sunshine sunbird ledfx reboot-averne reboot-windows];

    nixos = {
      inputs,
      config,
      pkgs,
      ...
    }: {
      imports = [
        ./hardware-configuration.nix
        ./disko.nix
        ./desk.nix
        inputs.disko.nixosModules.disko
        inputs.sops-nix.nixosModules.sops
      ];

      # ── identity ──────────────────────────────────────────────────────────
      profile = "desktop";
      networking.hostName = "vyverne";
      system.stateVersion = "25.05";

      # ── feature modules ───────────────────────────────────────────────────
      vm.enable = true;
      ai.enable = true;
      davinci.enable = true;
      syncthing.enable = true;

      # ── boot ──────────────────────────────────────────────────────────────
      bootloader.limine = {
        enable = true;
        dualboot = true;
        secureboot = true;
      };
      boot.binfmt.emulatedSystems = ["aarch64-linux"]; # to build the OCI arm image

      # ── filesystems ───────────────────────────────────────────────────────
      # TODO: use disko nodev on next install
      fileSystems."/" = {
        device = "none";
        fsType = "tmpfs";
        options = ["defaults" "size=25%" "mode=755"];
      };

      systemd.tmpfiles.rules = ["d /games 0755 xhos users - -"];

      services.udisks2.enable = true;

      # ── access ────────────────────────────────────────────────────────────
      users.users.xhos.openssh.authorizedKeys.keyFiles = [./vyverne.pub];

      # allow poweroff/reboot over ssh without sudo
      security.polkit.extraConfig = ''
        polkit.addRule(function(action, subject) {
          if ((action.id == "org.freedesktop.login1.power-off" ||
               action.id == "org.freedesktop.login1.reboot") &&
              subject.user == "xhos") {
            return polkit.Result.YES;
          }
        });
      '';

      # ── peripherals ───────────────────────────────────────────────────────
      # android phone as a webcam: scrcpy --video-source=camera --v4l2-sink=/dev/video0
      # (adb / scrcpy come from the shared pkgs modules, user is in adbusers)
      boot.kernelModules = ["v4l2loopback"];
      boot.extraModulePackages = with config.boot.kernelPackages; [v4l2loopback];
      boot.extraModprobeConfig = ''
        options v4l2loopback devices=1 video_nr=0 exclusive_caps=1 card_label="Phone Cam"
      '';
      environment.systemPackages = [pkgs.v4l-utils];

      nixpkgs.overlays = [
        (final: prev: {
          ctranslate2 = prev.ctranslate2.override {
            withCUDA = true;
            withCuDNN = true;
          };
        })
      ];

      networking.firewall.interfaces.tailscale0.allowedTCPPorts = [10300];

      # ── kodama agent ──────────────────────────────────────────────────────
      sops.secrets."api/kodama/token" = {};
      sops.templates."kodama-agent.env" = {
        owner = "xhos";
        mode = "0400";
        content = ''
          KODAMA_TOKEN=${config.sops.placeholder."api/kodama/token"}
        '';
      };
      services.kodama.agent = {
        enable = true;
        url = "ws://enrai.ts.xhos.dev:7777/ws";
        environmentFile = config.sops.templates."kodama-agent.env".path;
        user = "xhos";
      };
    };

    home = {pkgs, ...}: {
      imports = [./desk-home.nix];

      games.smokeapi = {
        appIds = [
          2161700 # Persona 3 Reload
          255710 # Cities: Skylines (native)
          949230 # Cities: Skylines II
        ];
        additionalLibraryPaths = ["/games/SteamLibrary"];
      };

      # modules.wallpaperEngine = {
      #   enable = true;
      #   wallpaper = 3004181306; # nier automata winter concert
      #   fps = 120;
      #   screens = ["Microstep MAG 274UPF E2 0x00000001" "Samsung Electric Company LS27AG30x H4PW500403"];
      #   crops."Samsung Electric Company LS27AG30x H4PW500403" = "1215:2160:0:0";
      # };

      home.packages = with pkgs; [
        teams-for-linux
        rustdesk-flutter
        whspr
      ];
    };
  };
}
