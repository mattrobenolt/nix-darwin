# GitHub authentication for Nix

## The problem

Fine-grained personal access tokens (`github_pat_...`) fail in three ways for Nix fetches:

1. A token belongs to one resource owner. Access to repositories in two organizations requires multiple tokens.
2. Enterprises and organizations can limit fine-grained PAT lifetimes. A token outside that limit gets `403` on every request to their organization, even on public repositories. Any global `github.com=` token hits all organizations on `github.com`. For example, the `NixOS` enterprise forbids fine-grained PAT lifetimes over 366 days on public `nixpkgs` metadata.
3. Writing a PAT into an agenix secret requires editing ciphertext, rekeying, committing, and applying to every host on a fixed rotation schedule. Long-lived copies in shell environment variables (`GH_TOKEN`, `NIX_CONFIG`, `access-tokens`) hide the source and expire in place.

## The design

Use `gh` itself as the token broker on each host. `gh` 2.108 and later requests expiring OAuth credentials on device or web login by default. `gh auth token` checks expiry against a local clock and exchanges the refresh token before printing the access token. It uses file locking (`refresh.lock`) for concurrent callers. No GitHub App, PEM private key, client secret, SSH deploy key, or proxy certificate is needed.

The host configuration bridges `gh` into Nix's static `access-tokens` setting:

1. An interactive user signs in once per host with `just nix-auth-upgrade`. The command runs `gh auth refresh --expiring` (or `gh auth login`) and writes Nix's token file immediately.
2. An OS timer calls a writer script every minute.
3. The writer script unsets ambient `GH_TOKEN` and `GITHUB_TOKEN`, calls `gh auth token --hostname github.com`, and atomically replaces a mode `0400` fragment file outside the Nix store and outside Git.
4. `/etc/nix/nix.conf` includes that fragment via `!include`. Missing fragment files do not break Nix commands. Existing valid files are never overwritten on `gh` failure.

```mermaid
flowchart LR
  A[Human runs just nix-auth-upgrade once] --> B[gh credential store with rotating refresh token]
  B --> C[Timer: writer script every minute]
  C --> D[gh auth token, unsets ambient GH_TOKEN]
  D --> E["access-tokens.conf (0400, user-owned)"]
  F[User, sudo, root Nix CLI eval on each run] --> G["nix.conf !include"]
  G --> E
  E --> H[github: inputs via Authorization: token]
```

## Why files and not a TLS proxy or `access-tokens` in environment

- `ncro` only handles `substituters` requests (`narinfo` and `nar` files). `nix flake update` and `github:` flake fetching talk to `api.github.com` and `github.com/archive` during evaluation, outside substituters.
- A local TLS proxy that injects tokens would need a trusted interception certificate and proxy environment variables. `sudo` strips custom proxy variables and Nix does not read global proxy settings from `nix.conf` for client fetchers. Files referenced in `/etc/nix/nix.conf` work identically for the interactive user and root under `sudo`.
- Each `nix` invocation reads `access-tokens` fresh from disk at startup. Rewriting the fragment file updates the next command automatically. There is no nix-daemon restart and no `NIX_CONFIG` requirement.

The token is a `gho_` OAuth token bound to the user, not a fine-grained PAT. Organization maximum-lifetime rules for fine-grained PATs do not apply to it, and `NixOS` enterprise policy does not reject it (verified with HTTP 200 on `api.github.com/repos/nixos/nixpkgs/commits/nixos-unstable`). The same single token also reaches private repositories in other organizations where the `gh` OAuth app is authorized, including `planetscale` and `baskingspot` (verified with `nix flake prefetch` on both platforms).

## Lifetime and retention math

- Access token validity: **8 hours** (`expires_in = 28800`).
- Refresh token inactivity window: **6 months** without use (`refresh_token_expires_in ≈ 15897600` seconds). Every refresh rotates the refresh token. Using `gh` regularly keeps the chain alive indefinitely.
- Writer cadence: every 60 seconds (`StartInterval = 60` in `launchd`). On Linux: `OnCalendar = minutely`, `Persistent = true`, plus a `multi-user.target` oneshot run on NixOS so switch populates the file immediately).
- Why a 60-second cadence is not a 60-second staleness window: `gh auth token` refreshes before expiry. It rotates the token once it enters `gh`'s near-expiry window, so the file gets a fresh 8-hour token while hours remain on the old one. The desktop file only ever changes about three times per day under normal use.
- A running `nix` process keeps a token valid for more than 8 hours of margin. Nix does not run for hours fetching one tarball.

## Host layout

| Item | macOS (`Matts-MacBook-Pro`) | Linux (`launchpad`) |
|---|---|---|
| Writer builder | `common/nix-github-auth.nix` | same |
| Host module | `hosts/darwin/nix-github-auth.nix` | `hosts/nixos/launchpad/nix-github-auth.nix` |
| State directory | `/Users/matt/.local/share/nix-github-auth` (`0700`, `matt`) | `/var/lib/nix-github-auth` (`0700`, `matt:users`, on root EBS) |
| Token fragment | `.../access-tokens.conf` (`0400`, `matt`) | `/var/lib/nix-github-auth/access-tokens.conf` (`0400`, `matt:users`) |
| Who can read it | `matt` and `root` (root bypasses mode `0400` / `0700`) | `matt` and `root` |
| Nix include point | `/etc/nix/nix.custom.conf` (`mkAfter` `!include`) | `/etc/nix/nix.conf` via `nix.extraOptions` (`!include`) |
| Scheduler | `launchd.user.agents.nix-github-auth` (`org.nixos.nix-github-auth`) | `systemd.timers.nix-github-auth` running `nix-github-auth.service` as `User=matt` |
| Token home on `gh` | macOS login Keychain (keyring) | `/Users/matt/.config/gh/` (`hosts.yml` / keyring path, `HOME=/Users/matt` set in service) |

