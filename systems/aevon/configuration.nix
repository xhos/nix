{
  hosts.aevon = {
    nixos = {
      inputs,
      config,
      pkgs,
      ...
    }: {
      imports = [
        inputs.nixos-wsl.nixosModules.default
      ];

      profile = "full";

      virtualisation.docker.enable = true;

      wsl.enable = true;
      wsl.defaultUser = "xhos";

      wsl.interop.includePath = false;
      wsl.wslConf.interop.appendWindowsPath = false;

      systemd.services."user@".serviceConfig.ExecStartPre = let
        waitForWslMount = pkgs.writeShellScript "wait-for-wsl-runtime-dir" ''
          dir=/run/user/$1
          [ -d /mnt/wslg ] || exit 0
          for _ in $(${pkgs.coreutils}/bin/seq 1 75); do
            n=$(${pkgs.gawk}/bin/awk -v d="$dir" '$5 == d' /proc/self/mountinfo | ${pkgs.coreutils}/bin/wc -l)
            [ "$n" -ge 2 ] && exit 0
            ${pkgs.coreutils}/bin/sleep 0.2
          done
          echo "WSL runtime dir mount did not appear on $dir, starting anyway" >&2
        '';
      in ["${waitForWslMount} %i"];

      system.activationScripts.wslUserBus.text = let
        user = config.wsl.defaultUser;
        systemctl = "${config.systemd.package}/bin/systemctl";
      in ''
        if [ -d /run/systemd/system ]; then
          uid=$(id -u ${user} 2>/dev/null || true)
          if [ -n "$uid" ] && ${systemctl} is-active --quiet "user@$uid.service" \
             && [ ! -S "/run/user/$uid/bus" ]; then
            echo "user bus for ${user} hidden by WSLg mount, restarting user@$uid.service"
            ${systemctl} restart "user@$uid.service" || true
          fi
        fi
      '';

      networking.hostName = "aevon";
      nixpkgs.hostPlatform = "x86_64-linux";

      system.stateVersion = "25.05";
    };

    home = {
      config,
      pkgs,
      ...
    }: {
      stylix.base16Scheme = "${pkgs.base16-schemes}/share/themes/tokyo-night-storm.yaml";

      headless = true;

      modules.secrets.enable = true;

      modules.wsl = {
        windowsHome = "/mnt/c/Users/KudriaMa";
        memory = "10GB";
        terminalProfileGuid = "{41ae03f2-5542-51cf-a1c0-3a444db570ec}";
      };

      home.sessionPath = ["${config.home.homeDirectory}/work/eiad/.build"];

      programs.zsh.initContent = ''
        if command -v eiad >/dev/null; then
          source <(eiad completion zsh)
        fi
      '';

      home.packages = [pkgs.oracle-instantclient];
      home.sessionVariables = {
        LD_LIBRARY_PATH = "${pkgs.oracle-instantclient.lib}/lib";
        TNS_ADMIN = "/mnt/c/eiad/tns";
      };

      shell = "zsh";
      prompt = "starship";
    };
  };
}
