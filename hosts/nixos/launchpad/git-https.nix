# Use gh's short-lived auto-refreshing OAuth tokens for git transport on launchpad
# instead of the static user SSH authentication key. Slide to .ssh/id_rsa by
# removing ./git-https.nix from home.nix imports and re-running remote-apply.
{ lib, ... }:

{
  programs.git.settings = {
    # common/git.nix rewrites https://github.com -> git@github.com: globally.
    # Clear that rewrite here on launchpad so URLs reaching ANY transport use
    # an HTTPS endpoint.
    url."git@github.com:" = lib.mkForce { };

    # Longer/literal prefixes map SSH URL forms to https://github.com/<rest>.
    # Git applies insteadOf once per transport open, so there is no recursion.
    url."https://github.com/".insteadOf = [
      "git@github.com:"
      "ssh://git@github.com/"
    ];
  };
}
