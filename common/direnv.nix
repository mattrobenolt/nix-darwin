{ pkgs, inputs, ... }:

# zirenv replaces direnv: same .envrc semantics, same allow store, but the
# prompt hook is shell builtins plus stat instead of a process on every Enter.
# The module keeps home-manager's `programs.direnv` wiring and installs the
# binary as `direnv`, which is the name its hooks use and the name zirenv's own
# "run 'direnv allow'" message tells you to type.
#
# flake-env replaces nix-direnv's use_flake with a binary that caches the
# print-dev-env script. zirenv's module takes it from zirenv's own flake lock,
# so flake-env is not a pin here: it moves when zirenv moves.
{
  imports = [ inputs.zirenv.homeManagerModules.default ];

  programs.zirenv = {
    enable = true;
    flake-env.enable = true;
  };

  programs.direnv = {
    enableZshIntegration = true;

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
}
