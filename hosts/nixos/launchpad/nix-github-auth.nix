# GitHub tokens for Nix on launchpad from gh. Full runbook: docs/github-nix-auth.md.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  stateDir = "/var/lib/nix-github-auth";
  homeDir = config.users.users.matt.home;
  auth = import ../../../common/nix-github-auth.nix {
    inherit pkgs lib stateDir;
    user = "matt";
    group = "users";
    inherit homeDir;
  };
in
{
  nix.extraOptions = "!include ${auth.tokenFile}";

  systemd = {
    tmpfiles.rules = [
      "d ${stateDir} 0700 matt users -"
      "z ${auth.tokenFile} 0400 matt users -"
    ];

    services.nix-github-auth = {
      description = "Write current gh GitHub token to Nix access-tokens.conf";
      # Starting the oneshot with multi-user.target also populates the file
      # during `nixos-rebuild switch` activation, before the first timer tick.
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "oneshot";
        User = "matt";
        Group = "users";
        Environment = "HOME=${homeDir}";
        ExecStart = "${auth.writer}/bin/nix-github-auth-refresh";
      };
    };

    timers.nix-github-auth = {
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnCalendar = "minutely";
        Persistent = true;
      };
    };
  };
}
