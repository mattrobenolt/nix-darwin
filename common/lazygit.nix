_:

{
  programs.lazygit = {
    enable = true;
    settings = {
      git = {
        diffRenderers = [
          {
            colorArg = "always";
            # Display options come from the [delta] section in git config.
            # Only lazygit's own file-link handler belongs here.
            command = "delta --paging=never --hyperlinks-file-link-format=\"lazygit-edit://{path}:{line}\"";
          }
        ];
      };
      os = {
        editPreset = "zed";
      };
      gui = {
        nerdFontsVersion = "3";
      };
      update = {
        method = "never";
      };
      theme = {
        activeBorderColor = [
          "#a6e3a1"
          "bold"
        ];
        inactiveBorderColor = [ "#a6adc8" ];
        optionsTextColor = [ "#89b4fa" ];
        selectedLineBgColor = [ "#313244" ];
        cherryPickedCommitBgColor = [ "#45475a" ];
        cherryPickedCommitFgColor = [ "#a6e3a1" ];
        unstagedChangesColor = [ "#f38ba8" ];
        defaultFgColor = [ "#cdd6f4" ];
        searchingActiveBorderColor = [ "#f9e2af" ];
      };
      authorColors = {
        "*" = "#b4befe";
      };
    };
  };
}
