{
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
          {"device.name" = "alsa_card.pci-0000_02_00.1";} # HDA NVidia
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
