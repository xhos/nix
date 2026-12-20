{inputs, ...}: {
  hosts.averne = {
    features = with inputs.self.modules.nixos; [tailnet desktop clips eac];

    nixos = {
      inputs,
      lib,
      ...
    }: {
      imports = [
        ./hardware-configuration.nix
        ./disko.nix
        ../vyverne/desk.nix
        inputs.disko.nixosModules.disko
        inputs.sops-nix.nixosModules.sops
      ];

      profile = "desktop";
      networking.hostName = "averne";
      system.stateVersion = "27.05";

      audio.enable = true;
      bluetooth.enable = true;
      impermanence.enable = true;

      nvidia.enable = true;
      nvidia.cuda = false;
      hardware.nvidia.open = lib.mkForce true;

      wm = "hyprland";
      greeter = "yawn";
      bootvine.enable = true;

      bootloader.systemd-boot.enable = true;
      boot.loader.systemd-boot.configurationLimit = 5;
      boot.loader.efi.canTouchEfiVariables = lib.mkForce false;

      zramSwap = {
        enable = true;
        algorithm = "zstd";
        memoryPercent = 50;
      };

      users.users.xhos.openssh.authorizedKeys.keyFiles = [../vyverne/vyverne.pub];
    };

    home = {pkgs, ...}: {
      stylix.image = pkgs.fetchurl {
        url = "http://pics.xhos.dev/u/qdoTSk.png";
        sha256 = "sha256-erGaHT7ElOBFn4uHAMoHEhujgP+B6UVnYO4jAgYxObc=";
      };
      stylix.base16Scheme = "${pkgs.base16-schemes}/share/themes/material-darker.yaml";

      modules = {
        rofi.enable = true;
        spicetify.enable = true;
        discord.enable = true;
        secrets.enable = true;
        telegram.enable = true;
        fonts.enable = true;
      };

      wm = "hyprland";
      bar = "aard";
      shell = "zsh";
      prompt = "starship";
      browser = "zen";

      mainMonitor = "Microstep MAG 274UPF E2 0x00000001";
    };
  };
}
