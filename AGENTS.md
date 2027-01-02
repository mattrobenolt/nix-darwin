# AGENTS.md

Guidance for AI coding assistants that work in this repository.

## Repository Overview

Declarative system configuration for four hosts, all defined in one flake: a work Mac (nix-darwin) and three NixOS machines. The flake manages system packages, services, macOS settings, Homebrew GUI apps, and user dotfiles through home-manager. The launchpad EC2 host adds OpenTofu infra under `infra/` and agenix secrets under `secrets/`.

## Essential Commands

Run `just` recipes from the repo root. Do not call `darwin-rebuild` or `nixos-rebuild` directly. The recipes select the correct command for the current host.

```bash
just check    # build the current host config, no activation
just apply    # rebuild and switch
just fmt      # format all Nix files
just lint     # nib
just fix      # auto-fix lint issues
just update   # bump pins: all of them, or a group (core, neovim, tooling)
just look     # show pin drift without writing the lock
```

`just apply` prompts for sudo when activation needs it. For validation work, prefer `just check`.

`nix develop` provides the tooling: just, nib, nixfmt, fd, gum, nushell, agenix, tack, nixos-rebuild, tofu, awscli2. After the first apply, `just` is a system package on the Mac and a home package on the NixOS hosts.

### launchpad recipes (remote EC2 box)

```bash
just remote-check  [ref]  # build on the box itself; the closure never lands on the Mac
just remote-apply  [ref]  # switch the box; pass a committed ref to exclude uncommitted changes
just remote-up            # start the EC2 instance, wait for ssh
just remote-down          # stop the instance; EBS and config persist, the EIP keeps the IP
```

The recipes call `tofu` and `aws`. Both come from the devShell.

### desktop PC recipes (LAN box, no checkout needed)

```bash
just desktop-check  [ref]  # build on the box itself; the closure never lands on the Mac
just desktop-apply  [ref]  # switch the box; pass a committed ref to exclude uncommitted changes
```

The box is driven as `matt@nixos.local` (mDNS, published by avahi on the box).
Root ssh is disabled on the box; activation elevates with its passwordless
sudo. `nixos-rebuild` comes from the devShell. The box needs no checkout of
this repo — evaluation happens locally and the build runs on the box.

## Hosts

| Flake attr | Machine | Config |
|---|---|---|
| `darwinConfigurations."Matts-MacBook-Pro"` | work laptop, aarch64-darwin | `hosts/darwin/work.nix` |
| `nixosConfigurations.launchpad` | EC2 agent box, aarch64-linux, us-west-2 | `hosts/nixos/launchpad/` |
| `nixosConfigurations.orbstack` | OrbStack VM on the Mac, aarch64-linux | `hosts/nixos/orbstack/` |
| `nixosConfigurations.nixos` | desktop PC, x86_64-linux | `hosts/nixos/nixos/` |

## Configuration Architecture

### Layering

1. System layer: `common.nix` (shared packages and settings) plus each host's own config.
2. Home-manager layer: `home.nix` (Darwin entry) and `hosts/nixos/home.nix` (Linux-shared entry) both import `home-common.nix`.
3. Shared program modules: `common/*.nix`, imported by `home-common.nix`. Keep anything machine-specific in the host's home config.
4. Per-host modules: `hosts/darwin/home/` and `hosts/nixos/<host>/home/` (or `home.nix`).

### Directory Map

| Path | Contents |
|---|---|
| `common.nix` | Shared system packages and settings. Sets `nix.enable = false`. NixOS hosts override it. |
| `common/` | Shared home-manager program modules (neovim, zsh, ...). |
| `home.nix`, `home-common.nix` | Home-manager entry points. |
| `hosts/darwin/` | Mac: system config, Homebrew, launchd daemons (syncthing), z53 DNS. |
| `hosts/nixos/launchpad/` | EC2 box: syncthing, tailscale, z53, agenix identity restore. |
| `hosts/nixos/nixos/` | Desktop: pure terminal, no DE/WM. |
| `hosts/nixos/orbstack/` | OrbStack VM: symlinks agent state from the Mac via `/mnt/mac`. |
| `infra/launchpad/` | OpenTofu for the EC2 box. Boundary rule: tofu owns everything outside the guest. NixOS owns everything inside it. Bring-up runbook: `infra/launchpad/README.md`. |
| `secrets/` | agenix `.age` files plus `secrets.nix` recipient rules. |
| `scripts/` | `launchpad-bootstrap` for box rebirths, `nixpkgs-canary`. |
| `docs/` | `ec2-agent-box.md`, the launchpad design doc. |
| `.tack/` | Pins: `pins.toml` declares them, `pins.lock.json` locks them, `default.nix` is the resolver. See Pins below. |

### Pins (tack)

Inputs do not live in `flake.nix`. `.tack/pins.toml` declares them and `.tack/pins.lock.json` locks them. The flake imports `.tack` and has no `inputs` block, so `nix flake update` does nothing. Use `just update`.

