{
  flake.modules.nixos.ledfx.networking.firewall.interfaces.tailscale0.allowedTCPPorts = [8888];

  flake.modules.homeManager.ledfx = {
    lib,
    pkgs,
    ...
  }: {
    home.packages = [pkgs.ledfx];

    systemd.user.services.ledfx = {
      Unit = {
        Description = "LedFx";
        After = ["pipewire.service" "pipewire-pulse.service" "wireplumber.service"];
        PartOf = ["graphical-session.target" "wireplumber.service"];
      };
      Service = {
        ExecStart = "${lib.getExe pkgs.ledfx} --host 0.0.0.0 --port 8888";
        Environment = [''"PIPEWIRE_PROPS={ stream.capture.sink=true }"''];
        Restart = "on-failure";
      };
      Install.WantedBy = ["graphical-session.target"];
    };

    xdg.desktopEntries.ledfx = {
      name = "LedFx";
      exec = "xdg-open http://127.0.0.1:8888";
      icon = "preferences-desktop-color";
      categories = ["AudioVideo" "Audio"];
    };

    persist.dirs = [".ledfx"];
  };
}
