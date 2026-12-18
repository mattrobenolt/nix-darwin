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
    statix check --ignore .direnv --ignore .tack --ignore '**/hardware-configuration.nix' .
    fd --extension nix --exclude hardware-configuration.nix --exclude .direnv --exclude .tack --exec-batch deadnix

[doc("Fix linting issues automatically")]
[group("nix")]
fix:
    statix fix --ignore .direnv --ignore .tack --ignore '**/hardware-configuration.nix' .
    fd --extension nix --exclude hardware-configuration.nix --exclude .direnv --exclude .tack --exec-batch deadnix --edit

# The tap formula builds oMLX without its native Metal kernels, and Qwen4 falls
# back to slow paths without them. nix-darwin cannot pass build options to brew,
# and homebrew.onActivation.upgrade rebuilds the formula plain on a version bump,
# so this has to be run by hand afterwards. DEVELOPER_DIR must point at Xcode:
# this shell exports the nix apple-sdk instead, which has no xcodebuild.
[doc("Rebuild oMLX with its native Metal kernels, and add xgrammar")]
[group("scripts")]
[macos]
omlx-kernels:
    #!/usr/bin/env bash
    set -euo pipefail
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
    # The devshell puts nix's xcrun shim ahead of /usr/bin/xcrun and exports the
    # nix apple-sdk as SDKROOT. Both break the formula's `xcrun metal` check even
    # with the Metal Toolchain installed.
    unset SDKROOT
    export PATH="/opt/homebrew/bin:/opt/homebrew/sbin:/usr/bin:/bin:/usr/sbin:/sbin"
    # Homebrew's relocation pass fails on llguidance's wheel .so (no headerpad)
    # and makes brew exit 1 after a successful install. The kernel check below
    # is the real gate.
    brew reinstall jundot/omlx/omlx --with-custom-kernel || true
    # Qwen4's tokenizer ships as remote code and imports xgrammar, so the load
    # fails without it even though inference never touches it.
    /opt/homebrew/opt/omlx/libexec/bin/pip install --quiet xgrammar
    /opt/homebrew/opt/omlx/libexec/bin/python -c 'import sys; from omlx.custom_kernels import native_kernel_status as status; bad = [k for k, v in status().items() if not v["available"]]; print("kernels missing: " + str(bad) if bad else "kernels ok"); sys.exit(1 if bad else 0)'

# tack checks upstream through the forge API, not git, so it needs a token:
# anonymous GitHub allows about 40 lookups an hour, then pins stay put. gh
# already holds one. TACK_NIX_CONF_TOKENS=1 does not work here: the
# access-tokens in nix.conf do not reach tack under this nix.
[doc("Update pins. Groups: core neovim tooling (omit for everything)")]
[group("scripts")]
update *pins:
    tack update {{ pins }}

[doc("Show pin drift without writing the lock. Same groups as `just update`")]
[group("scripts")]
look *pins:
    tack look {{ pins }}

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
