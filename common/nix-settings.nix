let
  # One entry per binary cache, in preference order. The order feeds
  # substituters directly, and ncro uses the same list for its upstreams.
  caches = [
    # cache.nixos.org is in the list on purpose: NixOS adds it to
    # substituters by default, and without it every build that touches a
    # stock nixpkgs derivation misses the one cache that has it.
    {
      url = "https://cache.nixos.org";
      publicKey = "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY=";
    }
    {
      url = "https://mattrobenolt.cachix.org";
      publicKey = "mattrobenolt.cachix.org-1:sn1IDSC4OxQvWaOVD4RRcqyKlket5wgb11nd1QII6i8=";
    }
    {
      url = "https://cache.numtide.com";
      publicKey = "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g=";
    }
    {
      url = "https://nix-community.cachix.org";
      publicKey = "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs=";
    }
    {
      url = "https://baskingspot.cachix.org";
      publicKey = "baskingspot.cachix.org-1:4KDZc1xfJdL8VGAOZo1SkOgZlqMNH+thBzux9J66EjU=";
    }
    {
      url = "https://cache.manic.systems";
      publicKey = "cache.manic.systems-1:s6OZanN8Us8vRi0jVivP3qlMn0cYHBjBALKrNe5nH8s=";
    }
  ];
in
{
  downloadBufferSize = "128M";
  inherit caches;
  substituters = map (c: c.url) caches;
  trustedPublicKeys = map (c: c.publicKey) caches;
  trustedUsers = [
    "root"
    "matt"
  ];
}
