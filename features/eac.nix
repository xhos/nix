# easy anti-cheat v2 only trusts kernels and bootloaders signed by a distro it knows,
# so the whole host boots cachyos's signed ones. needs their CA in the secure boot db
{inputs, ...}: {
  flake.modules.nixos.eac = {
    lib,
    pkgs,
    ...
  }: let
    binary = "/usr/local/bin/easyanticheat_eos";
    libraries = [pkgs.systemd pkgs.stdenv.cc.cc.lib];
  in {
    imports = [inputs.nix-cachyos-kernel.nixosModules.cachyos-eac];

    nixpkgs.overlays = [inputs.nix-cachyos-kernel.overlays.pinned];

    cachyos-eac.enable = true;
    boot.initrd.allowMissingModules = true; # cachyos builds some of the default ones in

    environment.systemPackages = [pkgs.epic-games-launcher];

    # the launcher installs the service binary itself through pkexec and keeps it updated.
    # the units it writes next to it are lost on reboot, the ones below replace them
    security.polkit.enablePkexecWrapper = true;
    programs.nix-ld.libraries = libraries;
    persist.dirs = ["/usr/local/bin" "/var/lib/easyanticheat_eos"];
    systemd.tmpfiles.rules = ["d /usr/lib/systemd/system/sockets.target.d 0755 root root -"];

    # units from chaotic-nyx's cachyos-eac module
    systemd.sockets.easyanticheat_eos = {
      wantedBy = ["sockets.target"];
      socketConfig.ListenSequentialPacket = "@easyanticheat_eos";
    };

    systemd.services.easyanticheat_eos = {
      requires = ["easyanticheat_eos.socket"];
      startLimitIntervalSec = 10;
      startLimitBurst = 20;
      unitConfig.ConditionPathExists = binary;
      environment = {
        EAC_MODE_SERVICE = "1";
        NIX_LD = pkgs.stdenv.cc.bintools.dynamicLinker;
        NIX_LD_LIBRARY_PATH = lib.makeLibraryPath libraries;
      };
      serviceConfig = {
        ExecStart = binary;
        Type = "notify";
        NonBlocking = true;
        TimeoutStartSec = 10;
      };
    };
  };
}
