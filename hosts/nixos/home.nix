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
      age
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
      # whois over RDAP, from its own pin.
      inputs.whodis.packages.${pkgs.stdenv.hostPlatform.system}.default
      # Terminal markdown viewer, from its own pin.
      inputs.skink.packages.${pkgs.stdenv.hostPlatform.system}.default
      # Zig per-checkout build cache manager, from its own pin.
      inputs.shed.packages.${pkgs.stdenv.hostPlatform.system}.default
      # Nix linter and language server, from its own pin.
      inputs.nib.packages.${pkgs.stdenv.hostPlatform.system}.default
      # Diff Nix closures and system generations, from its own pin.
      inputs.dix.packages.${pkgs.stdenv.hostPlatform.system}.default
    ];
  };

  # Rex reads this on every host that has a server. No resume.trust.pi
  # override: Rex ships a pi rule that trusts `pi --session <uuid>` and keeps
  # PI_CODING_AGENT_DIR. Pi 1.8 reports the session ID when its file sits in
  # the default session directory, so an override that only matched a path
  # under it rejected every report (`no_rule`). Matches
  # hosts/darwin/home/rex.nix.
  xdg.configFile."rex/init.lua".text = ''
    -- Managed by home-manager (hosts/nixos/home.nix); see the comment there.

    -- Skink reports `skink <absolute doc path>` (no flags), and Rex ships
    -- no rule for it. Under `/` trusts a document anywhere. Matches
    -- hosts/darwin/home/rex.nix.
    rex.set("resume.trust.skink", {
      command = { "skink", rex.match.under("/") },
    })
  '';

  # The Zed remote server runs with the settings on this host, not the
  # client's. The Mac's session.trust_all_worktrees never crosses the wire,
  # so every SSH project here opened in Restricted Mode. The Mac also stops
  # persisting trust while that setting is on, so "Trust and Continue" never
  # reached this host again: the modal came back on every connect.
  #
  # Owned by home-manager, so anything Zed writes here is lost on rebuild.
  # This host runs the headless server only.
  xdg.configFile."zed/settings.json".text = ''
    {
      "session": {
        "trust_all_worktrees": true
      },
      "languages": {
        "Nix": {
          "language_servers": ["nil", "!nixd", "..."],
          "formatter": "language_server"
        }
      },
      "lsp": {
        "nil": {
          "binary": {
            "path": "/etc/profiles/per-user/matt/bin/nib",
            "arguments": ["lsp"]
          }
        }
      }
    }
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