## Failure modes

- **Keychain locked after reboot on macOS before first GUI session:** the LaunchAgent runs as `matt` inside the GUI bootstrap. If Keychain denies read before unlock, `gh auth token` fails. The writer exits 0 and leaves the last good fragment untouched. The next minute after keychain unlock repairs it.
- **Offline / GitHub API unreachable and access token still valid:** `gh auth token` returns the cached access token without calling GitHub. If the token is expired and the network is down, `gh` fails and the writer preserves the prior file.
- **Box idle for more than 6 months:** GitHub expires the refresh token. `gh auth token` exits non-zero. `gh auth status` reports `refresh_expired`. Run `just nix-auth-upgrade` once interactively on that host to restore.
- **Ambient `GH_TOKEN` in shell:** overrides `gh`'s stored credential lookup and never refreshes. The refresh script and `just update` explicitly `unset GH_TOKEN GITHUB_TOKEN`. Avoid exporting `GH_TOKEN` or `GITHUB_TOKEN` in `.envrc` or `shellHook` files.
- **Pre-bootstrap window on a new box:** `!include` tolerates a missing fragment file. Until `gh` is logged in and the fragment is written, Nix degrades to anonymous public fetches. Private fetches need the one-time `gh auth login`.

## CI

CI keeps using GitHub tokens over HTTPS, never SSH for fetchers:

- In GitHub Actions, pass the job's native token into Nix through `access-tokens`: `--extra-access-tokens "github.com=${{ github.token }}"` or `extra_nix_config` in `install-nix-action` / `determinate-nix-action`. GitHub Actions issues `GITHUB_TOKEN` (`ghs_...`) per workflow run with a ~1 hour lifetime. Nothing expires between jobs.
- For private cross-organization repositories in CI, use an existing CI secret (`secrets.NIX_GITHUB_TOKEN`) assigned to `access-tokens`, scoped to read contents on those repositories and rotated at CI cadence. Workstation hosts never depend on CI secret distribution.

## Operating commands

```bash
# One-time per machine (interactive browser or device code. converts to 8h tokens)
just nix-auth-upgrade

# Verify gh reports refreshable credentials
gh auth status

# Force write of Nix's token fragment now (without re-authenticating)
just nix-auth-refresh

# Inspect Nix's view without printing the token
nix config show access-tokens | sed -E 's/=([^ ]{6})[^ ]*/=\1...<redacted>/g'
```

## Adding a new host or re-authenticating

1. Apply the host configuration (`just apply` on a Mac, `just remote-apply` on a managed NixOS host).
2. Run `just nix-auth-upgrade` interactively on that host as `matt`. Over SSH, open the printed device URL or approve in the browser.
3. Confirm `gh auth status` reports `Expiring token that gh refreshes automatically`.
4. Verify with `nix flake metadata github:NixOS/nixpkgs/nixos-unstable` and one private repository prefetch. Do not set `NIX_CONFIG` or `GH_TOKEN`.

Never reintroduce an agenix `access-tokens` secret or a bare `github.com=` PAT in Nix configuration. PAT lifetime policies can block that token everywhere on `github.com`, even on public repositories owned by other organizations.

## Git HTTPS transport on launchpad

`hosts/nixos/launchpad/git-https.nix` rewrites `git@github.com:` and `ssh://git@github.com/` URLs to `https://github.com/` and clears the shared HTTPS-to-SSH rule. It applies to every checkout in `~/code` without touching their `.git/config` files. HTTPS auth uses the single configured `gh auth git-credential` helper, which reads launchpad's 8-hour auto-refreshing `gh` OAuth token. No tokens or URLs with passwords are written to git config files.

To revert before revoking the SSH auth key, remove `./git-https.nix` from `imports` in `hosts/nixos/launchpad/home.nix` and run `just remote-apply`. **Once key `171920131` is revoked on GitHub**, rolling back this Nix module alone will break SSH fetches. Keep this module active (or provision a new per-box SSH key) if you switch back to SSH.

Retiring static GitHub SSH key `171920131` (`launchpad@rsa4096-2026-12`, fingerprint starts `SHA256:y5h8gnhTKT/qY`): once HTTPS transport is verified, remove that specific entry only from the **Authentication keys** section in <https://github.com/settings/keys>. Do not remove the other user auth key (`SHA256:hwRpcTu/x2SAY...`, which is the Mac's RSA key used for SSH logins to the box) or the signing-key entry.

The box's `~/.ssh/id_rsa` also serves offline commit signing (`signByDefault = true`, SSH format via local key file). Removing it from GitHub authentication keys disables remote SSH authentication with it while commit signatures continue to verify against its public signing key on GitHub.
