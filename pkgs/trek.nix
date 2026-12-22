{pkgs}: let
  inherit (pkgs) lib;
in
  pkgs.buildNpmPackage (finalAttrs: {
    pname = "trek";
    version = "5.3.0";

    src = pkgs.fetchFromGitHub {
      owner = "xhos";
      repo = "trek-with-map-drawing";
      rev = "a291ef817afd85708e85a5d6475bb9e74008ed9a";
      hash = "sha256-etiw3tYnoBkTI+fQmrJTOoNOS0IY81OJTBWH0lN5VGY=";
    };

    npmDepsHash = "sha256-/7wAykDQVhV3af6Ua8SngkY6MI8kHLjdVwwotGUMaUw=";
    nodejs = pkgs.nodejs_24;

    nativeBuildInputs = with pkgs; [makeWrapper autoPatchelfHook python3];
    buildInputs = [pkgs.stdenv.cc.cc.lib];

    npmRebuildFlags = ["--ignore-scripts"];
    dontCheckForBrokenSymlinks = true;

    buildPhase = ''
      runHook preBuild
      patchShebangs {client,server,shared}/node_modules
      npm run build --workspace=shared
      npm run build --workspace=server
      npm run build --workspace=client
      runHook postBuild
    '';

    installPhase = ''
      runHook preInstall

      app=$out/share/trek
      mkdir -p $app/server/scripts $app/shared

      npm ci --workspace=server --omit=dev --ignore-scripts

      rm -rf node_modules/@*/*-musl node_modules/bare-*/prebuilds

      pushd node_modules/better-sqlite3
      rm -rf prebuilds
      npm run build-release --offline
      find build -mindepth 1 -not -path build/Release -not -path build/Release/better_sqlite3.node -delete
      popd

      cp -a node_modules package.json wiki $app/
      cp -a shared/dist shared/package.json $app/shared/
      cp -a server/node_modules server/dist server/assets server/package.json server/tsconfig.json server/reset-admin.js $app/server/
      cp server/scripts/migrate-encryption.ts server/scripts/migrate-encryption-stores.ts $app/server/scripts/
      cp -a client/dist $app/server/public
      cp -a client/public/fonts $app/server/public/fonts

      ln -s ../../data $app/server/data
      ln -s ../../uploads $app/server/uploads

      makeWrapper ${lib.getExe finalAttrs.nodejs} $out/bin/trek \
        --add-flags "--require tsconfig-paths/register" \
        --add-flags "dist/index.js"

      runHook postInstall
    '';

    meta = {
      description = "Self-hosted collaborative travel and trip planner, with map drawing";
      homepage = "https://github.com/xhos/trek-with-map-drawing";
      license = lib.licenses.agpl3Only;
      mainProgram = "trek";
      platforms = lib.platforms.linux;
    };
  })
