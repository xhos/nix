{
  config,
  lib,
  pkgs,
  ...
}: let
  port = 8087;
in {
  options.homelab.bentopdf.enable = lib.mkEnableOption "bentopdf in-browser pdf toolkit";

  config = lib.mkIf config.homelab.bentopdf.enable {
    homelab.exposedServices.pdf = {
      inherit port;
      name = "bentopdf";
      dashboard = {
        group = "tools";
        icon = "sh:bentopdf";
      };
    };

    services.caddy.virtualHosts."http://:${toString port}" = {
      listenAddresses = ["127.0.0.1"];
      extraConfig = ''
        root * ${pkgs.bentopdf}
        encode zstd gzip
        header {
          Cross-Origin-Opener-Policy same-origin
          Cross-Origin-Embedder-Policy credentialless
        }

        @soffice path /libreoffice-wasm/*.gz
        header @soffice Content-Encoding gzip
        header /libreoffice-wasm/soffice.wasm.gz Content-Type application/wasm

        try_files {path} {path}.html {path}/index.html
        file_server
      '';
    };
  };
}
