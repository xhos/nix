# shared config for the magi cluster: three dell optiplex 5040s (melchior, balthasar, casper)
{
  inputs,
  lib,
  ...
}: {
  hosts = lib.genAttrs ["melchior" "balthasar" "casper"] (_: {
    homeUser = null;
    features = with inputs.self.modules.nixos; [tailnet garage];

    nixos = {
      config,
      inputs,
      ...
    }: let
      ips = {
        melchior = "10.0.0.15";
        balthasar = "10.0.0.16";
        casper = "10.0.0.17";
      };
      ip = ips.${config.networking.hostName};
    in {
      imports = [
        inputs.disko.nixosModules.disko
        (import ./disko.nix {})
      ];

      nixpkgs.hostPlatform = "x86_64-linux";
      profile = "minimal";
      homelab.forgejo-runner.enable = true;
      services.garage.settings.rpc_public_addr = "${ip}:3901";

      # stable nic name
      systemd.network.links."10-lan0" = {
        matchConfig = {
          Type = "ether";
          Path = "pci-*";
        };
        linkConfig.Name = "lan0";
      };

      networking = {
        defaultGateway = "10.0.0.1";
        interfaces.lan0.ipv4.addresses = [
          {
            address = ip;
            prefixLength = 24;
          }
        ];

        firewall = {
          trustedInterfaces = ["cni0" "flannel.1"];
          interfaces.tailscale0.allowedTCPPorts = [80 6443]; # proxy-1 -> traefik, kubectl from tailnet
          extraCommands = "iptables -A nixos-fw -i lan0 -m iprange --src-range 10.0.0.15-10.0.0.17 -j nixos-fw-accept"; # magi nodes trust each other fully
        };
      };

      security.sudo.wheelNeedsPassword = false; # for deploy-rs to work nicely
      services.fail2ban.ignoreIP = ["10.0.0.0/24" "100.64.0.0/10"];

      boot.loader.systemd-boot.enable = true;
      boot.loader.efi.canTouchEfiVariables = true;

      zramSwap = {
        enable = true;
        algorithm = "zstd";
        memoryPercent = 25;
      };

      # /nix is 100G and ci builds every host here. min-free must exceed the largest
      # single path (resolve src is ~11G) since auto-gc can't keep up with a fast download
      # build scratch lives on /persist (~155G) so it doesn't compete with the store
      nix.settings = {
        min-free = 25 * 1024 * 1024 * 1024;
        max-free = 50 * 1024 * 1024 * 1024;
        build-dir = "/persist/nix-build";
      };
      systemd.tmpfiles.rules = ["D /persist/nix-build 0700 root root -"];

      system.stateVersion = "26.11";

      sops.secrets."k3s/token" = {};
      persist.dirs = ["/var/lib/rancher/k3s"];

      services.k3s = {
        enable = true;
        role = "server";
        tokenFile = config.sops.secrets."k3s/token".path;
        extraFlags = [
          "--node-ip=${ip}"
          "--flannel-iface=lan0"
          "--tls-san=${config.networking.hostName}.ts.xhos.dev"
        ];
      };
    };
  });
}
