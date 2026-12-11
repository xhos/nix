{
  pkgs,
  lib,
  config,
  ...
}: {
  options.homelab.docker.enable = lib.mkEnableOption "container runtime with podman";

  config = lib.mkIf config.homelab.docker.enable {
    # podman works much better with custom netoworking and impermanence and nixos in general

    virtualisation = {
      containers = {
        enable = true;
        containersConf.settings.engine.compose_warning_logs = false;
      };

      podman = {
        enable = true;
        dockerCompat = true;
        dockerSocket.enable = true;
        defaultNetwork.settings.dns_enabled = true;
      };
    };

    environment.systemPackages = with pkgs; [
      fuse-overlayfs # rootless overlay driver
      slirp4netns # rootless networking
      fuse
    ];

    virtualisation.oci-containers.backend = "podman";

    # outbound access for containers on the default bridge
    homelab.firewall.extraForwardRules = ''
      iifname "podman0" accept
      oifname "podman0" accept
    '';

    homelab.firewall.extraPostroutingRules = ''
      ip saddr 10.88.0.0/16 masquerade
    '';

    # keep containers running after logout
    users.users.xhos.linger = true;
  };
}