- Add a pin with `tack add <name> <url>`. Set `group` in `pins.toml` afterwards.
- Groups are `core`, `neovim` and `tooling`. A pin belongs to one group. `just update` with no argument updates every pin.
- `[all_follow] nixpkgs = "nixpkgs"` makes every input named nixpkgs follow ours, at any depth. Do not add `follows` entries for nixpkgs by hand.
- `.tack/pins.lock.json` must be tracked by git. Evaluation reads it from the flake source, so an untracked lock file fails the build, as an untracked secret does.
- tack reads upstream commits through the forge API, not git. Do not export `GH_TOKEN` into the shell. An ambient `GH_TOKEN` overrides the `gh` keyring and stops token refresh.
- DevShell exports non-secret `TACK_NIX_CONF_TOKENS=1`. Bare `tack` commands inside DevShell pull `access-tokens` from Nix config. Host token timers keep that fragment fresh using refreshed `gh` OAuth tokens. Outside DevShell run `TACK_NIX_CONF_TOKENS=1 tack ...`. `just update` and `just look` also pass a fresh `gh auth token` to only the `tack` process.
- The `tack` CLI comes from the `tack` pin, so the binary matches the resolver that wrote the lock. Move it with `just update tooling`. After a CLI bump, run `tack init --resolver` to regenerate `.tack/default.nix`.

### Package Management Strategy

- Nix packages: CLI tools and development utilities.
- Homebrew casks (Mac only): GUI apps that need macOS integration. Defined in `hosts/darwin/work.nix`.
- Homebrew brews: services and tools that brew maintains better than nixpkgs.
- Per-host overlays live in `flake.nix`: `llm-agents.overlays.shared-nixpkgs` on all hosts, `mattware` on Linux. Read `flake.nix` for the exact set per host.
- Fix a broken package with `nixpkgs.overlays` in the host config. Read existing host configs for examples.

### GitHub authentication for Nix (not agenix)

Nix gets GitHub tokens from `gh auth token` on each host, not from agenix PATs. `hosts/darwin/nix-github-auth.nix` and `hosts/nixos/launchpad/nix-github-auth.nix` run `gh` on a timer from the shared script builder `common/nix-github-auth.nix` and write an `access-tokens` fragment that Nix includes outside the store. Run `just nix-auth-upgrade` once per host to convert its `gh` login to expiring OAuth tokens (8h access token, 6-month refresh token). Do not reintroduce a global `github.com=` fine-grained PAT. Organization PAT lifetime policies reject those even on public repositories. See `docs/github-nix-auth.md`.

### Secrets (agenix)

- Edit a secret with `just secret <name>`, which runs agenix from `secrets/` and stages the result. A raw invocation must also run from `secrets/`: agenix looks for `secrets.nix` in the current directory or a parent, and it looks the file argument up verbatim, so `agenix -e secrets/<name>.age` from the repo root never resolves. A raw invocation must also pass `-i ~/.config/age/matt-pq.txt`: agenix auto-discovers only `~/.ssh/id_rsa` and `~/.ssh/id_ed25519`, and those cannot decrypt a post-quantum recipient. The private key must be present locally.
- After you add a secret or change recipients, rekey with `cd secrets && agenix -r -i ~/.config/age/matt-pq.txt` and commit the updated `.age` files. A new `.age` file must be tracked by git: the flake is a git flake, so an untracked secret fails evaluation.
- Never commit plaintext secret material.
- Recipients are post-quantum age keys (`age1pq1…`, mlkem768x25519). age 1.4 dropped SSH recipients, so no SSH key can be one. The Mac identity is the "agenix PQ identity Mac" item in 1Password, working copy `~/.config/age/matt-pq.txt`. The launchpad identity is the "agenix PQ identity" item in the `launchpad` vault, installed to `/etc/age/pq-identity.txt` by `scripts/launchpad-bootstrap`. It is pinned on purpose, because rebirths restore it. Do not rotate it casually, because everything rekeys.

### Determinate Nix

- The Mac uses the Determinate installer, so `common.nix` sets `nix.enable = false`. home-manager follows through `sharedModules`. NixOS hosts re-enable the Nix module.
- `/etc/nix-darwin` symlinks to this repo. A bare `darwin-rebuild` finds the flake through that symlink when `--flake` is absent.

## Making Changes

- CLI tool for all machines: add it to `common.nix` under `environment.systemPackages`. Add user-scoped tools to the shared home set in `hosts/nixos/home.nix`.
- CLI tool for one host: add it to that host's config.
- GUI app on the Mac: add a cask in `hosts/darwin/work.nix`.
- Shared program config: create `common/<program>.nix` and import it in `home-common.nix`.
- Host-specific program config: create `hosts/<platform>/<host>/home/<program>.nix` and import it in that host's home entry.

Home-manager options reference: https://nix-community.github.io/home-manager/options.xhtml

## Development Practices

Run `just fmt` and `just lint` before you commit. Prefer `just check` over `just apply` for validation work.

The repository is public domain under the Unlicense (`LICENSE`).

### Commits in this repo

This repository does not follow a strict "user must pre-stage changes" workflow.

If Matt asks you to commit here, inspect the working tree, determine the intended scope from the conversation and diff, and stage those files yourself when the scope is clear. Do not stop just because nothing is staged yet.

Only ask for clarification when the scope is genuinely ambiguous or there are unrelated changes you cannot safely separate.
