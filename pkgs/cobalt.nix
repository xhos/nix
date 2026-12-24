{
  pkgs,
  apiUrl,
  webHost,
}: let
  inherit (pkgs) lib;
  nodejs = pkgs.nodejs_24;
  pnpm = pkgs.pnpm_10;
in
  pkgs.stdenv.mkDerivation (finalAttrs: {
    pname = "cobalt-tools";
    version = "11.7.1";

    # imputnet/cobalt#1581, fixes youtube
    src = pkgs.fetchFromGitHub {
      owner = "imputnet";
      repo = "cobalt";
      rev = "2e8c384defaefa381bbdd51053ee0a7ebca2ee2a";
      hash = "sha256-gU+vhmaHKhH6lpd3AJuofxKVxnVAnA/nQHz7jnG05Yw=";
    };

    patches = [./cobalt-session-reset.patch];

    pnpmDeps = pkgs.fetchPnpmDeps {
      inherit (finalAttrs) pname version src;
      inherit pnpm;
      fetcherVersion = 5;
      hash = "sha256-YtoBA4T2naVrFDQKlGAElhW+vXFbDF6TI2jj1uFQq04=";
    };

    outputs = ["out" "web"];

    nativeBuildInputs = [nodejs pnpm pkgs.pnpmConfigHook pkgs.makeWrapper pkgs.python3 pkgs.node-gyp];

    env = {
      WEB_DEFAULT_API = apiUrl;
      WEB_HOST = webHost;
      npm_config_nodedir = nodejs;
      CXXFLAGS = "-include cstdint";
    };

    stripDebugList = ["share"];

    postPatch = ''
      mkdir -p .git/logs
      echo "ref: refs/heads/main" > .git/HEAD
      echo "0 ${finalAttrs.src.rev}" > .git/logs/HEAD
      echo "url = https://github.com/imputnet/cobalt" > .git/config
    '';

    buildPhase = ''
      runHook preBuild
      pnpm --filter=@imput/cobalt-web build
      pnpm --filter=@imput/cobalt-api deploy --prod --legacy --offline --ignore-scripts api-dist
      pushd api-dist/node_modules/isolated-vm
      sed -i "/'libraries': \[/,/\],/d" binding.gyp
      node-gyp rebuild --release -j $NIX_BUILD_CORES
      popd
      rm api-dist/node_modules/.pnpm/node_modules/@imput/cobalt-api
      runHook postBuild
    '';

    installPhase = ''
      runHook preInstall

      mkdir -p $out/share
      cp -r api-dist $out/share/cobalt
      cp -r .git $out/share/cobalt/.git
      cp -r web/build $web

      makeWrapper ${lib.getExe nodejs} $out/bin/cobalt \
        --chdir $out/share/cobalt \
        --set FFMPEG_BIN ${lib.getExe pkgs.ffmpeg-headless} \
        --add-flags src/cobalt.js

      runHook postInstall
    '';

    meta = {
      description = "Media downloader, api and web frontend";
      homepage = "https://github.com/imputnet/cobalt";
      license = with lib.licenses; [agpl3Only cc-by-nc-sa-40];
      mainProgram = "cobalt";
      platforms = lib.platforms.linux;
    };
  })
