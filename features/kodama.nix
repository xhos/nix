{inputs, ...}: {
  # kodama is a private repo on the tailnet-only forgejo ssh. hosts that don't
  # import this never touch the input, so they don't need to be able to fetch it
  flake.modules.nixos.kodama = {config, ...}: {
    imports = [inputs.kodama.nixosModules.default];
    # mk-nixos-system leaves kodama out of its pinned inputs, pin it here instead
    system.extraDependencies = [inputs.kodama];
    # environment.variables only reaches login shells, claude sessions it spawns need this
    systemd.user.services.kodama-agent.environment.CLAUDE_CONFIG_DIR = config.environment.variables.CLAUDE_CONFIG_DIR;
  };
}
