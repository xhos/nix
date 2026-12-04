{
  config,
  lib,
  pkgs,
  ...
}: let
  domain = config.homelab.config.domain;
  stateDir = config.services.forgejo.stateDir;
  customDir = config.services.forgejo.customDir;

  css = pkgs.linkFarm "forgejo-css" {"theme-xhos.css" = ./forgejo/theme-xhos.css;};
  # loads forgejo/xhos.js, which adds the github mirror links
  footer = pkgs.writeText "footer.tmpl" ''
    <script src="{{AppSubUrl}}/assets/xhos.js" defer></script>
  '';
in {
  options.homelab.forgejo.enable = lib.mkEnableOption "forgejo git forge";

  config = lib.mkIf config.homelab.forgejo.enable {
    homelab.exposedServices.git = {
      port = 3030;
      name = "forgejo";
      exposed = true;
      dashboard = {
        group = "personal";
        icon = "sh:forgejo";
      };
    };

    # db is covered by the postgres dump; this holds repos and the key encrypting mirror creds
    persist.dirs = [stateDir];
    homelab.backup.services.forgejo = {
      paths = [stateDir];
      exclude = ["${stateDir}/log" "${stateDir}/data/repo-archive"];
    };

    # github push mirrors are per repo, set up in repo settings -> mirror
    services.forgejo = {
      enable = true;
      database.type = "postgres";
      lfs.enable = true;

      settings = {
        server = {
          DOMAIN = "git.${domain}";
          ROOT_URL = "https://git.${domain}/";
          HTTP_ADDR = "127.0.0.1";
          HTTP_PORT = 3030;
          LANDING_PAGE = "/xhos";

          # built-in sshd on the tailnet only, host sshd never sees git traffic
          START_SSH_SERVER = true;
          BUILTIN_SSH_SERVER_USER = "git";
          SSH_DOMAIN = "${config.networking.hostName}.ts.${domain}";
          SSH_PORT = 2222;
          SSH_LISTEN_PORT = 2222;
        };

        service = {
          DISABLE_REGISTRATION = true;
          DEFAULT_KEEP_EMAIL_PRIVATE = true;
          DEFAULT_ALLOW_CREATE_ORGANIZATION = false;
          SHOW_MILESTONES_DASHBOARD_PAGE = false;
          ENABLE_TIMETRACKING = false;
        };
        # single-user instance, drop the multi-user surface
        "service.explore" = {
          DISABLE_USERS_PAGE = true;
          DISABLE_ORGANIZATIONS_PAGE = true;
          DISABLE_CODE_PAGE = true;
        };
        admin.DISABLE_REGULAR_ORG_CREATION = true;
        repository = {
          DISABLED_REPO_UNITS = "repo.wiki,repo.ext_wiki,repo.projects";
          DISABLE_STARS = true;
          DISABLE_FORKS = true;
        };
        openid.ENABLE_OPENID_SIGNIN = false;
        # memory sessions log you out on every rebuild
        session.PROVIDER = "db";
        # runners live on magi, `uses: actions/checkout@v4` resolves against github
        actions = {
          ENABLED = true;
          DEFAULT_ACTIONS_URL = "github";
        };

        # public instance: no version leak, no third-party avatar requests
        other = {
          SHOW_FOOTER_VERSION = false;
          SHOW_FOOTER_POWERED_BY = false;
        };
        api.ENABLE_SWAGGER = false;
        picture = {
          DISABLE_GRAVATAR = true;
          ENABLE_FEDERATED_AVATAR = false;
        };

        "cron.git_gc_repos".ENABLED = true;

        ui = {
          DEFAULT_THEME = "xhos";
          THEMES = "xhos,forgejo-auto,forgejo-light,forgejo-dark";
        };
      };
    };

    # templates are only read at startup
    systemd.services.forgejo.restartTriggers = [footer];

    systemd.tmpfiles.rules = [
      "d '${customDir}/public' 0750 forgejo forgejo - -"
      "d '${customDir}/public/assets' 0750 forgejo forgejo - -"
      "L+ '${customDir}/public/assets/css' - - - - ${css}"
      "L+ '${customDir}/public/assets/img' - - - - ${./forgejo/img}"
      "L+ '${customDir}/public/assets/xhos.js' - - - - ${./forgejo/xhos.js}"
      "d '${customDir}/templates' 0750 forgejo forgejo - -"
      "d '${customDir}/templates/custom' 0750 forgejo forgejo - -"
      "L+ '${customDir}/templates/custom/footer.tmpl' - - - - ${footer}"
      # crawlers walking every commit are expensive, discovery happens on github
      "L+ '${customDir}/public/robots.txt' - - - - ${pkgs.writeText "robots.txt" ''
        User-agent: *
        Disallow: /
      ''}"
    ];
  };
}
