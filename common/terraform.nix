{ config, lib, ... }:

{
  # OpenTofu reads $XDG_CONFIG_HOME/opentofu/tofurc only when XDG_CONFIG_HOME is
  # set. macOS leaves it unset, so ~/.tofurc is the path that works on every
  # host. OpenTofu expands $HOME in the value; it does not expand ~.
  #
  # Terraform reads ~/.terraformrc and ignores ~/.tofurc. Both share one
  # provider cache directory.
  home = {
    file = {
      ".tofurc".text = ''
        plugin_cache_dir = "$HOME/.cache/terraform"
      '';
      ".terraformrc".text = ''
        plugin_cache_dir = "$HOME/.cache/terraform"
      '';
    };

    # OpenTofu and Terraform refuse to use a cache directory that does not
    # exist, and neither creates one itself.
    activation.terraformCacheDir = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      $DRY_RUN_CMD mkdir -p ${lib.escapeShellArg "${config.home.homeDirectory}/.cache/terraform"}
    '';
  };
}
