{
  flake.modules.homeManager.unity = {pkgs, ...}: {
    home.packages = [
      (pkgs.symlinkJoin {
        name = "unityhub";
        paths = [(pkgs.unityhub.override {extraLibs = p: [p.ncurses];})];
        nativeBuildInputs = [pkgs.makeWrapper];
        # ldconfig skips the libtinfo symlink the shader compiler needs
        postBuild = "wrapProgram $out/bin/unityhub --prefix LD_LIBRARY_PATH : /usr/lib";
      })
    ];

    home.sessionPath = ["$HOME/.local/bin"];
    home.sessionVariables.UNITY_NO_CRASH_REPORT = "1";

    persist.dirs = [
      ".config/unityhub"
      ".local/bin"
      ".local/share/unity3d"
      ".local/share/UnityAuthBroker"
      "Unity"
    ];
  };

  flake.modules.nixos.unity = {pkgs, ...}: {
    programs.nix-ld.libraries = with pkgs; [
      alsa-lib
      atk
      cairo
      dbus
      fontconfig
      gdk-pixbuf
      glib
      gtk3
      harfbuzz
      icu
      libGL
      libpulseaudio
      libx11
      libxcursor
      libxext
      libxi
      libxrandr
      ncurses
      ocl-icd
      pango
      vulkan-loader
    ];
  };
}
