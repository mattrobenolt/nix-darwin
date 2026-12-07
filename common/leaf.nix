{ inputs, pkgs, ... }:

{
  # Terminal reader for PDFs, EPUBs, markdown and web articles, plus a diff and
  # pull request reviewer. Not in nixpkgs upstream; comes from the mattware
  # fork, which fetches the release tarball.
  #
  # Imported where rex runs (Mac, launchpad, desktop), not from
  # home-common.nix: orbstack has no rex.
  home.packages = [
    inputs.mattware.packages.${pkgs.stdenv.hostPlatform.system}.leaf
  ];
}
