{ pkgs, inputs, ... }:

let
  system = pkgs.stdenv.hostPlatform.system;
  # zirenv reports direnv's version and keeps direnv's allow store; it replaces
  # the binary, so home-manager's hook call points at this package instead.
  zirenv = inputs.zirenv.packages.${system}.default;
  # Install it under both names. `direnv` keeps direnv-era scripts working
  # (flake-env's reload helper calls `direnv exec`); `zirenv` is what the
  # project calls itself, and what its messages tell you to run.
  direnv = pkgs.runCommand "zirenv" { meta.mainProgram = "direnv"; } ''
    mkdir -p $out/bin
    ln -s ${zirenv}/bin/zirenv $out/bin/direnv
    ln -s ${zirenv}/bin/zirenv $out/bin/zirenv
  '';
  # flake-env ships the use_flake shim as a direnvrc fragment. direnv sources
  # everything in lib/, which is where nix-direnv used to put its script.
  flake-env = inputs.flake-env.packages.${system}.default;
in
{
  programs.direnv = {
    enable = true;
    enableZshIntegration = true;
    package = direnv;
    nix-direnv.enable = false;

    config = {
      global = {
        bash_path = "${pkgs.bash}/bin/bash";
        hide_env_diff = true;
        log_filter = "^$";
        warn_timeout = "1m";
        strict_env = true;
      };

      whitelist.prefix = [
        "/"
      ];
    };
  };

  xdg.configFile."direnv/lib/flake-env.sh".source = "${flake-env}/share/flake-env/direnvrc";
}
