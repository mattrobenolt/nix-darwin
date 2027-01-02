# GitHub tokens for nix-darwin from gh. Full runbook: docs/github-nix-auth.md.
{
  lib,
  pkgs,
  ...
}:

let
  stateDir = "/Users/matt/.local/share/nix-github-auth";
  auth = import ../../common/nix-github-auth.nix {
    inherit pkgs lib stateDir;
    user = "matt";
    group = "staff";
    homeDir = "/Users/matt";
  };
in
{
  # Determinate's /etc/nix/nix.conf reads nix.custom.conf last, and !include
  # tolerates a missing file on an unbootstrapped machine or after reboot before
  # the first LaunchAgent tick.
  environment.etc."nix/nix.custom.conf".text = lib.mkAfter ''
    # Provided by hosts/darwin/nix-github-auth.nix: gh-brokered GitHub token for Nix.
    !include ${auth.tokenFile}
  '';

  # Runs inside matt's gui session where the login keychain is unlocked. Tokens
  # themselves live in the keyring via gh; only the derived access token lands
  # in auth.tokenFile at mode 0400.
  launchd.user.agents.nix-github-auth.serviceConfig = {
    ProgramArguments = [ "${auth.writer}/bin/nix-github-auth-refresh" ];
    RunAtLoad = true;
    StartInterval = 60;
    EnvironmentVariables = {
      HOME = "/Users/matt";
    };
  };
}
