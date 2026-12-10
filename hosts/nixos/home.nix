{ pkgs, inputs, ... }:

# Shared home-manager layer for all NixOS hosts (orbstack, nixos, launchpad).
# home-common.nix holds the cross-OS config (Mac included); this adds the
# Linux-shared package set. Host-specific bits stay in each host's own home.
{
  imports = [ ../../home-common.nix ];

  home = {
    username = "matt";
    homeDirectory = "/home/matt";
    sessionPath = [ "$HOME/.local/bin" ];

    packages = with pkgs; [
      ast-grep
      atuin
      awscli2
      bc
      bun
      curl
      deadnix
      dnsutils
      dust
      entr
      fastfetch
      fd
      file
      fzf
      gh
      glow
      gnutar
      google-cloud-sdk
      hexyl
      hwatch
      hyperfine
      jq
      just
      mtr
      nixd
      nixfmt
      nodejs
      oxfmt
      psmisc
      python3
      ripgrep
      rtk
      ruff
      socat
      statix
      strace
      uv
      vim.xxd # xxd only; these hosts do not install vim
      wget
      whois
      yq
      zoxide
      # pin management, from the flake's tack pin so the CLI matches the
      # resolver that wrote .tack/pins.lock.json.
      inputs.tack.packages.${pkgs.stdenv.hostPlatform.system}.default
    ];
  };

  # Zig keeps a per-project local cache (`.zig-cache`) plus a global one. Point
  # the local cache at the global root so every project shares one store, and a
  # single `rm -rf ~/.cache/zig` clears the whole pile. The cost is that a
  # poisoned build can no longer be fixed per project. The package store is a
  # sibling, not a child, so clearing caches never forces a re-download.
  home.sessionVariablesExtra = ''
    export ZIG_LOCAL_CACHE_DIR="$HOME/.cache/zig"
    export ZIG_LOCAL_PKG_DIR="$HOME/.cache/zig-pkg"
  '';

  # Rex reads this on every host that has a server. No resume.trust.pi
  # override: Rex ships a pi rule that trusts `pi --session <uuid>` and keeps
  # PI_CODING_AGENT_DIR. Pi 1.8 reports the session ID when its file sits in
  # the default session directory, so an override that only matched a path
  # under it rejected every report (`no_rule`). Matches
  # hosts/darwin/home/rex.nix.
  xdg.configFile."rex/init.lua".text = ''
    -- Managed by home-manager (hosts/nixos/home.nix); see the comment there.
  '';

  programs = {
    home-manager.enable = true;

    ssh = {
      enable = true;
      enableDefaultConfig = false;
      settings."github.com".User = "git";
    };
  };
}
