{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.modules.wallpaperEngine;

  id = toString cfg.wallpaper;
  source = "${config.home.homeDirectory}/.local/share/Steam/steamapps/workshop/content/431960/${id}";
  crop = screen: cfg.crops.${screen} or "";
  copyDir = screen: "${config.xdg.cacheHome}/wallpaper-engine/${id}-${
    if crop screen == ""
    then "full"
    else lib.replaceStrings [":"] ["-"] (crop screen)
  }";

  unpack = pkgs.writeText "unpack-scene.py" ''
    import os, struct, sys

    pkg, dst = sys.argv[1], os.path.realpath(sys.argv[2])
    with open(pkg, "rb") as f:
        u32 = lambda: struct.unpack("<I", f.read(4))[0]
        f.read(u32())
        entries = [(f.read(u32()).decode(), u32(), u32()) for _ in range(u32())]
        base = f.tell()
        for name, offset, size in entries:
            out = os.path.realpath(os.path.join(dst, name))
            assert out.startswith(dst + os.sep), name
            os.makedirs(os.path.dirname(out), exist_ok=True)
            f.seek(base + offset)
            with open(out, "wb") as o:
                o.write(f.read(size))
  '';

  # --silent only zeroes the volume, a video with an audio track still shows up in mixers
  prepare = pkgs.writeShellApplication {
    name = "wallpaper-engine-prepare";
    runtimeInputs = with pkgs; [coreutils ffmpeg jq python3];
    text = ''
      src=$1 dst=$2 crop=''${3:-}
      if [[ -f "$dst/project.json" ]]; then exit 0; fi

      mkdir -p "$(dirname "$dst")"
      type=$(jq -r '.type | ascii_downcase' "$src/project.json")
      file=$(jq -r .file "$src/project.json")
      if [[ $type != video && ($type != scene || -z $crop) ]]; then
        ln -sfn "$src" "$dst"
        exit 0
      fi

      tmp=$(mktemp -d "$dst.XXXXXX")
      trap 'rm -rf "$tmp"' EXIT
      if [[ $type == video ]]; then
        out="video.''${file##*.}"
        video=(-c:v copy)
        if [[ -n $crop ]]; then
          video=(-vf "crop=$crop" -c:v libx264 -preset veryfast -crf 18)
        fi
        ffmpeg -nostdin -v error -y -i "$src/$file" -an "''${video[@]}" "$tmp/$out"
        jq --arg out "$out" '.file = $out' "$src/project.json" > "$tmp/project.json"
      else
        # shrinking the projection keeps the bottom left of the scene, x and y are ignored
        IFS=: read -r width height _ <<< "$crop"
        python3 -I ${unpack} "$src/''${file%.json}.pkg" "$tmp"
        cp "$src/project.json" "$tmp/project.json"
        jq --argjson w "$width" --argjson h "$height" \
          '.general.orthogonalprojection = {width: $w, height: $h}' "$tmp/$file" > "$tmp/scene.tmp"
        mv "$tmp/scene.tmp" "$tmp/$file"
      fi
      mv "$tmp" "$dst"
    '';
  };

  # connector names change between replugs, so resolve descriptions at start
  start = pkgs.writeShellApplication {
    name = "wallpaper-engine-start";
    runtimeInputs = [pkgs.jq pkgs.hyprland pkgs.coreutils];
    text = ''
      if [[ -z ''${HYPRLAND_INSTANCE_SIGNATURE:-} ]]; then
        newest=""
        for dir in "$XDG_RUNTIME_DIR"/hypr/*/; do
          if [[ -z $newest || $dir -nt $newest ]]; then newest=$dir; fi
        done
        HYPRLAND_INSTANCE_SIGNATURE=$(basename "$newest")
        export HYPRLAND_INSTANCE_SIGNATURE
      fi

      args=(--silent --no-audio-processing --layer background --fps ${toString cfg.fps} --assets-dir ${lib.escapeShellArg cfg.assetsDir})
      resolve() {
        hyprctl monitors -j | jq -r --arg m "$1" '(map(select(.name == $m or .description == $m))[0].name) // empty'
      }
      ${lib.concatMapStringsSep "
" (screen: ''
        name=$(resolve ${lib.escapeShellArg screen})
        if [[ -n $name ]]; then
          args+=(--screen-root "$name" --bg ${lib.escapeShellArg (copyDir screen)} --scaling ${cfg.scaling})
        fi
      '') cfg.screens}
      exec ${lib.getExe pkgs.linux-wallpaperengine} "''${args[@]}"
    '';
  };
in {
  options.modules.wallpaperEngine = with lib; {
    enable = mkEnableOption "live wallpapers via linux-wallpaperengine";

    wallpaper = mkOption {
      type = types.int;
      description = "workshop id, must be subscribed to in steam";
    };

    screens = mkOption {
      type = types.listOf types.str;
      description = "output names or monitor descriptions, one instance of the wallpaper per screen";
    };

    # linux-wallpaperengine can only center, so other framings need a cropped copy
    crops = mkOption {
      type = types.attrsOf types.str;
      default = {};
      example = {"Samsung Electric Company LS27AG30x H4PW500403" = "608:1080:0:0";};
      description = "crop (w:h:x:y) per screen, videos and scenes; scenes are always cropped from the left";
    };

    scaling = mkOption {
      type = types.enum ["stretch" "fit" "fill" "default"];
      default = "fill";
    };

    fps = mkOption {
      type = types.int;
      default = 30;
    };

    assetsDir = mkOption {
      type = types.str;
      default = "${config.home.homeDirectory}/.local/share/Steam/steamapps/common/wallpaper_engine/assets";
      description = "assets folder of the steam wallpaper engine install";
    };
  };

  # sits above hyprpaper, so the static wallpaper shows if this isn't running
  config = lib.mkIf cfg.enable {
    systemd.user.services.linux-wallpaperengine = {
      Unit = {
        Description = "live wallpaper";
        After = ["graphical-session.target" "hyprpaper.service"];
        # restarting with hyprpaper keeps this above it on the background layer
        PartOf = ["graphical-session.target" "hyprpaper.service"];
      };
      Service = {
        ExecStartPre = map (
          screen: lib.escapeShellArgs [(lib.getExe prepare) source (copyDir screen) (crop screen)]
        )
        cfg.screens;
        Environment = ["SDL_AUDIODRIVER=dummy" "SDL_AUDIO_DRIVER=dummy"];
        ExecStart = lib.getExe start;
        Restart = "on-failure";
        RestartSec = "5s";
      };
      Install.WantedBy = ["graphical-session.target"];
    };
  };
}
