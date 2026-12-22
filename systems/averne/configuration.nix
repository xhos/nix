{inputs, ...}: {
  hosts.averne = {
    features = with inputs.self.modules.nixos; [tailnet desktop clips eac kdeconnect sunbird ledfx];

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

      nvidia.cuda = false;
      hardware.nvidia.open = lib.mkForce true;

      bootloader.systemd-boot.enable = true;
      boot.loader.systemd-boot.configurationLimit = 5;
      boot.loader.efi.canTouchEfiVariables = lib.mkForce false;

      impermanence.userPath = "/vyverne";
      fileSystems."/vyverne" = {
        device = "rpool/safe/state";
        fsType = "zfs";
        options = ["zfsutil"];
        neededForBoot = true;
      };
      fileSystems."/home".neededForBoot = true;

      # would mount vyverne's /nix and /persist over averne's own
      systemd.services.zfs-mount.enable = false;

      users.users.xhos.openssh.authorizedKeys.keyFiles = [../vyverne/vyverne.pub];
    };

    home = ../vyverne/desk-home.nix;
  };
}
