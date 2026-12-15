{ config, lib, ... }:

{
  # Terragrunt puts each unit's .terragrunt-cache work directory under this
  # root. It appends a hash of the unit working directory and source, so one
  # shared root is safe across projects. v0.86 reads TG_DOWNLOAD_DIR.
  home = {
    sessionVariables = {
      TG_DOWNLOAD_DIR = "${config.home.homeDirectory}/.cache/terragrunt";
      # Used when the provider cache server or auto-provider-cache-dir
      # experiment is enabled; share OpenTofu/Terraform's provider cache.
      TG_PROVIDER_CACHE_DIR = "${config.home.homeDirectory}/.cache/terraform";
    };

    activation.terragruntCacheDir = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      $DRY_RUN_CMD mkdir -p ${lib.escapeShellArg "${config.home.homeDirectory}/.cache/terragrunt"}
    '';
  };
}
