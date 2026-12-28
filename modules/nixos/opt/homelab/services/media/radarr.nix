{
  config,
  lib,
  ...
}: {
  options.homelab.media.radarr.enable = lib.mkEnableOption "radarr movie collection manager";

  config = let
    port = toString config.services.radarr.settings.server.port;
    secret = name: config.sops.secrets."media/${name}".path;
  in
    lib.mkIf config.homelab.media.radarr.enable {
      sops.secrets."media/api/radarr" = {
        group = "media";
        mode = "0440";
      };
      sops.secrets."media/password/radarr" = {
        group = "media";
        mode = "0440";
      };

      persist.dirs = ["/var/lib/radarr"];

      services.radarr.enable = true;
      services.radarr.apiKeyFile = secret "api/radarr";
      homelab.exposedServices.radarr = {
        port = config.services.radarr.settings.server.port;
        dashboard.group = "media";
      };

      systemd.services.radarr.unitConfig.RequiresMountsFor = ["/media"];

      systemd.services.radarr.environment = {
        RADARR__AUTH__METHOD = "Forms";
        RADARR__AUTH__REQUIRED = "DisabledForLocalAddresses";
      };

      systemd.tmpfiles.rules = [
        "d /media/movies 0775 root media -"
      ];

      services.declarr.config.radarr = {
        declarr = {
          type = "radarr";
          url = "http://127.0.0.1:${port}";
        };

        config.host = {
          apiKey = secret "api/radarr";
          authenticationMethod = "forms";
          authenticationRequired = "disabledForLocalAddresses";
          allowedHosts = lib.concatStringsSep "," [
            "localhost"
            "127.0.0.1"
            config.networking.hostName
            config.homelab.config.homelabLocalIP
            "${config.networking.hostName}.ts.${config.homelab.config.domain}"
            "radarr.${config.homelab.config.domain}"
          ];
          username = "xhos";
          password = secret "password/radarr";
          passwordConfirmation = secret "password/radarr";
        };

        config.mediamanagement = {
          autoUnmonitorPreviouslyDownloadedMovies = true;
          recycleBin = "/media/recycle";
          recycleBinCleanupDays = 7;
          downloadPropersAndRepacks = "doNotPrefer";
        };

        regexPatterns = {
          "Russian Subs" = "(?i)\\b(rus(sian)?[\\s._-]?sub|sub[\\s._-]?rus)\\b";
        };

        customFormat = {
          "Russian Subs".conditions = [
            {
              name = "Russian Subs";
              type = "release_title";
              pattern = "Russian Subs";
              negate = false;
              required = true;
            }
          ];

          "Russian Audio".conditions = [
            {
              name = "Russian Audio";
              type = "language";
              language = "russian";
              negate = false;
              required = true;
            }
          ];

          "Dual Audio".conditions = [
            {
              name = "English Audio";
              type = "language";
              language = "english";
              negate = false;
              required = true;
            }
            {
              name = "Russian Audio";
              type = "language";
              language = "russian";
              negate = false;
              required = true;
            }
          ];

          "Remux".conditions = [
            {
              name = "Remux";
              type = "release_title";
              pattern = "Remux";
              negate = false;
              required = true;
            }
          ];
        };

        downloadClient.qBittorrent = {
          implementation = "QBittorrent";
          fields = {
            host = config.vpnNamespaces.proton.namespaceAddress;
            port = 8080;
            username = "admin";
            password = config.sops.secrets."media/password/qbit".path;
          };
        };

        rootFolder = ["/media/movies"];

        notification =
          if config.homelab.media.jellyfin.enable
          then {
            Jellyfin = {
              implementation = "MediaBrowser";
              onDownload = true;
              onUpgrade = true;
              onRename = true;
              onMovieDelete = true;
              onMovieFileDelete = true;
              onMovieFileDeleteForUpgrade = false;
              fields = {
                host = "127.0.0.1";
                port = 8096;
                useSsl = false;
                apiKey = secret "api/jellyfin";
                notify = false;
                updateLibrary = true;
              };
            };
          }
          else null;

        qualityProfile."1080p Balanced" = {
          upgradesAllowed = true;
          upgradeUntilScore = 10000;
          minCustomFormatScore = 0;
          custom_formats = [
            {
              name = "Russian Subs";
              score = 800;
            }
            {
              name = "Russian Audio";
              score = 1500;
            }
            {
              name = "Dual Audio";
              score = 2000;
            }
            {
              name = "Remux";
              score = -10000;
            }
          ];
        };
      };
    };
}
