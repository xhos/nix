{
  flake.modules.homeManager.desktop = {pkgs, ...}: {
    stylix.targets.vicinae.enable = false;

    home.packages = [pkgs.inter];

    # qt5ct/kvantum override vicinae's own font setting
    systemd.user.services.vicinae.Service.UnsetEnvironment = ["QT_QPA_PLATFORMTHEME" "QT_STYLE_OVERRIDE"];

    programs.vicinae = {
      enable = true;
      package = pkgs.vicinae.overrideAttrs (old: {
        # volume commands shell out to pactl
        qtWrapperArgs = old.qtWrapperArgs ++ ["--suffix" "PATH" ":" "${pkgs.pulseaudio}/bin"];
        postPatch =
          (old.postPatch or "")
          + ''
            substituteInPlace src/server/src/server.cpp \
              --replace-fail '  font.setWeight(UI_FONT_WEIGHT);' \
                             '  font.setWeight(UI_FONT_WEIGHT); font.setCapitalization(QFont::AllLowercase);'
            substituteInPlace src/server/src/ui/qml/list/SectionHeader.qml \
              --replace-fail 'font.weight: Font.DemiBold' 'font.weight: Font.Normal'
          '';
      });
      mutableSettings = true; # vicinae rewrites settings.json from its gui
      systemd.enable = true;

      themes.aard = {
        meta = {
          name = "aard";
          description = "matches the aard quickshell frame";
          variant = "dark";
          inherits = "vicinae-dark";
        };

        colors = {
          core = {
            accent = "#ffffff";
            accent_foreground = "#000000";
            background = "#0a0a0a";
            foreground = "#eeffff";
            secondary_background = "#121212";
            border = "#1c1c1c";
          };

          main_window = {
            border = "#1c1c1c";
            footer.background = "#0a0a0a";
          };

          accents = {
            red = "#f07178";
            green = "#c3e88d";
            yellow = "#ffcb6b";
            orange = "#f78c6c";
            blue = "#82aaff";
            cyan = "#89ddff";
            magenta = "#c792ea";
            purple = "#c792ea";
          };

          text = {
            muted = "#888f8f";
            placeholder = "#5c6262";
            danger = "#f07178";
            success = "#c3e88d";
            selection = {
              background = "#ffffff";
              foreground = "#000000";
            };
          };

          input = {
            border = "#1c1c1c";
            border_focus = "#40ffffff";
            border_error = "#f07178";
          };

          list.item = {
            hover = {
              foreground = "#ffffff";
              secondary_foreground = "#eeffff";
            };
            selection = {
              background = "#1c1c1c";
              foreground = "#ffffff";
              secondary_background = "#262626";
              secondary_foreground = "#ffffff";
            };
          };

          grid.item = {
            background = "#121212";
            hover.outline = "#40ffffff";
            selection.outline = "#ffffff";
          };

          scrollbars.background = "#26ffffff";

          loading = {
            bar = "#ffffff";
            spinner = "#ffffff";
          };
        };
      };

      settings = {
        telemetry.system_info = false;
        updates.show_notice = false;
        tray.enabled = false;

        close_on_focus_loss = true;
        pop_to_root_on_close = true;
        escape_key_behavior = "close_window";

        font = {
          rendering = "native";
          normal.family = "Inter Variable";
        };

        theme = {
          dark.name = "aard";
          light.name = "aard";
        };

        launcher_window = {
          opacity = 0.7;
          material = "blur";
          rounding = 15;
          client_side_decorations = {
            enabled = true;
            border_width = 1;
            shadow_size = 0;
          };
          clock.format = "HH:mm";
          layer_shell = {
            keyboard_interactivity = "on_demand";
            layer = "top";
          };
        };

        # / is tmpfs: indexing all of ~ fills it
        providers.files.preferences.autoIndexing = false;
      };
    };

    persist.dirs = [
      ".config/vicinae" # gui-written settings.json
      ".local/share/vicinae" # clipboard history, usage ranking
    ];
  };
}
