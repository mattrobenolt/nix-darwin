{
  pkgs,
  lib,
  inputs,
  mattware,
  ...
}:

let
  z53 = inputs.z53.packages.${pkgs.stdenv.hostPlatform.system}.default;
  # Prebuilt omlx bundle from the mattware flake, same evaluation its CI and
  # consumers use. The package carries the upstream Python runtime and Metal
  # kernels, so no local build toolchain is involved.
  omlx = inputs.mattware.packages.${pkgs.stdenv.hostPlatform.system}.omlx;
  nixSettings = import ../../common/nix-settings.nix;
  piWrapper = pkgs.writeShellScriptBin "pi" ''
    set -euo pipefail

    PI_HOME="$HOME/.pi/agent"
    PI_BIN="$PI_HOME/node_modules/.bin/pi"

    if [ ! -x "$PI_BIN" ]; then
      echo "pi is not installed in $PI_HOME" >&2
      echo "Run: cd $PI_HOME && pnpm install" >&2
      exit 1
    fi

    exec "$PI_BIN" "$@"
  '';

  # mosh bundles nixpkgs' vanilla OpenSSH to bootstrap the session, which
  # rejects Apple's UseKeychain option in ~/.ssh/config. Route through the
  # system /usr/bin/ssh instead — it understands the macOS keychain opts and
  # the 1Password IdentityAgent. The user can still pass --ssh= to override.
  moshWrapper = pkgs.writeShellScriptBin "mosh" ''
    exec ${pkgs.mosh}/bin/mosh --ssh=/usr/bin/ssh "$@"
  '';
in

