{pkgs}:
pkgs.writeShellApplication {
  name = "whspr";
  runtimeInputs = with pkgs; [
    whisper-cpp-vulkan
    sox
    wl-clipboard
    coreutils
  ];
  runtimeEnv.MODEL = pkgs.fetchurl {
    url = "https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-large-v3-q5_0.bin";
    hash = "sha256-11eV7P8/g7X6qJ0ZAGBK2MeAq9Vzn65AbeGfI+zZitE=";
  };
  text = ''
    #!/usr/bin/env bash
    set -euo pipefail

    DIR="/tmp/whisper-dictate"
    AUDIO="$DIR/recording.wav"
    REC_PID="$DIR/recording.pid"
    TRN_FLAG="$DIR/transcribing.flag"
    TEXT="$DIR/recording.txt"
    mkdir -p "$DIR"

    # stop
    if [[ -f "$REC_PID" && -s "$REC_PID" ]] && kill -0 "$(cat "$REC_PID")" 2>/dev/null; then
      kill "$(cat "$REC_PID")" && rm -f "$REC_PID"
      until [[ -s "$AUDIO" ]]; do sleep 0.1; done

      notify-send "whisper" "transcribing..." -t 1500
      touch "$TRN_FLAG"

      whisper-cli --model "$MODEL" --file "$AUDIO" --language auto \
        --output-txt --output-file "$DIR/recording"

      if [[ -s "$TEXT" ]]; then
        wl-copy < "$TEXT"
        notify-send "whisper" "copied to clipboard" -t 2000
      else
        notify-send "whisper" "no speech detected" -t 2000
      fi

      rm -f "$AUDIO" "$TEXT" "$TRN_FLAG"
      exit 0
    fi

    notify-send "whisper" "recording..." -t 1500
    sox -q -v 0.7 -d -r 16000 -c 1 -b 16 "$AUDIO" &
    echo $! > "$REC_PID"
    until [[ -s "$AUDIO" ]]; do sleep 0.05; done
  '';
}
