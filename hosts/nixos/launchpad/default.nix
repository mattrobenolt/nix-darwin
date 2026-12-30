{
  pkgs,
  lib,
  config,
  ...
}:

let
  nixSettings = import ../../../common/nix-settings.nix;
  sshKeys = import ../../../common/ssh-keys.nix { inherit lib; };

  # Login key: RSA-4096, generated in 1Password. See common/ssh-keys.nix.
  mattRsaKey = sshKeys.mattRsa4096WithComment;

  # The Ed25519 key is still in play, just not here: it is the EC2 keypair
  # (infra/launchpad/terraform.tfvars), so a fresh AMI birth injects it for
  # root at boot. That is not controlled by this file, so root keeps
  # accepting it even with the Nix-side list below on RSA only.

  # iotop-c is maintained, but its executable includes the -c suffix.
  iotop = pkgs.writeShellScriptBin "iotop" ''
    exec ${pkgs.iotop-c}/bin/iotop-c "$@"
  '';
in
{
  imports = [
    ../common.nix
    ./hardware.nix
  ];

  # The data volume. The root ext4 volume holds the OS and /var only.
  # /nix is in pathsNeededForBoot, so the initrd mounts it before
  # activation; the other two are mounted by local-fs.
  fileSystems = {
    "/nix" = {
      device = "/dev/disk/by-label/launchpad-data";
      fsType = "btrfs";
      options = [
        "subvol=nix"
        "compress=zstd:1"
        "noatime"
      ];
      neededForBoot = true;
    };
    "/Users/matt" = {
      device = "/dev/disk/by-label/launchpad-data";
      fsType = "btrfs";
      options = [
        "subvol=home"
        "compress=zstd:1"
        "noatime"
      ];
      neededForBoot = true;
    };
    "/tmp" = {
      device = "/dev/disk/by-label/launchpad-data";
      fsType = "btrfs";
      options = [
        "subvol=tmp"
        "compress=zstd:1"
        "noatime"
      ];
      neededForBoot = true;
    };
  };

  time.timeZone = "America/Los_Angeles";
  system.stateVersion = "26.05";

  # Agents treat /tmp as a scratch space (nix-shell, zig, bun, node-gyp) and
  # ~100G accumulated before anyone noticed. EBS persists across stop/start,
  # so nothing ever cleaned it. Wipe /tmp at every boot.
  boot = {
    tmp.cleanOnBoot = true;
    kernelPackages = pkgs.linuxPackages_latest;
    kernel.sysctl."kernel.task_delayacct" = 1;
    # Let unprivileged profilers sample user processes on the box.
    kernel.sysctl."kernel.perf_event_paranoid" = 1;
    # Match the GC posture below: only current + previous is kept, so
    # there's no point offering 5 boot entries that point to collected
    # store paths.
    loader.grub.configurationLimit = 2;
    # amazon-image.nix sets 1s without mkDefault. Give the serial console a
    # window to pick the previous generation during storage changes.
    loader.timeout = lib.mkForce 10;
  };

  networking = {
    hostName = "launchpad";
    # The VPC has no IPv6 CIDR. z53 also returns empty AAAA answers.
    enableIPv6 = false;
    # z53 forwards to the VPC resolver. Keep DHCP from bypassing it.
    nameservers = [ "127.0.0.1" ];
    dhcpcd.extraConfig = "nohook resolv.conf";
    # Tailnet MagicDNS search domain (tailscale runs with
    # --accept-dns=false, so it does not manage this for us). The ts.net.
    # zone in z53 does the actual resolution.
    search = [ "tail45c3.ts.net" ];
  };

  services = {
    z53 = {
      enable = true;
      config = builtins.readFile ./files/z53.zon;
    };
    # z53 owns port 53.
    resolved.enable = false;

    syncthing = {
      enable = true;
      # Run as matt: synced files land owned by the same user the agents
      # run as. State lives in /var/lib/syncthing (module default).
      user = "matt";
      group = "users";
      # Pinned device identity, decrypted by agenix from the repo at
      # activation. Rebirths keep the same syncthing device ID — no
      # re-pairing. Recipients in secrets/secrets.nix.
      key = config.age.secrets.syncthing-key.path;
      cert = config.age.secrets.syncthing-cert.path;
      # Opens the NixOS firewall for 22000 tcp/udp; the SG allows it from
      # anywhere. Within syncthing's security model. The GUI stays on
      # 127.0.0.1:8384 — reach it with ssh -L 8384:localhost:8384.
      openDefaultPorts = true;

      settings = {
        devices."Matts-MBP" = {
          id = "2PAUDHA-72WFQLX-B6DJG63-VQXOUKE-FJJ345J-APVEJRI-VRG6VVM-F4CQ2Q2";
          # Remote link over a home upload; everything bulky is text. LZ4
          # is cheap on both ends.
          compression = "always";
        };
        # The NAS on the home LAN (reaches us via the EIP). Only shares
        # the code folder — pi-agent stays Mac<->box.
        devices.diskstation = {
          id = "A7WIK2G-FOFTUBX-DQPOHTW-VP2CCSG-6HMRSWU-DDF26HB-X2VL5OH-QXMBBQG";
          # Remote link over a home upload; everything bulky is text. LZ4
          # is cheap on both ends.
          compression = "always";
        };
        folders."pi-agent" = {
          # ~/.pi/agent, scoped per docs/ec2-agent-box.md. Ignore patterns:
          # files/stignore-pi-agent, symlinked into place on both sides.
          # Same absolute path as the Mac — that's the point of the
          # /Users/matt home.
          path = "/Users/matt/.pi/agent";
          devices = [ "Matts-MBP" ];
          # Sync permission bits so auth.json keeps 0600.
          ignorePerms = false;
          # pi appends to the session .jsonl files continuously, and every
          # appended block makes syncthing rewrite the whole grown file on
          # the other host. Batch a continuously changing file for 5 min
          # before scanning it (default is 60 s). Edits that stop, like
          # auth.json and settings.json, still sync after the 10 s quiet
          # window of fsWatcherDelayS. Match these on the Mac's config.xml.
          fsWatcherTimeoutS = 300;
          # Wait for incoming updates to settle before pulling.
          pullerDelayS = 10;
          # One hashing routine (default is half the cores) and a small
          # write fan-out, so scans do not light up every core.
          hashers = 1;
          maxConcurrentWrites = 4;
        };

        folders."bjkky-xjf6r" = {
          # The existing ~/code share (id is fixed by the mesh, do not
          # rename). ~/code/.stignore is a one-line include of the synced
          # .stignore-shared on every node.
          path = "/Users/matt/code";
          label = "code";
          devices = [
            "Matts-MBP"
            "diskstation"
          ];
          # Match the Mac's folder: sync permission bits. Builds run from
          # this tree; scripts need their +x.
          ignorePerms = false;
        };
      };
    };
  };

  # The agenix identity. Setting this replaces the module default, which
  # is the SSH host keys; age 1.4 dropped SSH recipients, so those cannot
  # decrypt anything anyway. An older generation keeps its own embedded
  # list, so booting back into one still works. scripts/launchpad-bootstrap
  # installs this file from the launchpad vault on rebirth.
  age.identityPaths = [ "/etc/age/pq-identity.txt" ];

  age.secrets = {
    syncthing-key = {
      file = ../../../secrets/syncthing-key.pem.age;
      owner = "matt";
      group = "users";
      mode = "0400";
    };
    syncthing-cert = {
      file = ../../../secrets/syncthing-cert.pem.age;
      owner = "matt";
      group = "users";
      mode = "0444";
    };
    # The box's user SSH keypair (git push + signing identity). Decrypted
    # straight into place; the pub half is not secret and ships as text.
    # RSA-4096: Ed25519 was fine here in practice, but keeping one identity
    # tier across the fleet is worth more than the bytes.
    launchpad-id-rsa4096 = {
      file = ../../../secrets/launchpad-id-rsa4096.age;
      path = "/Users/matt/.ssh/id_rsa";
      owner = "matt";
      group = "users";
      mode = "0600";
      symlink = false;
    };
    # GitHub token for private flake inputs, as a nix config fragment
    # (`access-tokens = github.com=<token>`). Included from /etc/nix/nix.conf
    # by nix.extraOptions below. Devshell evals run as matt on this box, so
    # 0400 owned by matt is enough; root reads it through the same path.
    github-access-token = {
      file = ../../../secrets/github-access-token.age;
      path = "/etc/nix/access-tokens.conf";
      owner = "matt";
      group = "users";
      mode = "0400";
    };
    # Cloudflare Tunnel token for the rex-launchpad tunnel. Read by the
    # cloudflared unit through LoadCredential, so 0400 root is enough.
    cloudflared-rex = {
      file = ../../../secrets/cloudflared-rex.age;
      mode = "0400";
    };
  };

  # Tailscale daemon. Node state lives on the root EBS volume, so ordinary
  # stop/start keeps the same identity and 100.x address. A rebirth (fresh
  # disk) starts logged out: `tailscale up` once over SSM, then it's back.
  # Deliberately no pinned state in agenix — restoring a stale copy on every
  # boot is how the box got logged out of its own tailnet on 2026-10-24.
  services.tailscale = {
    enable = true;
    openFirewall = true;
    # z53 already forwards ts.net. queries to Tailscale.
    # Keep tailscaled from replacing the local resolver.
    extraUpFlags = [ "--accept-dns=false" ];
  };

  # Rex login server. Sessions run as the caller's own account, not the
  # shared `rex` account, so agents keep matt's home, keys, and permissions.
  # Tailscale Serve gives the client an identity over HTTPS; the account
  # policy maps that identity to matt.
  services.rex = {
    # The module defaults to the flake's package, which follows this flake's
    # nixpkgs. That pins the interpreter and the PAM rpath to the same glibc
    # and pam the system uses, so no local override is needed.
    loginServer = {
      enable = true;
      # `anonymous` is the Cloudflare Tunnel listener below. Rex cannot identify
      # callers that arrive through the tunnel, so that path is gated at
      # Cloudflare's edge (WARP enrollment plus the Access policy) instead of by
      # Rex. The address is the box's own VPC IP, never the public one.
      accounts.matt.principals = [
        "tailscale:matt@planetscale.com"
        "anonymous"
      ];
      tailscaleServe.enable = true;
      extraListen = [ "10.42.1.49:7297" ];
      allowAnonymous = true;
    };
  };

  systemd = {
    services = {
      # /tmp gets a qgroup cap because agents treat it as scratch and nothing
      # reclaims it. Home does not: it shares the pool with /nix, and a second
      # ceiling below the pool size turns a full disk into EDQUOT while df still
      # reports free space. The pool bounds home.
      #
      # Limits are physical after compression (btrfs -c is the default), so 40g of
      # quota holds roughly 100G of logical data at zstd:1. Limits persist on the
      # filesystem, so this oneshot states the intent on every boot: it clears any
      # leftover cap on home and reapplies the /tmp one.
      launchpad-quotas = {
        description = "Apply btrfs qgroup limits";
        wantedBy = [ "multi-user.target" ];
        after = [ "local-fs.target" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
        };
        script = ''
          ${pkgs.btrfs-progs}/bin/btrfs qgroup limit none /Users/matt
          ${pkgs.btrfs-progs}/bin/btrfs qgroup limit 40g /tmp
        '';
      };

      # .direnv/ dirs are pure cache, but the symlinks inside them
      # (flake-profile-*, flake-inputs/, nix-profile-*) are registered gcroots
      # pinning each project's devshell closure in the store — and gcroots never
      # age out, so nix.gc below reclaims none of it. Agents abandon worktrees
      # without deleting them, so the pins accumulate. nix-direnv touch(1)s those
      # symlinks on every cache hit, so the newest symlink mtime tracks last
      # actual use. Prune .direnv dirs idle past the cutoff: that dangles the
      # gcroots, the next daily nix-gc reclaims the closures, and the next
      # direnv entry in that project rebuilds from scratch.
      direnv-prune = {
        description = "Prune idle .direnv dirs (drops their devshell gcroots)";
        serviceConfig = {
          Type = "oneshot";
          User = "matt";
        };
        script = ''
          set -euo pipefail
          # users.users.matt.home (unconventional on purpose; see below)
          home="/Users/matt"
          idle=$((14 * 24 * 60 * 60))
          now=$(${pkgs.coreutils}/bin/date +%s)
          cutoff=$((now - idle))

          # --no-ignore: .direnv is gitignored in every repo. --hidden: it is
          # dot-prefixed. The excludes only save walk time: dependency, build,
          # and container trees can never hold a .direnv.
          while IFS= read -r d; do
            newest=0
            for link in "$d"/flake-profile-* "$d"/flake-inputs/* "$d"/nix-profile-* "$d"/flake-tmp-profile.*; do
              [[ -L "$link" ]] || continue
              m=$(${pkgs.coreutils}/bin/stat -c %Y "$link")
              if ((m > newest)); then
                newest=$m
              fi
            done
            # newest=0 means no nix gcroots (e.g. a layout-python-only dir):
            # nothing is pinned, so leave it alone.
            if ((newest > 0 && newest < cutoff)); then
              age=$(((now - newest) / 86400))
              echo "pruned $d (gcroots last refreshed $age days ago)"
              ${pkgs.coreutils}/bin/rm -rf "$d"
            fi
          done < <(${pkgs.fd}/bin/fd --hidden --no-ignore --exclude .git --exclude node_modules --exclude target --exclude containers '^\.direnv$' "$home")
        '';
      };

      # Cloudflare Tunnel for the iPhone path to Rex. Outbound only: the
      # connector dials Cloudflare's edge, so the security group stays
      # egress-only and no port is published. The account-level CIDR route
      # (10.42.1.49/32) and the WARP device profile live in the cloudflare
      # repo; this half only needs the token. Traffic that arrives lands on
      # 10.42.1.49:7297, the anonymous listener under services.rex.
      cloudflared-rex = {
        description = "Cloudflare Tunnel for Rex (launchpad)";
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];
        wantedBy = [ "multi-user.target" ];
        serviceConfig = {
          LoadCredential = [ "tunnel-token:${config.age.secrets.cloudflared-rex.path}" ];
          ExecStart = "${pkgs.cloudflared}/bin/cloudflared --no-autoupdate tunnel run --token-file %d/tunnel-token";
          Restart = "on-failure";
          RestartSec = 5;
          DynamicUser = true;
        };
      };

      # Syncthing is the background tenant on this box: agents, qmd, and
      # shells win CPU under contention. Nice only — no IOSchedulingClass,
      # EBS/nvme runs mq-deadline/none and ignores ioprio classes. Merges
      # onto the services.syncthing module's unit.
      syncthing.serviceConfig.Nice = 10;

      # qmd MCP daemon (memory search backend for pi). On the Mac this is
      # started lazily by the hourly curation script; here the service manager
      # owns it. Foreground mode — no --daemon flag, systemd supervises.
      # Localhost only (8181); no SG/firewall exposure. State and models live
      # in matt's ~/.cache/qmd (box-local, deliberately unsynced).
      # pkgs.qmd carries its llama.cpp backend (built at package time in
      # mattware's qmd) — no runtime builds, no wrappers.
      qmd = {
        description = "qmd MCP daemon (pi memory search)";
        after = [ "network.target" ];
        wantedBy = [ "multi-user.target" ];
        serviceConfig = {
          Type = "simple";
          User = "matt";
          Group = "users";
          ExecStart = "${pkgs.qmd}/bin/qmd mcp --http";
          Restart = "on-failure";
          RestartSec = 5;
        };
      };

      # Keep the box's search index fresh as syncthing lands new memory.
      # Incremental; reads synced memory/, writes only the box-local index.
      qmd-embed = {
        description = "qmd incremental re-index";
        serviceConfig = {
          Type = "oneshot";
          User = "matt";
          Group = "users";
          ExecStart = "${pkgs.qmd}/bin/qmd embed";
        };
      };

      # Memory curation. The single writer for the synced memory/ dir (moved
      # off the Mac's launchd job, 2026-12-24). The wrapper gates on elapsed
      # time/new sessions, so hourly ticks mostly skip.
      curate-memory = {
        description = "Curate pi memory files";
        after = [
          "network-online.target"
          "qmd.service"
        ];
        wants = [ "qmd.service" ];
        path = [
          pkgs.nushell
          pkgs.curl
          pkgs.coreutils
          pkgs.git
          # pi's bash tool spawns `sh`; without bash on PATH it fails ENOENT.
          pkgs.bash
          # Home-manager profile dir: makeBinPath appends /bin, yielding
          # /etc/profiles/per-user/matt/bin (pi, qmd).
          "/etc/profiles/per-user/matt"
        ];
        environment = {
          HOME = "/Users/matt";
        };
        serviceConfig = {
          Type = "oneshot";
          User = "matt";
          Group = "users";
          WorkingDirectory = "/Users/matt/.pi/agent";
          ExecStart = "${pkgs.nushell}/bin/nu /Users/matt/.pi/agent/skills/curate-memory/run.sh";
          StandardOutput = "append:/Users/matt/.pi/agent/memory/curation.log";
          StandardError = "append:/Users/matt/.pi/agent/memory/curation.log";
        };
      };

      # Zig caches and cargo target dirs are box-local; stignore keeps them
      # out of syncthing. Delete ones whose directory mtime is 14 days old.
      # The next build recreates them, and nothing on the Mac sees the delete.
      launchpad-cache-prune = {
        description = "Prune idle Zig caches and CACHEDIR.TAG build dirs";
        path = [
          pkgs.coreutils
          pkgs.fd
        ];
        serviceConfig = {
          Type = "oneshot";
          User = "matt";
          Group = "users";
        };
        script = ''
          set -u
          home="/Users/matt"
          idle=$((14 * 24 * 60 * 60))
          now=$(date +%s)
          cutoff=$((now - idle))

          prune() {
            local d="$1" newest age
            newest=$(stat -c %Y "$d" 2>/dev/null) || return 0
            if (( newest < cutoff )); then
              age=$(( (now - newest) / 86400 ))
              echo "prune $d (idle ''${age}d)"
              rm -rf "$d"
            fi
          }

          fd --hidden --no-ignore --type d --exclude .git --exclude node_modules \
            '^(\.)?zig-cache$' "$home/code" -0 \
            | while IFS= read -r -d "" d; do prune "$d"; done
          [ -d "$home/.cache/zig" ] && prune "$home/.cache/zig"

          # Cargo marks its target dirs with CACHEDIR.TAG. The check keeps a
          # nested git repo that happens to be named target.
          fd --hidden --no-ignore --type d --exclude .git --exclude node_modules \
            '^target$' "$home/code" -0 \
            | while IFS= read -r -d "" d; do
                if [ -e "$d/CACHEDIR.TAG" ]; then prune "$d"; fi
              done
        '';
      };

      # nix.gc collects garbage but never deletes profile generations, so
      # each rebuild pins its whole closure. Keep the newest three; the
      # nightly GC reclaims the rest.
      launchpad-generation-prune = {
        description = "Delete old NixOS and home-manager generations";
        serviceConfig.Type = "oneshot";
        script = ''
          set -u
          ${config.nix.package}/bin/nix-env --delete-generations +3 \
            -p /nix/var/nix/profiles/system || true
          profile=/nix/var/nix/profiles/per-user/matt/home-manager
          if [ -e "$profile" ]; then
            ${config.nix.package}/bin/nix-env --delete-generations +3 \
              -p "$profile" || true
          fi
        '';
      };

      # The box has no pager. Warn in the journal and on any open TTY.
      launchpad-disk-check = {
        description = "Warn when a filesystem passes 85 percent";
        path = [
          pkgs.coreutils
          pkgs.systemd
          pkgs.util-linux
        ];
        serviceConfig.Type = "oneshot";
        script = ''
          set -u
          for mp in / /nix; do
            use=$(df --output=pcent "$mp" | tail -1 | tr -dc "0-9")
            if [ "''${use:-0}" -ge 85 ]; then
              msg="launchpad: $mp is ''${use}% full"
              systemd-cat -t launchpad-disk -p warning echo "$msg"
              wall -n "$msg" 2>/dev/null || true
            fi
          done
        '';
      };
    };

    # The syncthing module only creates its state dir for the default
    # "syncthing" user; we run as matt, so make it ourselves.
    tmpfiles.rules = [
      "d /var/lib/syncthing 0700 matt users -"
      # Parent of the unconventional home (see users.users.matt.home).
      "d /Users 0755 root root -"
    ];

    timers = {
      direnv-prune = {
        wantedBy = [ "timers.target" ];
        timerConfig = {
          # Ahead of nix.gc's midnight daily run, so a day's pruning is
          # reclaimed by the immediately following GC.
          OnCalendar = "*-*-* 23:00:00";
          # The box stops and starts on demand; catch up missed runs on boot.
          Persistent = true;
        };
      };

      qmd-embed = {
        description = "qmd re-index every 15min";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = "*:0/15";
          # Box stops and starts; run missed embeds at boot.
          Persistent = true;
        };
      };

      curate-memory = {
        description = "Run pi memory curation hourly";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = "hourly";
          # Box stops and starts; run missed ticks at boot.
          Persistent = true;
        };
      };

      launchpad-cache-prune = {
        description = "Prune idle build caches daily";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = "*-*-* 22:30:00";
          Persistent = true;
        };
      };

      # Runs after direnv-prune and before nix-gc, so the freed closures are
      # collected the same night.
      launchpad-generation-prune = {
        description = "Delete old generations before the nightly GC";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = "*-*-* 23:30:00";
          Persistent = true;
        };
      };

      launchpad-disk-check = {
        description = "Check filesystem usage hourly";
        wantedBy = [ "timers.target" ];
        timerConfig.OnCalendar = "hourly";
      };
    };
  };

  # matt-owned dirs, created in an ACTIVATION SCRIPT (not tmpfiles):
  # activation scripts run before any unit (home-manager-matt.service) and
  # before agenix, so HM's symlinks and the agenix id_ed25519 write always
  # find matt-owned parents. tmpfiles runs as a unit — after activation —
  # and raced/lost this on the fresh-volume rebuild (learned the hard way).
  # syncthing refuses to adopt a dir without its .stfolder marker, hence
  # the marker dirs.
  system.activationScripts = {
    launchpad-dirs = {
      deps = [ "users" ]; # matt must exist for install -o
      text = ''
        install -d -m 700 -o matt -g users /Users/matt/.ssh
        install -d -m 755 -o matt -g users /Users/matt/.pi /Users/matt/.pi/agent /Users/matt/.pi/agent/.stfolder
        install -d -m 755 -o matt -g users /Users/matt/code /Users/matt/code/.stfolder
      '';
    };
    # Merged with the agenix module's own deps (specialfs): our dirs first.
    agenix.deps = [ "launchpad-dirs" ];
  };

  # Containers: Docker proper. The podman docker-compat drop-in
  # (dockerCompat + dockerSocket, podman group gating the root socket)
  # kept failing real-world tooling: testcontainers-go resolved
  # /var/run/docker.sock into permission walls and needed rootless
  # DOCKER_HOST overrides, and compose exec/down had alias quirks
  # (wormhole `just demo`). Rootful dockerd behind /var/run/docker.sock,
  # gated by the `docker` group — same access model as the podman group
  # before it — is the path every tool hardcodes, so per-tool socket
  # overrides stop being a thing.
  virtualisation = {
    docker = {
      enable = true;
      # Containers survive daemon restarts (nixos-rebuild switch).
      liveRestore = true;
      # Same hygiene posture as the rest of the box (boot.tmp,
      # direnv-prune, nix.gc): weekly prune of dangling images, build
      # cache, and stopped containers. Volumes are never pruned — the
      # demo postgres data lives in one.
      autoPrune = {
        enable = true;
        dates = "weekly";
      };
    };
  };

  environment.systemPackages = with pkgs; [
    config.services.z53.package
    btrfs-progs
    compsize
    curl
    # Compose binary; demo tooling shells out to `docker-compose`, not
    # `docker compose`.
    docker-compose
    ethtool
    file
    git
    iftop
    iotop
    lazygit
    lsof
    neovim
    net-tools
    nixfmt
    patchelf
    strace
    sysstat
    tcpdump
    traceroute
    tree
    unzip
    wget
    zip
  ];

  nixpkgs.config.allowUnfree = true;

  programs = {
    nix-ld = {
      enable = true;
      libraries = with pkgs; [
        xz
        openssl
        libcap
      ];
    };
    zsh.enable = true;
  };

  # Pin GitHub's host keys (source: https://api.github.com/meta) so the
  # box's outbound ssh never hits an interactive first-connect prompt —
  # there is nobody to answer it on an unattended box.
  programs.ssh.knownHosts = {
    github-ed25519 = {
      hostNames = [ "github.com" ];
      publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl";
    };
    github-ecdsa = {
      hostNames = [ "github.com" ];
      publicKey = "ecdsa-sha2-nistp256 AAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlzdHAyNTYAAABBBEmKSENjQEezOmxkZMy7opKgwFB9nkt5YRrYMjNuG5N87uRgg6CLrbo5wAdT/y6v0mKV0U2w0WZ2YB/++Tpockg=";
    };
    github-rsa = {
      hostNames = [ "github.com" ];
      publicKey = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABgQCj7ndNxQowgcQnjshcLrqPEiiphnt+VTTvDP6mHBL9j1aNUkY4Ue1gvwnGLVlOhGeYrnZaMgRK6+PKCUXaDbC7qtbW8gIkhL7aGCsOr/C56SJMy/BCZfxd1nWzAOxSDPgVsmerOBYfNqltV9/hWCqBywINIR+5dIg6JTJ72pcEpEjcYgXkE2YEFXV1JHnsKgbLWNlhScqb2UmyRkQyytRLtL+38TGxkxCflmO+5Z8CSSNY7GidjMIZ7Q4zMjA2n1nGrlTDkzwDCsw+wqFPGQA179cnfGWOWRVruj16z6XyvxvjJwbz0wQZ75XK5tKSb7FNyeIEs4TT4jk+S4dhPeAUC5y+bDYirYgM4GC7uEnztnZyaVWQ7B381AK4Qdrwt51ZqExKbQpTUNn+EjqoTwvqNj4kqx5QUCI0ThS/YkOxJCXmPUWZbhjpCg56i+2aB6CmK2JGhn57K5mj0MNdBXA4/WnwH6XoPWJzK5Nyu2zB3nAZp+S5hpQs+p1vN1/wsjk=";
    };
  };

  users.users = {
    # nixos-rebuild target + daily login. The AMI also injects the EC2
    # keypair (= the same key) for root at boot.
    root.openssh.authorizedKeys.keys = [
      mattRsaKey
    ];

    matt = {
      isNormalUser = true;
      # `docker` gates /var/run/docker.sock (module-created group), same
      # access model as the old podman group.
      extraGroups = [
        "wheel"
        "docker"
      ];
      shell = pkgs.zsh;
      # Deliberately /Users/matt, not /home/matt: the synced pi state is
      # full of absolute Mac paths (trust.json, session keys, skills).
      # Matching the Mac's home path makes the synced tree correct by
      # construction. Linux does not care; passwd drives $HOME.
      home = "/Users/matt";
      createHome = true;
      openssh.authorizedKeys.keys = [
        mattRsaKey
      ];
    };
  };

  security.sudo.wheelNeedsPassword = false;

  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      # Nothing logs in as root. remote-apply drives the box as matt with
      # --elevate sudo (passwordless wheel), and the EC2 keypair that AWS
      # drops into /root/.ssh/authorized_keys stops being usable. SSM stays
      # as break-glass.
      # mkForce because virtualisation/amazon-image.nix already defines this
      # as "prohibit-password" at normal priority.
      PermitRootLogin = lib.mkForce "no";
      # porthole's RemoteForward re-binds ~/.porthole.sock on every new
      # ssh session; unlink the stale socket instead of refusing.
      StreamLocalBindUnlink = true;
    };
    # ed25519 only. The key is pinned (private half lives in the launchpad
    # 1Password vault, installed by scripts/launchpad-bootstrap on rebirth),
    # so the SSH fingerprint survives a rebirth. It is no longer the agenix
    # identity: age 1.4 dropped SSH recipients, so decryption uses the PQ
    # identity installed beside it.
    hostKeys = [
      {
        path = "/etc/ssh/ssh_host_ed25519_key";
        type = "ed25519";
      }
    ];
  };

  nix = {
    # Private GitHub flake inputs (the internal repos) need `access-tokens`.
    # Nothing else works for them: netrc credentials do reach api.github.com,
    # but the github: fetcher only switches to the authenticated tarball
    # endpoint when it has an access token, so private repos 404 without it.
    #
    # The token stays out of the store. The agenix file at
    # /etc/nix/access-tokens.conf holds the `access-tokens = ...` line, and
    # `!include` (not `include`) tolerates a missing file: a broken secret
    # degrades to anonymous fetches instead of breaking every nix command.
    extraOptions = "!include /etc/nix/access-tokens.conf";

    settings = {
      experimental-features = [
        "nix-command"
        "flakes"
      ];
      # ncro is the only substituter: it races the caches in
      # nixSettings.caches and streams the winner through. The module adds
      # every upstream public key to trusted-public-keys.
      substituters = lib.mkForce [ "http://127.0.0.1:8080" ];
      extra-trusted-public-keys = nixSettings.trustedPublicKeys;
      trusted-users = nixSettings.trustedUsers;
      # Set when the box was 8GB (c9g.xlarge): the kernel OOM-killed nix
      # (6GB+ anon) realizing a big generation. Now 16GB (m9g.xlarge), so
      # this is conservative but harmless — everything SHOULD substitute
      # from cache; when it doesn't, build gently rather than die.
      max-jobs = 2;
      # Self-protection on the data volume. During a build, free space below
      # 20 GiB triggers a store GC; it stops once 60 GiB is free. The GC only
      # touches unreferenced store paths, never home or /tmp.
      min-free = 21474836480; # 20 GiB
      max-free = 64424509440; # 60 GiB
    };
    # Aggressive GC: this is an ephemeral agent box, not a workstation.
    # We only need current + previous for a rollback window; anything older
    # is dead weight on EBS. Daily run with 1d retention means stale store
    # paths are freed within a day of a rebuild. persistent = true (the
    # module default) catches up missed runs on boot — important since the
    # box stops and starts on demand.
    gc = {
      automatic = true;
      dates = "daily";
      options = "--delete-older-than 1d";
    };
  };

  # Emergency headroom only. zram absorbs the common case. A large swapfile on
  # gp3 turns an OOM into minutes of page thrash: with 16 GiB of disk swap the
  # box took 4m24s to stop on 2026-11-16, because shutdown could not make
  # progress while the guest was paging.
  swapDevices = [
    {
      device = "/swapfile";
      size = 4096;
    }
  ];

  # Reclaim page cache before swapping anonymous pages, and keep the allocator
  # out of the low-watermark stall that makes sshd unreachable.
  boot.kernel.sysctl = {
    "vm.swappiness" = 10;
    "vm.min_free_kbytes" = 262144;
  };

  # Local binary cache router in front of the configured substituters. The
  # Nix client above talks only to it, so it races narinfos in parallel and
  # hedges slow NAR downloads instead of trying upstreams in list order.
  #
  # Upstreams get public_keys (plural), all of nixSettings.trustedPublicKeys:
  # pull-through caches such as cachix return narinfos signed by whichever
  # cache built the path (nix-community, devenv, ...), and a single-key check
  # rejects those before Nix sees them. Nix re-verifies against the same keys.
  services.ncro = {
    enable = true;
    settings = {
      server.listen = "127.0.0.1:8080";
      upstreams = lib.imap1 (i: c: {
        inherit (c) url;
        priority = i * 10;
        public_keys = nixSettings.trustedPublicKeys;
      }) nixSettings.caches;
    };
  };

  # No interactive user sits in front of this box. Kill the largest consumer
  # when memory runs out instead of letting the kernel freeze the host.
  services.earlyoom.enable = true;
}
