{
  flake.modules.homeManager.sunbird = {
    config,
    lib,
    pkgs,
    ...
  }: let
    site = "https://assets.sunbird.tools";

    soundshare = pkgs.runCommandCC "sunbird-soundshare.so" {buildInputs = [pkgs.libpulseaudio];} ''
      $CC -Wall -O2 -shared -fPIC ${./sunbird-soundshare.c} -o $out -lpulse
    '';

    # sunbird's launcher self-updates and moves discord between builds on its own, so nix only
    # bootstraps it into ~ and supplies the libraries it expects from a regular distro
    start = pkgs.writeShellScript "sunbird-start" ''
      set -eu
      data=''${XDG_DATA_HOME:-$HOME/.local/share}
      launcher=$data/sunbird/sunbird
      opt=$HOME/.local/opt
      discord=$opt/discord-phoenix/bin/discord-phoenix

      fail() {
        notify-send -a Sunbird Sunbird "$1" || true
        echo "$1" >&2
        exit 1
      }

      # not install-discord.sh: its sed reads the pin's nested "previous" build and installs an expiring one
      install_discord() {
        case $(uname -m) in aarch64) platform=linux-aarch64 ;; *) platform=linux-x86_64 ;; esac
        read -r version url sha < <(curl -fsSL ${site}/discord.json |
          jq -er --arg p "$platform" '.distros[$p] | "\(.version) \(.url) \(.sha256)"')
        case $url in https://*.dl2.discordapp.net/distro/phoenix/*) ;; *) return 1 ;; esac
        [ -n "$sha" ] || return 1
        mkdir -p "$opt"
        tmp=$(mktemp -d "$opt/.discord-phoenix.XXXXXX") || return 1
        trap 'rm -rf "$tmp"' EXIT
        curl -fsSL -o "$tmp/full.distro" "$url" || return 1
        echo "$sha  $tmp/full.distro" | sha256sum -c --quiet || return 1
        mkdir "$tmp/files"
        brotli -dc <"$tmp/full.distro" | tar -x -C "$tmp/files" --strip-components=1 files || return 1
        # sunbird's updater only stages builds into a folder carrying this stamp
        echo "$version" >"$tmp/files/.install-discord"
        rm -rf "$opt/discord-phoenix"
        mv "$tmp/files" "$opt/discord-phoenix"
      }

      if [ ! -x "$discord" ]; then
        notify-send -a Sunbird Sunbird "Downloading Discord Phoenix, this takes a minute" || true
        install_discord || fail "Couldn't install Discord Phoenix"
      fi
      if [ ! -x "$launcher" ]; then
        curl -fsSL ${site}/plugins/sunbird-linux.sh | sh -s -- "$discord" || fail "Couldn't install Sunbird"
      fi

      # the launcher (re)writes entries and an autostart file that run it outside this env, where it can't start
      rm -f "$data"/applications/{sunbird,sunbird-gate-only,com.discord.libdiscord}.desktop \
        "''${XDG_CONFIG_HOME:-$HOME/.config}/autostart/sunbird.desktop"
      [ "$(readlink "$HOME/.local/bin/sunbird" 2>/dev/null)" != "$launcher" ] || rm -f "$HOME/.local/bin/sunbird"
      conf=''${LIBDISCORD_DATA_DIR:-$data/discord-phoenix}/sunbird/launcher.conf
      [ ! -f "$conf" ] || sed -i 's/^auto_start=true$/auto_start=false/' "$conf"

      export LD_PRELOAD=${soundshare}
      # its vulkan av1 encoder emits broken frames on radv, this leaves vaapi
      export RADV_DEBUG=novideo
      exec "$launcher" "$@"
    '';

    sunbird = pkgs.buildFHSEnv {
      name = "sunbird";
      runScript = start;

      targetPkgs = ps:
        with ps; [
          # launcher script
          curl
          jq
          gzip
          gnutar
          brotli
          procps
          util-linux
          libnotify
          libsecret

          # discord-phoenix
          stdenv.cc.cc.lib
          alsa-lib
          libpulseaudio
          pipewire
          libxkbcommon
          wayland
          libglvnd
          vulkan-loader
          libva
          libdrm
          libgbm
          fontconfig
          freetype
          dbus
          systemd
          gst_all_1.gstreamer
          gst_all_1.gst-plugins-base
          gst_all_1.gst-plugins-bad

          # embedded cef (webviews)
          nss
          nspr
          at-spi2-core
          cups
          expat
          glib
          pango
          cairo
          libx11
          libxcb
          libxcomposite
          libxdamage
          libxext
          libxfixes
          libxrandr
          libxi
          libxcursor
          libxrender
          libxtst
          libxscrnsaver

          # tray icon helper
          gtk3
          libayatana-appindicator
          (python3.withPackages (p: [p.pygobject3]))
        ];

      profile = ''
        export GI_TYPELIB_PATH=/usr/lib/girepository-1.0
      '';
    };
  in {
    home.packages = [sunbird];

    hyprland.execOnce = ["sunbird"];

    xdg.desktopEntries =
      {
        discord = {
          name = "Discord";
          genericName = "Internet Messenger";
          comment = "Discord Phoenix with Sunbird plugins";
          exec = "${sunbird}/bin/sunbird %U";
          icon = "${./sunbird.svg}";
          categories = ["Network" "InstantMessaging" "Chat"];
          mimeType = ["x-scheme-handler/discord"];
          settings = {
            Keywords = "discord;sunbird;phoenix;chat;";
            StartupWMClass = "com.discord.libdiscord";
          };
          actions.gate = {
            name = "Without plugins (access gate only)";
            exec = "${sunbird}/bin/sunbird --no-runtime %U";
          };
        };
      }
      # same id as vesktop's own entry, which shadows it: without discord in its keywords or mime
      # types, vesktop only comes up when searched by name
      // lib.optionalAttrs (config.modules.discord.enable or false) {
        vesktop = {
          name = "Vesktop";
          genericName = "Internet Messenger";
          comment = "Vencord desktop client";
          exec = "vesktop %U";
          icon = "vesktop";
          categories = ["Network" "InstantMessaging" "Chat"];
          settings = {
            Keywords = "vesktop;vencord;";
            StartupWMClass = "Vesktop";
          };
        };
      };

    xdg.mimeApps.defaultApplications."x-scheme-handler/discord" = "discord.desktop";

    xdg.configFile."wireplumber/wireplumber.conf.d/50-discord-mic-volume.conf".text = builtins.toJSON {
      "access.rules" = [
        {
          matches = [{"application.process.binary" = "discord-phoenix";}];
          actions.update-props.default_permissions = "rx";
        }
      ];
    };

    persist.dirs = [
      ".local/opt" # whole parent: sunbird's updater swaps discord-phoenix with sibling .update/.old dirs
      ".local/share/sunbird"
      ".local/share/discord-phoenix"
      ".local/state/discord-phoenix"
      ".cache/discord-phoenix"
    ];
  };
}
