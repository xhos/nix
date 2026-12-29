{
  config,
  lib,
  ...
}: {
  options.amd.enable = lib.mkEnableOption "AMD GPU support";

  config = lib.mkIf config.amd.enable {
    # btop needs rocm-smi for its gpu box
    nixpkgs.overlays = [(final: prev: {btop = prev.btop.override {rocmSupport = true;};})];

    services.xserver.videoDrivers = ["amdgpu"];
    # not in boot.initrd: the firmware would fill the ESP
    boot.kernelModules = ["amdgpu"];

    hardware.amdgpu.opencl.enable = true; # needed for Resolve
    hardware.graphics = {
      enable = true;
      enable32Bit = true;
    };
  };
}
