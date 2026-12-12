{
  flake.modules.homeManager.desktop = {
    programs.chromium = {
      enable = true;
      commandLineArgs = ["--ozone-platform-hint=auto"];
      extensions = [
        {id = "fcoeoabgfenejglbffodgkkbkcdhcgfn";} # claude
        {id = "ddkjiahejlhfcafbddmgiahcphecmpfh";} # ublock origin lite
        {id = "ghmbeldphafepmbegfdlkpapadhbakde";} # proton pass
      ];
    };

    persist.dirs = [
      ".config/chromium"
      ".cache/chromium"
    ];
  };
}
