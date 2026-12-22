{
  lib,
  config,
  ...
}: let
  persistIf = condition: persistConfig: lib.mkIf condition persistConfig;

  systemState = lib.mkMerge [
    {
      hideMounts = true;
      directories =
        [
          "/var/lib/nixos"
          "/var/lib/systemd/"
          "/var/lib/upower"
          "/var/lib/fprint"
          "/var/lib/fail2ban/"
          "/var/log"
        ]
        ++ config.persist.dirs;
      files = config.persist.files;
    }

    (persistIf config.vm.enable {
      directories = [
        "/var/lib/libvirt"
        "/var/lib/docker"
      ];
    })

    (persistIf config.ai.enable {
      directories = [
        "/var/lib/private/ollama"
      ];
    })

    (persistIf (config.greeter == "regreet") {
      directories = [
        "/var/lib/regreet"
      ];
    })

    (persistIf config.headless {
      directories = [
        "/var/lib/wireguard" # wg proxy private key
        "/var/lib/docker"
        "/var/lib/acme"
        "/var/lib/caddy"
        "/var/lib/AdGuardHome"
        "/var/lib/dnsmasq"
        "/var/lib/glance"
        "/var/lib/qBittorrent"
        "/var/lib/hass"
        "/var/lib/wakapi"
      ];
      # TODO: why here
      users.xhos.directories = [".local/share/syncthing"];
    })
  ];
in {
  options.impermanence.enable = lib.mkEnableOption "wipe root filesystem on reboot, persist selected directories";

  options.impermanence.userPath = lib.mkOption {
    type = lib.types.str;
    default = "/persist";
    description = "where home directories, paired devices and the machine-id persist";
  };

  options.persist = {
    dirs = lib.mkOption {
      type = lib.types.listOf (lib.types.either lib.types.str lib.types.attrs);
      default = [];
      description = "dirs to persist";
    };

    files = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
      description = "files to persist";
    };
  };

  config = lib.mkIf config.impermanence.enable {
    fileSystems."/nix".neededForBoot = true;
    fileSystems."/persist".neededForBoot = true;

    programs.fuse.userAllowOther = true;

    # read the host key straight from /persist instead of persisting /etc/ssh:
    # bind-mounting the whole dir hides the sshd_config nixos writes there at boot,
    # so a fresh install comes up with no sshd. sops reads this same path
    services.openssh.hostKeys = [
      {
        path = "/persist/etc/ssh/ssh_host_ed25519_key";
        type = "ed25519";
      }
    ];

    environment.persistence = lib.mkMerge [
      {
        ${config.impermanence.userPath} = {
          hideMounts = true;
          directories = lib.optional config.bluetooth.enable "/var/lib/bluetooth";
          files = ["/etc/machine-id"];
        };
      }
      {"/persist" = systemState;}
    ];
  };
}