{
  # Work MacBook Pro specific configuration

  imports = [
    inputs.z53.darwinModules.default
    ./disable-bloat.nix
  ];

  services.z53 = {
    enable = true;
    config = builtins.readFile ./files/z53.zon;
  };

  # Tailscale daemon. State stays in /Library/Tailscale, so the node keeps
  # its identity and 100.x address when the Homebrew service goes away.
  services.tailscale.enable = true;

  # 1Password GUI - installs to /Applications
  # programs._1password-gui.enable = true;

  # Package overrides
  nixpkgs.overlays = [
    # Use custom packaging from personal nixpkgs fork (matt_go, zlint, etc.)
    mattware.overlays.default
  ];

  environment.systemPackages = with pkgs; [
    _1password-cli
    age
    asciinema
    ast-grep
    atuin
    awscli2
    btop
    bun
    clang
    deadnix
    dust
    entr
    exiftool
    fzf
    gh
    glow
    gnutar
    go-bin_1_26
    google-cloud-sdk
    graphviz
    hexyl
    hwatch
    hyperfine
    jinja2-cli
    just
    kustomize
    lazygit
    less
    luarocks
    mariadb.client
    moshWrapper
    mtr
    nghttp2
    nixd
    nixfmt
    nixfmt-tree
    nodejs
    piWrapper
    pinact
    postgresql_18
    procs
    pstree
    python3
    rustup
    scc
    sentry-cli
    shellcheck
    socat
    statix
    swift
    swift-format
    timg
    uv
    watch
    watchexec
    weechat
    wrk
    yazi
    yj
    yq
    z53
    zig_0_17
    zls_0_17
    zoxide
  ];

  # Homebrew integration (macOS GUI apps)
  homebrew = {
    enable = true;

    onActivation = {
      autoUpdate = true;
      upgrade = true;
      cleanup = "zap";
      extraEnv.HOMEBREW_NO_ASK = "1";
    };

    # Work-specific taps
    taps = [
      {
        name = "mattrobenolt/stuff";
        trusted = true;
      }
      {
        name = "sst/tap";
        trusted = true;
      }
      {
        name = "abue-ammar/tinycast";
        trusted = true;
      }
      {
        name = "steipete/tap";
        trusted = true;
      }
    ];

    brews = [
      "mole"
      "steipete/tap/imsg"
      "tracy"
    ];

    casks = [
      "1password"
      "appify"
      "affinity"
      "audacity"
      "chatgpt"
      "claude"
      "discord"
      "helium-browser"
      "imageoptim"
      "inbox"
      "istat-menus"
      "ladybird"
      "linear"
      "macshot"
      "notion"
      "obsidian"
      "orbstack"
      "plexamp"
      "proton-pass"
      "scroll-reverser"
      "session-manager-plugin"
      "slack"
      "telegram-desktop"
      "tinycast@beta"
      "todoist-app"
      "utm"
      "canon-eos-utility"
    ];
  };

  # Fonts
  fonts.packages = with pkgs; [
    hack-font
    inter
    nerd-fonts.hack
    nerd-fonts.jetbrains-mono
    nerd-fonts.symbols-only
  ];

  # System configuration
  system = {
    # Set the primary user for user-specific options like Homebrew
    primaryUser = "matt";

    # System metadata
    stateVersion = 6;

    # macOS System Settings
    defaults = {
      dock = {
        autohide = true;
        orientation = "bottom";
        show-recents = false;
        tilesize = 67;
        # Behavior improvements
        mru-spaces = false; # Keep Spaces in their configured order
        show-process-indicators = true; # Show dots under running apps
        minimize-to-application = false; # Minimize into app icon
        # Animation disabling
        autohide-delay = 0.0; # No delay before dock appears
        autohide-time-modifier = 0.0; # Instant dock show/hide
        expose-animation-duration = 0.0; # Instant mission control
        launchanim = true; # Disable app launch bouncing
        mineffect = "genie"; # Faster minimize effect
      };

      finder = {
        AppleShowAllExtensions = true;
        ShowPathbar = true;
        ShowStatusBar = false;
        FXPreferredViewStyle = "clmv"; # Column view
        # Behavior improvements
        FXEnableExtensionChangeWarning = false; # No warning when changing extensions
        FXDefaultSearchScope = "SCcf";
        QuitMenuItem = true;
        _FXShowPosixPathInTitle = true; # Show full path in title
      };

      NSGlobalDomain = {
        AppleInterfaceStyle = "Dark";
        AppleShowAllExtensions = true;
        InitialKeyRepeat = 15;
        KeyRepeat = 1;
        # Behavior improvements
        ApplePressAndHoldEnabled = false; # Enable key repeat instead of accent menu
        NSNavPanelExpandedStateForSaveMode = true; # Expanded save panel by default
        "com.apple.swipescrolldirection" = true; # Natural scrolling
        # Animation disabling
        NSAutomaticWindowAnimationsEnabled = false; # Disable window animations
        NSScrollAnimationEnabled = false; # Disable smooth scrolling animations
        NSUseAnimatedFocusRing = false; # Disable focus ring animation
        NSWindowResizeTime = 0.001; # Instant window resize
        NSDocumentSaveNewDocumentsToCloud = false;
        AppleICUForce24HourTime = true;
      };

      menuExtraClock = {
        Show24Hour = true;
        IsAnalog = true;
      };

      controlcenter = {
        NowPlaying = false;
      };

      trackpad = {
        Clicking = false; # Tap to click disabled
        TrackpadRightClick = true;
        TrackpadThreeFingerDrag = false;
      };

      # Spaces configuration
      spaces.spans-displays = false; # Displays have separate spaces

      # Login window
      loginwindow = {
        GuestEnabled = false; # Disable guest account
        DisableConsoleAccess = true; # Disable console login
      };

      # Accessibility (also disables animations system-wide)
      universalaccess = {
        reduceMotion = false; # Reduce motion system-wide
        reduceTransparency = true; # Reduce transparency effects
      };

      # Custom user preferences (for settings not directly exposed)
      CustomUserPreferences = {
        "com.apple.finder" = {
          DisableAllAnimations = true; # Disable all Finder animations
        };
        NSGlobalDomain = {
          AppleAccentColor = 6; # Pink
          AppleHighlightColor = "1.000000 0.749020 0.823529 Pink"; # Pink selection color
        };
      };

      WindowManager = {
        GloballyEnabled = false;
        EnableTiledWindowMargins = false;
        StandardHideWidgets = true;
        EnableStandardClickToShowDesktop = false;
      };

      LaunchServices.LSQuarantine = false;
    }; # end system.defaults
  }; # end system

  # Networking configuration
  networking = {
    computerName = "Matt's MacBook Pro";
    hostName = "Matts-MacBook-Pro";
    localHostName = "Matts-MacBook-Pro";
    knownNetworkServices = [ "Wi-Fi" ];
    wakeOnLan.enable = false;

    # Keep DNS on the local resolver.
    dns = [ "127.0.0.1" ];

    # DNS search domains (Tailscale MagicDNS + mDNS)
    search = [
      "tail45c3.ts.net"
      "local"
    ];
  };

  # Environment configuration
  environment.etc = {
    # sshd reads this through the AuthorizedKeysCommand drop-in nix-darwin
    # installs (101-authorized-keys.conf). Same daily key as the desktop box.
    "ssh/nix_authorized_keys.d/matt".text = builtins.readFile (
      builtins.fetchurl {
        url = "https://mattrobenolt.com/id_ed25519.pub";
        sha256 = "sha256-seWKBEqvkd+YNtWUJjLkuR69SNDQ+3H1JayfbzTrB2M=";
      }
    );

    # Nix daemon custom configuration
    "nix/nix.custom.conf".text = ''
      download-buffer-size = ${nixSettings.downloadBufferSize}
      extra-trusted-substituters = ${lib.concatStringsSep " " nixSettings.substituters}
      extra-trusted-public-keys = ${lib.concatStringsSep " " nixSettings.trustedPublicKeys}
      trusted-users = ${lib.concatStringsSep " " nixSettings.trustedUsers}
    '';

    # NOTE: do not manage /etc/pam.d/sudo here. The macOS 26.6.2 update blocks
    # nix-darwin activation from writing inside /etc/pam.d (ln -s fails with
    # EPERM, set -e aborts the whole activation, and nothing downstream —
    # launchd plists included — gets applied). Apple's stock stack plus the
    # empty sudo_local this flake generates (security.pam.services.sudo_local
    # is unset below) is the supported state: password auth only, no
    # biometric modules. Restore Touch ID / Watch by re-enabling the pam
    # services config, never by writing /etc/pam.d from Nix.
  };

  # LaunchD services
  launchd = {
    # Apple's Remote Login job is socket-activated and resolves its port
    # through /etc/services ("ssh" => 22), so sshd_config cannot move it.
    # Run a separate sshd under launchd instead; it still reads the system
    # sshd_config, so host keys, PAM, and authorized keys are unchanged.
    daemons = {
      sshd-2222.serviceConfig = {
        Label = "org.nixos.sshd-2222";
        ProgramArguments = [
          "/usr/sbin/sshd"
          "-D"
          "-p"
          "2222"
        ];
        RunAtLoad = true;
        KeepAlive = true;
        StandardErrorPath = "/var/log/sshd-2222.log";
      };

      # The nix-darwin tailscale module sets RunAtLoad only; keep the daemon
      # alive the way the Homebrew service did.
      tailscaled.serviceConfig.KeepAlive = true;

      # Raise the Metal wired-memory ceiling to 58.9GB (oMLX's static limit on
      # this 64GB machine). The sysctl resets on every reboot, so a one-shot
      # daemon reapplies it at boot. 0 is the macOS default.
      iogpu-wired-limit.serviceConfig = {
        Label = "org.nixos.iogpu-wired-limit";
        ProgramArguments = [
          "/usr/sbin/sysctl"
          "-w"
          "iogpu.wired_limit_mb=60293"
        ];
        RunAtLoad = true;
      };

      # Keep DNS on 127.0.0.1 when DHCP or Tailscale changes network settings.
      # z53 already forwards ts.net. queries to Tailscale.
      enforce-dns = {
        script = ''
          if /usr/sbin/networksetup -getinfo "Wi-Fi" &>/dev/null 2>&1; then
            /usr/sbin/networksetup -setdnsservers "Wi-Fi" 127.0.0.1 2>/dev/null || true
          fi
          # Keep Tailscale from re-injecting its MagicDNS resolver.
          ${pkgs.tailscale}/bin/tailscale set --accept-dns=false 2>/dev/null || true
        '';
        serviceConfig = {
          RunAtLoad = true;
          StartInterval = 3600; # Check every hour
        };
      };
    };

    user.agents = {
      # oMLX local LLM server. Was a Homebrew formula and brew service: the
      # formula's keg venv and compile-time kernel options broke on every
      # upgrade. The nix package unpacks the release DMG, which ships the
      # kernels and xgrammar prebuilt, and launchd owns the server directly.
      omlx = {
        serviceConfig = {
          Label = "com.mattrobenolt.omlx";
          ProgramArguments = [
            "${omlx}/bin/omlx"
            "serve"
          ];
          EnvironmentVariables = {
            OMLX_SUPERVISED = "launchd";
            PATH = "/opt/homebrew/bin:/opt/homebrew/sbin:/usr/bin:/bin:/usr/sbin:/sbin";
          };
          WorkingDirectory = "/Users/matt";
          RunAtLoad = true;
          KeepAlive = true;
          ProcessType = "Interactive";
          StandardOutPath = "/Users/matt/Library/Logs/omlx.log";
          StandardErrorPath = "/Users/matt/Library/Logs/omlx.log";
        };
      };

      # Configure Scroll Reverser to launch and reverse mouse only
      configure-scroll-reverser = {
        script = ''
          # Set Scroll Reverser preferences
          /usr/bin/defaults write com.pilotmoon.scroll-reverser ReverseScrolling -bool true
          /usr/bin/defaults write com.pilotmoon.scroll-reverser ReverseMouseScrolling -bool true
          /usr/bin/defaults write com.pilotmoon.scroll-reverser ReverseTrackpad -bool false
          /usr/bin/defaults write com.pilotmoon.scroll-reverser ReverseTablet -bool false
          /usr/bin/defaults write com.pilotmoon.scroll-reverser StartAtLogin -bool true

          # Launch Scroll Reverser if not already running
          if ! pgrep -x "Scroll Reverser" > /dev/null; then
            open -a "Scroll Reverser"
          fi
        '';
        serviceConfig = {
          RunAtLoad = true;
          ProcessType = "Interactive";
        };
      };

      # Set wallpaper to solid color on login
      set-wallpaper = {
        script = ''
          ${pkgs.swift}/bin/swift - <<'SWIFT'
          import Cocoa
          import AppKit

          extension NSColor {
              convenience init(hex: String) {
                  let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
                  var int: UInt64 = 0
                  Scanner(string: hex).scanHexInt64(&int)
                  let r = CGFloat((int >> 16) & 0xFF) / 255.0
                  let g = CGFloat((int >> 8) & 0xFF) / 255.0
                  let b = CGFloat(int & 0xFF) / 255.0
                  self.init(red: r, green: g, blue: b, alpha: 1.0)
              }
          }

          let transparentImage = URL(fileURLWithPath: "/System/Library/PreferencePanes/DesktopScreenEffectsPref.prefPane/Contents/Resources/DesktopPictures.prefPane/Contents/Resources/Transparent.tiff")
          let color = NSColor(hex: "191A24")
          let options: [NSWorkspace.DesktopImageOptionKey: Any] = [.fillColor: color]

          for screen in NSScreen.screens {
              try? NSWorkspace.shared.setDesktopImageURL(transparentImage, for: screen, options: options)
          }
          SWIFT
        '';
        serviceConfig = {
          RunAtLoad = true;
          ProcessType = "Interactive";
        };
      };

      pi-memory-curate = {
        serviceConfig =
          let
            pi = piWrapper;
            qmdVersion = "2.0.1";
            qmd = pkgs.writeShellScriptBin "qmd" ''
              QMD_DIR="''${XDG_DATA_HOME:-$HOME/.local/share}/qmd/${qmdVersion}"
              if [ ! -d "$QMD_DIR/node_modules" ]; then
                mkdir -p "$QMD_DIR"
                (cd "$QMD_DIR" && ${pkgs.bun}/bin/bun add --trust @tobilu/qmd@${qmdVersion})
              fi
              exec "$QMD_DIR/node_modules/.bin/qmd" "$@"
            '';
          in
          {
            Label = "com.mattrobenolt.pi-memory-curate";
            ProgramArguments = [
              "${pkgs.nushell}/bin/nu"
              "/Users/matt/.pi/agent/skills/curate-memory/run.sh"
            ];
            EnvironmentVariables = {
              HOME = "/Users/matt";
              PATH = "${pi}/bin:${qmd}/bin:${pkgs.nushell}/bin:${pkgs.bun}/bin:${pkgs.nodejs}/bin:/usr/bin:/bin";
            };
            # Run hourly — script decides whether to actually curate based on activity
            StartInterval = 3600;
            StandardOutPath = "/Users/matt/.pi/agent/memory/curation.log";
            StandardErrorPath = "/Users/matt/.pi/agent/memory/curation.log";
            # launchd defaults to cwd=/ and pi's find/ls tools default to cwd —
            # without this, the curation agent walks the whole disk (TCC prompts).
            WorkingDirectory = "/Users/matt/.pi/agent";
            RunAtLoad = false;
          };
      };

      # Syncthing, moved off the homebrew formula. State and config live in
      # ~/Library/Application Support/Syncthing (macOS default for any build),
      # so the device ID and folders carry over untouched. Nice mirrors
      # launchpad's syncthing unit (hosts/nixos/launchpad); LowPriorityIO is
      # the ionice analog.
      syncthing = {
        serviceConfig = {
          Label = "com.mattrobenolt.syncthing";
          ProgramArguments = [
            "${pkgs.syncthing}/bin/syncthing"
            "--no-browser"
            "--no-restart"
          ];
          RunAtLoad = true;
          KeepAlive = true;
          Nice = 10;
          LowPriorityIO = true;
          StandardOutPath = "/Users/matt/Library/Logs/syncthing.log";
          StandardErrorPath = "/Users/matt/Library/Logs/syncthing.log";
        };
      };
    }; # user.agents
  };

  # Restart services after configuration changes
  system.activationScripts.postActivation.text = ''
    echo "Restarting nix daemon..."
    /bin/launchctl kickstart -k system/systems.determinate.nix-daemon 2>/dev/null || true

    echo "Raising Metal wired-memory limit..."
    /usr/sbin/sysctl -w iogpu.wired_limit_mb=60293 >/dev/null 2>&1 || true

    echo "Clearing icon cache..."
    /usr/bin/find /private/var/folders/ -name com.apple.dock.iconcache -exec rm -f {} \; 2>/dev/null || true

    # The tinycast@beta cask re-adds the quarantine attribute on every cask
    # upgrade. Gatekeeper's per-launch notarization check for this app fails
    # on this host, and the exec is killed with SIGKILL ("Apple could not
    # verify"). The signature is valid, so drop the attribute.
    echo "Clearing Tinycast Beta quarantine..."
    /usr/bin/xattr -dr com.apple.quarantine "/Applications/Tinycast Beta.app" 2>/dev/null || true
  '';

  # Security configuration
  # NOTE: /etc/pam.d/sudo stays Apple's stock file (macOS 26.6 TCC blocks
  # activation from writing there — see the environment.etc note). The
  # /etc/pam.d/sudo_local symlink predates the protection and its target
  # path never changes, so activation only swaps /etc/static underneath it
  # and never writes inside /etc/pam.d. Re-enable biometric auth one module
  # at a time: pam_tid is Apple's own module and goes first. reattach and
  # watchid follow only after sudo proves stable across a few days, because
  # a hung auth chain means another Recovery trip to remove the symlink.
  security.pam.services.sudo_local = {
    touchIdAuth = true;
    watchIdAuth = true;
    reattach = true;
  };
  security.sudo.extraConfig = ''
    Defaults timestamp_timeout=86400
    Defaults timestamp_type=tty
  '';

  # Platform
  nixpkgs.hostPlatform = "aarch64-darwin";
}
