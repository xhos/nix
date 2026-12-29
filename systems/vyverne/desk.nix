{config, ...}: {
  audio.enable = true;
  bluetooth.enable = true;
  amd.enable = true;
  impermanence.enable = true;
  bootvine.enable = true;

  wm = "hyprland";
  greeter = "yawn";

  # must be the same on both, or zfs refuses the pool the other one used last
  networking.hostId = "9a7bef04";
  boot.supportedFilesystems = ["zfs"];
  boot.zfs.forceImportRoot = false;

  boot.kernelParams = [
    "hid_apple.fnmode=2" # fix fn keys on infi75
    "acpi_enforce_resources=lax" # MSI reserves the SuperIO range in ACPI, nct6775 won't bind without this
    "zfs.zfs_arc_max=8589934592" # 8 GB; uncapped the ARC took 13+ GB and pushed the desktop and local LLMs into swap
  ];
  boot.kernelModules = ["nct6775"]; # motherboard fan headers
  boot.extraModprobeConfig = "options btusb enable_autosuspend=0";

  # downloading ram
  zramSwap = {
    enable = true;
    algorithm = "zstd";
    memoryPercent = 50; # up to 50% of RAM as compressed swap
  };

  services.hardware.openrgb.enable = true;

  # monitor brightness over DDC/CI (ddcutil, driven by brightness-script)
  hardware.i2c.enable = true;
  users.users.xhos.extraGroups = ["i2c"];

  # case/cpu fan control via the board's NCT6797D (MSI Z390), curves set in the coolercontrol gui
  programs.coolercontrol.enable = true;
  # the plugins symlink nixos puts in /etc/coolercontrol has to exist in the persisted copy too, the bind mount hides the real one
  environment.persistence.${config.impermanence.userPath}.directories = ["/etc/coolercontrol" "/var/lib/coolercontrol"];

  time.hardwareClockInLocalTime = true;

  systemd.network.links."10-lan0" = {
    matchConfig.PermanentMACAddress = "3c:8c:f8:61:df:78";
    linkConfig = {
      Name = "lan0";
      WakeOnLan = "magic";
      RxBufferSize = 8184;
      AutoNegotiation = false;
      BitsPerSecond = "5G";
      Duplex = "full";
    };
  };

  boot.kernel.sysctl = {
    "net.core.default_qdisc" = "fq";
    "net.ipv4.tcp_congestion_control" = "bbr";
    "net.core.rmem_max" = 33554432;
    "net.core.wmem_max" = 33554432;
    "net.ipv4.tcp_rmem" = "4096 131072 33554432";
    "net.ipv4.tcp_wmem" = "4096 16384 33554432";
  };

  systemd.network.networks."05-lan0" = {
    matchConfig.MACAddress = "3c:8c:f8:61:df:78";
    address = ["10.0.0.11/24"];
    gateway = ["10.0.0.1"];
    networkConfig = {
      DHCP = "no";
      IPv6AcceptRA = true;
    };
    linkConfig.RequiredForOnline = "no";
  };

  services.pipewire.wireplumber.extraConfig."51-disable-unused" = {
    "monitor.alsa.rules" = [
      {
        matches = [
          {
            "device.name" = "~alsa_card.pci-.*";
            "device.vendor.id" = "0x1002"; # HDMI audio on the GPU
          }
          {"device.name" = "alsa_card.pci-0000_00_1f.3";} # HDA Intel PCH
          {"device.name" = "~alsa_card.usb-Sony_Interactive_Entertainment_DualSense.*";}
        ];
        actions.update-props."device.disabled" = true;
      }
      {
        matches = [
          {"node.name" = "~alsa_output.usb-0c76_USB_PnP_Audio_Device-00.*";}
          {"node.name" = "~alsa_input.usb-SteelSeries_SteelSeries_Arctis_7-00.*";}
        ];
        actions.update-props."node.disabled" = true;
      }
    ];
    "monitor.bluez.properties"."bluez5.roles" = ["a2dp_source"];
  };
}
