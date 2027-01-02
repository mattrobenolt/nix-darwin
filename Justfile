[private]
default:
    @just --list

# launchpad EC2 box, reached over the tailnet (MagicDNS). The EIP stays
# the bootstrap/break-glass path (a fresh box is not on the tailnet until
# the first apply restores its pinned tailscale identity).
launchpad_eip := "52.25.100.5"
# Normal path: MagicDNS over the tailnet. The SG no longer opens 22/tcp.
launchpad_host := "launchpad.tail45c3.ts.net"
aws_profile := "playground"
aws_region := "us-west-2"
# Desktop PC on the LAN. mDNS name published by avahi on the box (see
# hosts/nixos/nixos/default.nix). Root ssh is disabled on the box, so
# drive it as matt and elevate activation with passwordless sudo.
desktop_host := "matt@192.168.2.10"

[doc("Build the current host config without activating it")]
[group("nix")]
[macos]
check:
    darwin-rebuild build --flake .

[doc("Build the current host config without activating it")]
[group("nix")]
[linux]
check:
    nixos-rebuild build --flake .

[doc("Rebuild and switch to the current flake config for this host")]
[group("nix")]
[macos]
apply:
    sudo darwin-rebuild switch --flake .

[doc("Rebuild and switch to the current flake config for this host")]
[group("nix")]
[linux]
apply:
    sudo nixos-rebuild switch --flake .

[doc("Build launchpad without activation. Pass a flake reference to build a committed revision.")]
[group("remote")]
remote-check flake=".":
    # Short temporary paths keep SSH control sockets below the macOS path limit.
    # The target host keeps the Linux closure off the Mac.
    # Driven like the desktop: matt with --elevate sudo. sudo is passwordless
    # for wheel on the box, so there is no reason to log in as root.
    TMPDIR=/tmp nixos-rebuild build --flake "{{ flake }}#launchpad" --target-host matt@{{
    launchpad_host }} --build-host matt@{{ launchpad_host }} --elevate sudo

[doc("Rebuild and switch launchpad. Pass a flake reference to exclude uncommitted changes.")]
[group("remote")]
remote-apply flake=".":
    TMPDIR=/tmp nixos-rebuild switch --flake "{{ flake }}#launchpad" --target-host matt@{{
    launchpad_host }} --build-host matt@{{ launchpad_host }} --elevate sudo

[doc("Start the launchpad instance and wait for SSH")]
[group("remote")]
remote-up:
    #!/usr/bin/env bash
    set -euo pipefail
    id=$(tofu -chdir=infra/launchpad output -raw instance_id)
    aws=(aws --profile {{ aws_profile }} --region {{ aws_region }})
    state=$("${aws[@]}" ec2 describe-instances --instance-ids "$id" \
      --query 'Reservations[0].Instances[0].State.Name' --output text)
    if [ "$state" != "running" ]; then
      "${aws[@]}" ec2 start-instances --instance-ids "$id" --output text > /dev/null
      "${aws[@]}" ec2 wait instance-running --instance-ids "$id"
      echo "instance running; waiting for sshd..."
      until ssh -o BatchMode=yes -o ConnectTimeout=5 matt@{{ launchpad_host }} true 2>/dev/null; do sleep 3; done
    fi
    echo "up: ssh matt@{{ launchpad_host }}"

[doc("Stop the launchpad instance (EBS + config persist; EIP keeps the IP)")]
[group("remote")]
remote-down:
    #!/usr/bin/env bash
    set -euo pipefail
    id=$(tofu -chdir=infra/launchpad output -raw instance_id)
    aws=(aws --profile {{ aws_profile }} --region {{ aws_region }})
    state=$("${aws[@]}" ec2 describe-instances --instance-ids "$id" \
      --query 'Reservations[0].Instances[0].State.Name' --output text)
    if [ "$state" = "running" ]; then
      "${aws[@]}" ec2 stop-instances --instance-ids "$id" --output text --query 'StoppingInstances[0].CurrentState.Name'
    else
      echo "already $state"
    fi

[doc("Build the desktop PC without activation. Pass a flake reference to build a committed revision.")]
[group("remote")]
desktop-check flake=".":
    # Short temporary paths keep SSH control sockets below the macOS path limit.
    # The target host keeps the Linux closure off the Mac.
    TMPDIR=/tmp nixos-rebuild build --flake "{{ flake }}#nixos" --target-host {{
    desktop_host }} --build-host {{ desktop_host }}

