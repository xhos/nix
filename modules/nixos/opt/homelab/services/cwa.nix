{
  config,
  lib,
  pkgs,
  ...
}: let
  root = "/media/books";
in {
  options.homelab.cwa.enable = lib.mkEnableOption "calibre-web-automated ebook library with opds and kosync";

  config = lib.mkIf config.homelab.cwa.enable {
    homelab.docker.enable = true;

    homelab.exposedServices.books = {
      port = 8083;
      name = "calibre-web";
      allowTags = [config.homelab.config.tailnet.kindleTag];
      dashboard = {
        group = "media";
        icon = "sh:calibre-web";
      };
    };

    persist.dirs = ["/var/lib/cwa"];
    homelab.backup.services.cwa.paths = ["/var/lib/cwa" "${root}/library"];

    systemd.tmpfiles.rules = [
      "d /var/lib/cwa 0750 xhos users -"
      "d ${root} 0755 xhos users -"
      "d ${root}/library 0755 xhos users -"
      "d ${root}/ingest 0775 xhos users -"
    ];

    # update: nix run nixpkgs#nix-prefetch-docker -- --image-name crocodilestick/calibre-web-automated --image-tag <tag> --os linux --arch amd64
    virtualisation.oci-containers.containers.cwa = rec {
      imageFile = pkgs.dockerTools.pullImage {
        imageName = "crocodilestick/calibre-web-automated";
        imageDigest = "sha256:5e00373854247750cc3e4479b492ae09293ff5e06ed10177f226634d97888679";
        hash = "sha256-BC8oAA0aZ49IWGNwRFBPo42nSfhF1xx/HD0Xz7TPO8Q=";
        finalImageTag = "v4.0.8";
      };
      image = "${imageFile.imageName}:${imageFile.imageTag}";
      ports = ["127.0.0.1:8083:8083"];
      environment = {
        PUID = "1000";
        PGID = "100";
        TZ = config.time.timeZone;
      };
      volumes = [
        "/var/lib/cwa:/config"
        "${root}/library:/calibre-library"
        "${root}/ingest:/cwa-book-ingest"
      ];
    };
  };
}
