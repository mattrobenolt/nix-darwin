# agenix rules: each secret's recipient public keys. Any recipient's private
# key can decrypt. `agenix -r` (rekey) re-reads this file.
#
# matt     = matt's daily key (canonical: https://mattrobenolt.com/id_ed25519.pub,
#            mirrored in common/ssh-keys.nix). Used for editing on the Mac.
# launchpad = the box's SSH host key. PINNED — the private half lives in the
#            launchpad 1Password vault; rebirths restore it, so this recipient
#            is stable forever. Do not rotate casually: everything rekeys.
let
  matt = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINTuvuCDtmFBcTEkfOyx1NlUJZPcCJ76cChOt8ACBGKG";
  launchpad = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKfBeK7JzwDd6pFd07dXnzNXIqyBaiNg4t9Fu4wf5x1b";
in
{
  "syncthing-key.pem.age".publicKeys = [
    matt
    launchpad
  ];
  "syncthing-cert.pem.age".publicKeys = [
    matt
    launchpad
  ];
  # The box's own user keypair (git/ssh identity on GitHub).
  "launchpad-id-ed25519.age".publicKeys = [
    matt
    launchpad
  ];
  # Rex package-repository token, in netrc format, for the private preview
  # flake. The Mac keeps a plain 0600 copy; launchpad gets this via agenix.
  "rex-package-token.age".publicKeys = [
    matt
    launchpad
  ];
  # Token for the rex-launchpad Cloudflare Tunnel (private access for Rex on
  # iOS). Held by launchpad only; the token is issued from the Zero Trust
  # dashboard and authenticates the outbound connector.
  "cloudflared-rex.age".publicKeys = [
    matt
    launchpad
  ];
  # GitHub token for private flake inputs (internal repos), as a nix config
  # fragment: `access-tokens = github.com=<token>`. Devshell evals on
  # launchpad need it; the Mac does not. Read-only Contents on the internal
  # repos is enough. Held by launchpad only.
  "github-access-token.age".publicKeys = [
    matt
    launchpad
  ];
}
