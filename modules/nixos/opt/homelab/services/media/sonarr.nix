{
  config,
  lib,
  ...
}: {
  options.homelab.media.sonarr.enable = lib.mkEnableOption "sonarr series/anime collection manager";

  config = let
    port = toString config.services.sonarr.settings.server.port;
    secret = name: config.sops.secrets."media/${name}".path;
  in
    lib.mkIf config.homelab.media.sonarr.enable {
      sops.secrets."media/api/sonarr" = {
        group = "media";
        mode = "0440";
      };
      sops.secrets."media/password/sonarr" = {
        group = "media";
        mode = "0440";
      };

      persist.dirs = [
        "/var/lib/sonarr"
        "/var/lib/declarr"
      ];

      services.sonarr.enable = true;
      services.sonarr.apiKeyFile = secret "api/sonarr";
      homelab.exposedServices.sonarr = {
        port = config.services.sonarr.settings.server.port;
        dashboard.group = "media";
      };

      systemd.services.sonarr.unitConfig.RequiresMountsFor = ["/media"];

      systemd.services.sonarr.environment = {
        SONARR__AUTH__METHOD = "Forms";
        SONARR__AUTH__REQUIRED = "DisabledForLocalAddresses";
      };

      systemd.tmpfiles.rules = [
        "d /media/anime 0775 root media -"
        "d /media/tv 0775 root media -"
      ];

      services.declarr.config.sonarr = {
        declarr = {
          type = "sonarr";
          url = "http://127.0.0.1:${port}";
        };

        config.host = {
          apiKey = secret "api/sonarr";
          authenticationMethod = "forms";
          authenticationRequired = "disabledForLocalAddresses";
          allowedHosts = lib.concatStringsSep "," [
            "localhost"
            "127.0.0.1"
            config.networking.hostName
            config.homelab.config.homelabLocalIP
            "${config.networking.hostName}.ts.${config.homelab.config.domain}"
            "sonarr.${config.homelab.config.domain}"
          ];
          username = "xhos";
          password = secret "password/sonarr";
          passwordConfirmation = secret "password/sonarr";
        };

        config.mediamanagement = {
          autoUnmonitorPreviouslyDownloadedEpisodes = true;
          recycleBin = "/media/recycle";
          recycleBinCleanupDays = 7;
          downloadPropersAndRepacks = "doNotPrefer";
        };

        regexPatterns = {
          "Russian Subs" = "(?i)\\b(anilib|rus(sian)?)\\b";
          "Anime Raws" = "(?i)\\b(raw|raws)\\b";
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

          "Dubs Only".conditions = [
            {
              name = "English Audio";
              type = "language";
              language = "english";
              negate = false;
              required = true;
            }
            {
              name = "Not Japanese Audio";
              type = "language";
              language = "japanese";
              negate = true;
              required = true;
            }
          ];

          "Anime Dual Audio".conditions = [
            {
              name = "Dual Audio";
              type = "release_title";
              pattern = "Dual Audio";
              negate = false;
              required = true;
            }
          ];

          "Anime Raws".conditions = [
            {
              name = "Anime Raws";
              type = "release_title";
              pattern = "Anime Raws";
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

        rootFolder = ["/media/anime" "/media/tv"];

        # Declarr owns the Connect list; declare any other connections here too.
        notification =
          if config.homelab.media.jellyfin.enable
          then {
            Jellyfin = {
              implementation = "MediaBrowser";
              onDownload = true;
              onUpgrade = true;
              onImportComplete = true;
              onRename = true;
              onSeriesDelete = true;
              onEpisodeFileDelete = true;
              onEpisodeFileDeleteForUpgrade = false;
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

        qualityProfile."1080p TV" = {
          upgradesAllowed = true;
          upgrade_until = {
            id = -1;
            name = "WEB 1080p";
          };
          qualities = [
            {
              id = -1;
              name = "WEB 1080p";
              qualities = [
                {name = "WEBDL-1080p";}
                {name = "WEBRip-1080p";}
              ];
            }
            {name = "HDTV-1080p";}
            {
              id = -2;
              name = "WEB 720p";
              qualities = [
                {name = "WEBDL-720p";}
                {name = "WEBRip-720p";}
              ];
            }
            {name = "HDTV-720p";}
          ];
          minCustomFormatScore = 0;
          custom_formats = [];
        };

        # Keep the database template key while giving the profile a clearer name.
        qualityProfile."1080p Balanced" = {
          name = "1080p Anime";
          upgradesAllowed = true;
          upgradeUntilScore = 10000;
          minCustomFormatScore = 0;
          custom_formats = [
            {
              name = "Russian Subs";
              score = 800;
            }
            {
              name = "Dubs Only";
              score = 1500;
            }
            {
              name = "Anime Dual Audio";
              score = 2000;
            }
            {
              name = "Anime Raws";
              score = -10000;
            }
          ];
        };
      };
    };
}
