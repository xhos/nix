{inputs, ...}: {
  flake.modules.nixos.nagomi-mcp = {
    config,
    lib,
    pkgs,
    ...
  }: let
    secret = config.sops.secrets."env/nagomi/shared".path;

    nagomi-mcp = pkgs.writeShellApplication {
      name = "nagomi-mcp";
      text = ''
        # the file also holds s3 and garage keys
        NAGOMI_API_KEY=$(sed -n 's/^API_KEY="\?\([^"]*\)"\?$/\1/p' ${secret})
        export NAGOMI_API_KEY
        export NAGOMI_CORE_URL=https://core.nagomi.xhos.dev
        export NAGOMI_MCP_USER_ID=4a335d8e-7c6c-437d-b6a5-ecf1247607d0
        exec ${lib.getExe inputs.nagomi-mcp.packages.${pkgs.stdenv.hostPlatform.system}.default}
      '';
    };

    # managed-mcp.json would switch off every other server
    claudePlugin = pkgs.writeTextDir ".claude-plugin/plugin.json" (builtins.toJSON {
      name = "nagomi";
      version = "1.0.0";
      description = "nagomi finance tracker";
      mcpServers.nagomi.command = lib.getExe nagomi-mcp;
    });
  in {
    sops.secrets."env/nagomi/shared".owner = "xhos";

    environment.systemPackages = [nagomi-mcp];
    environment.variables.CLAUDE_CODE_PLUGIN_DIRS = "${claudePlugin}";
  };
}
