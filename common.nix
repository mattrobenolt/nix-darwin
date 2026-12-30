{
  pkgs,
  lib,
  inputs,
  ...
}:

{
  # macOS system configuration. This file is imported only by the Darwin host
  # config (flake.nix). NixOS hosts import hosts/nixos/common.nix instead, and
  # get their shared tools from hosts/nixos/home.nix.
  environment.systemPackages = with pkgs; [
    bat
    curl
    eza
    fastfetch
    fd
    git
    htop
    jq
    # Shadows /usr/bin/ssh: /run/current-system/sw/bin precedes /usr/bin in
    # PATH, so this client wins for git, rsync, and anything else that looks
    # ssh up by name. Auth still goes through the 1Password agent set in
    # IdentityAgent, so the Apple-only UseKeychain directive in ~/.ssh/config
    # is inert either way. Only absolute-path callers of /usr/bin/ssh keep
    # Apple's 10.6p1 build.
    openssh
    oxfmt
    pkg-config
    ripgrep
    rtk
    starship
    tmux
    vim
    wget
    whois
    zellij
    zsh
    # pin management. Taken from the flake's tack pin, not nixpkgs, so the CLI
    # matches the resolver that wrote .tack/pins.lock.json.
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

  # Nix configuration
  # Disable for Determinate Nix on macOS, enable for standard Nix/NixOS
  nix.enable = false; # Override this in NixOS hosts

  # Allow unfree packages (VS Code, etc.)
  nixpkgs.config.allowUnfree = true;

  # nix-darwin builds /etc/ssl/certs/ca-certificates.crt from a blacklisted
  # cacert bundle and exports it as NIX_SSL_CERT_FILE, which nixpkgs' OpenSSL
  # honors. That is the bundle nix-built curl/git/openssl use, not macOS's
  # /etc/ssl/cert.pem.
  #
  # Why: eMudhra's eight intermediate CA private keys were compromised
  # (reported 2026-10-17). The affected intermediates chain to these roots.
  # Blacklisting the roots blocks those chains on clients that do not process
  # revocation data. https://emudhra.we-have-a-problem.com/
  #
  # The eMudhra roots are gone from certdata as of NSS 3.131.1, so naming them
  # here fails the build: buildcatrust rejects a blocklist entry that matches
  # no certificate. nix-darwin gates its own eMudhra entries on that version.
  security.pki.caCertificateBlacklist = [
    "Comodo AAA Services root"
  ];

  # nix-darwin's generated HTML manual currently lags nixos-render-docs.
  # Keep manpages, skip the fragile HTML manual/darwin-help package.
  documentation.doc.enable = false;

  # The bundled uninstaller builds its own default darwin system, including
  # the same broken HTML manual. Prefer `nix run nix-darwin#darwin-uninstaller`
  # if this machine ever needs uninstalling.
  system.tools.darwin-uninstaller.enable = false;

  # Shell integration
  programs.zsh.enable = true;
  # Note: User's default shell is managed by home-manager (see home/zsh.nix)

  # Minimal user definition for nix-darwin (home-manager's nix-darwin integration needs this)
  # Only define on Darwin - NixOS hosts should define users in their host config
  users.users.matt = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
    uid = 501; # Standard first user UID on macOS - override in host config if different
  };

  # Automatic garbage collection (Darwin only, manual launchd daemon since nix.enable = false)
  # Based on nix-darwin's nix-gc module but without the nix.enable requirement
  launchd.daemons.nix-gc = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
    script = ''
      exec ${pkgs.nix}/bin/nix-collect-garbage --delete-older-than 30d
    '';
    serviceConfig = {
      StartCalendarInterval = [
        {
          Weekday = 0; # Sunday
          Hour = 3;
          Minute = 15;
        }
      ];
      RunAtLoad = false;
    };
  };
}
