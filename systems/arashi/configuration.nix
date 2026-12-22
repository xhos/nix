{inputs, ...}: {
  hosts.arashi = {
    homeUser = null;
    features = with inputs.self.modules.nixos; [tailnet];

    nixos = {inputs, ...}: {
      imports = [
        "${inputs.nixpkgs}/nixos/modules/virtualisation/oci-image.nix"
      ];

      profile = "minimal";
      homelab.edge.enable = true;
      homelab.headscale.enable = true;
      homelab.reality-vpn.enable = true;
      homelab.web-proxy.enable = true;

      networking.hostName = "arashi";
      networking.hostId = "3891dea5";
      nixpkgs.hostPlatform = "aarch64-linux";

      users.users.xhos.openssh.authorizedKeys.keyFiles = [./arashi.pub];

      zramSwap = {
        enable = true;
        algorithm = "zstd";
        memoryPercent = 25;
      };

      system.stateVersion = "25.11";
    };
  };
}