[doc("Rebuild and switch the desktop PC. Pass a flake reference to exclude uncommitted changes.")]
[group("remote")]
desktop-apply flake=".":
    TMPDIR=/tmp nixos-rebuild switch --flake "{{ flake }}#nixos" --target-host {{
    desktop_host }} --build-host {{ desktop_host }} --elevate=sudo

[doc("Update nixpkgs to the newest rev that builds this Mac's system, without activating")]
[group("nix")]
canary *args:
    ./scripts/nixpkgs-canary {{args}}

[doc("Format all nix files")]
[group("nix")]
fmt:
    nix fmt -- --tree-root . --excludes '.tack/*'

[doc("Check for linting issues")]
[group("nix")]
lint:
    nib check

[doc("Fix linting issues automatically")]
[group("nix")]
fix:
    nib check --fix

# tack checks upstream through the forge API, not git, so it needs a token:
# anonymous GitHub allows about 60 lookups an hour, then pins stay put.
# Pass one fresh token per invocation to the tack process only. Never export
# GH_TOKEN into the shell, where it would pin a token past its expiry.
[doc("Update pins. Groups: core neovim tooling (omit for everything)")]
[group("scripts")]
update *pins:
    #!/usr/bin/env bash
    set -euo pipefail
    tok="$( (unset GH_TOKEN GITHUB_TOKEN; gh auth token 2>/dev/null) || true )"
    if [ -n "$tok" ]; then
      export GH_TOKEN="$tok"
    fi
    exec tack update {{ pins }}

[doc("Show pin drift without writing the lock. Same groups as `just update`")]
[group("scripts")]
look *pins:
    #!/usr/bin/env bash
    set -euo pipefail
    tok="$( (unset GH_TOKEN GITHUB_TOKEN; gh auth token 2>/dev/null) || true )"
    if [ -n "$tok" ]; then
      export GH_TOKEN="$tok"
    fi
    exec tack look {{ pins }}

[doc("Upgrade gh credentials to 8h auto-refreshing OAuth tokens and refresh Nix's token now")]
[group("nix")]
nix-auth-upgrade:
    env -u GH_TOKEN -u GITHUB_TOKEN gh auth refresh --expiring
    just nix-auth-refresh

[doc("Refresh Nix's GitHub token file immediately via gh auth token")]
[group("nix")]
nix-auth-refresh:
    #!/usr/bin/env bash
    set -euo pipefail
    # If the scheduled service is installed, let it run (shared ownership logic).
    # Otherwise write directly, so this works before the first just apply.
    if [ "$(uname -s)" = "Darwin" ] && launchctl print "gui/$(id -u)/org.nixos.nix-github-auth" >/dev/null 2>&1; then
      launchctl kickstart "gui/$(id -u)/org.nixos.nix-github-auth"
      sleep 1
      ls -l "$HOME/.local/share/nix-github-auth/access-tokens.conf"
    elif [ "$(uname -s)" = "Darwin" ]; then
      mkdir -p "$HOME/.local/share/nix-github-auth"
      chmod 0700 "$HOME/.local/share/nix-github-auth"
      tok="$( (unset GH_TOKEN GITHUB_TOKEN; gh auth token) )"
      umask 077
      tmp="$HOME/.local/share/nix-github-auth/.tmp.$$"
      printf 'access-tokens = github.com=%s\n' "$tok" > "$tmp"
      chmod 0400 "$tmp"
      mv -f "$tmp" "$HOME/.local/share/nix-github-auth/access-tokens.conf"
      ls -l "$HOME/.local/share/nix-github-auth/access-tokens.conf"
    else
      sudo systemctl restart nix-github-auth.service
      ls -l /var/lib/nix-github-auth/access-tokens.conf
    fi

[doc("Edit an agenix secret and stage it, e.g. `just secret cloudflared-rex`")]
[group("scripts")]
secret name:
    #!/usr/bin/env bash
    # agenix finds the rules file by looking for secrets.nix in the current
    # directory or a parent, and it looks the file argument up verbatim. Run
    # from secrets/ so `cloudflared-rex.age` matches the key in secrets.nix.
    #
    # -i is required: agenix only auto-discovers ~/.ssh/id_rsa and
    # ~/.ssh/id_ed25519, and the recipients are post-quantum age keys now.
    # The identity is the "agenix PQ identity Mac" item in 1Password.
    set -euo pipefail
    cd secrets
    agenix -e "{{ name }}.age" -i "$HOME/.config/age/matt-pq.txt"

    if [ -f "{{ name }}.age" ]; then
      git add "{{ name }}.age"
      echo "staged secrets/{{ name }}.age"
    fi
