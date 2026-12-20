{
  config,
  lib,
  pkgs,
  ...
}: {
  options.nvidia = {
    enable = lib.mkEnableOption "NVIDIA GPU support";
    cuda = lib.mkEnableOption "the CUDA toolkit" // {default = true;};
  };

  config = lib.mkIf config.nvidia.enable {
    hardware.nvidia = {
      modesetting.enable = true;
      open = false;
      package = config.boot.kernelPackages.nvidiaPackages.stable;
    };

    # stock btop is built without NVML support, so it shows no gpu box
    nixpkgs.overlays = [(final: prev: {btop = prev.btop.override {cudaSupport = true;};})];

    services.xserver.videoDrivers = ["nvidia"];
    # not in boot.initrd: the module + GSP firmware add ~180MB to every initrd and fill the ESP
    boot.kernelModules = ["nvidia" "nvidia_modeset" "nvidia_uvm" "nvidia_drm"];

    hardware.graphics = {
      enable = true;
      enable32Bit = true;
      extraPackages = with pkgs; [
        nvidia-vaapi-driver
        libva-vdpau-driver
        libvdpau-va-gl
      ];
    };

    environment.sessionVariables = {
      WLR_NO_HARDWARE_CURSORS = "1";
      __GLX_VENDOR_LIBRARY_NAME = "nvidia";
      LIBVA_DRIVER_NAME = "nvidia";
      NVD_BACKEND = "direct";
      SDL_RENDER_DRIVER = "opengl";
    };

    environment.systemPackages = lib.optionals config.nvidia.cuda (with pkgs; [
      cudatoolkit
      cudaPackages.cudnn
    ]);
  };
}
