{
  config,
  lib,
  ...
}: {
  options.amd.enable = lib.mkEnableOption "AMD GPU support";

  config = lib.mkIf config.amd.enable {
    nixpkgs.overlays = [(final: prev: {btop = prev.btop.override {rocmSupport = true;};})];

    services.xserver.videoDrivers = ["amdgpu"];
    boot.kernelModules = ["amdgpu"];

    hardware.amdgpu.opencl.enable = true;
    hardware.graphics = {
      enable = true;
      enable32Bit = true;
    };
  };
}
