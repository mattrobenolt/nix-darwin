{ config, lib, ... }:

{
  # OpenTofu reads $XDG_CONFIG_HOME/opentofu/tofurc only when XDG_CONFIG_HOME is
  # set. macOS leaves it unset, so ~/.tofurc is the path that works on every
  # host. OpenTofu expands $HOME in the value; it does not expand ~.
  home.file.".tofurc".text = ''
    plugin_cache_dir = "$HOME/.cache/terraform"
  '';

  # OpenTofu refuses to use a cache directory that does not exist, and it does
  # not create one itself.
  home.activation.opentofuCacheDir = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    $DRY_RUN_CMD mkdir -p ${lib.escapeShellArg "${config.home.homeDirectory}/.cache/terraform"}
  '';
}
