# Pure builder for the shared GitHub-for-Nix token writer script.
#
# Called by the Darwin and Linux platform modules:
#   hosts/darwin/nix-github-auth.nix
#   hosts/nixos/launchpad/nix-github-auth.nix
#
# `gh` >= 2.108 mints expiring OAuth tokens (8h access, 6-month rotating refresh)
# on `gh auth login` / `gh auth refresh --expiring`, and `gh auth token` renews the
# access token itself before printing it. This writer bridges that into Nix's
# static `access-tokens` setting via an atomically replaced fragment on disk.
{
  pkgs,
  lib,
  user,
  group,
  homeDir,
  stateDir,
}:

let
  tokenFile = "${stateDir}/access-tokens.conf";
in
{
  inherit tokenFile;

  writer = pkgs.writeShellApplication {
    name = "nix-github-auth-refresh";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      set -u
      state_dir=${lib.escapeShellArg stateDir}
      token_file=${lib.escapeShellArg tokenFile}
      user_home=${lib.escapeShellArg homeDir}
      user_name=${lib.escapeShellArg user}
      group_name=${lib.escapeShellArg group}

      mkdir -p "$state_dir" || exit 0
      chmod 0700 "$state_dir" 2>/dev/null || true

      # Strip ambient GH_TOKEN / GITHUB_TOKEN so gh uses its own stored credential
      # and runs its expiry check + auto-refresh. Never overwrite a good token
      # file when gh is signed out, offline, or blocked on a locked keychain.
      token=$(
        (
          unset GH_TOKEN GITHUB_TOKEN
          HOME="$user_home"
          export HOME
          ${pkgs.gh}/bin/gh auth token --hostname github.com 2>/dev/null
        ) || true
      )
      case "$token" in
        "") exit 0 ;;
        *[!a-zA-Z0-9_]*) exit 0 ;;
      esac

      umask 077
      tmp="$token_file.tmp.$$"
      trap 'rm -f "$tmp"' EXIT INT TERM
      printf 'access-tokens = github.com=%s\n' "$token" > "$tmp" || exit 0
      chmod 0400 "$tmp" || exit 0
      if [ "$EUID" = "0" ]; then
        chown "$user_name:$group_name" "$tmp" 2>/dev/null || true
      fi
      mv -f "$tmp" "$token_file" || exit 0
      chmod 0400 "$token_file" 2>/dev/null || true
      trap - EXIT INT TERM
    '';
  };
}
