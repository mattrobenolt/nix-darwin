{ inputs, pkgs, ... }:

{
  # oMLX local LLM server. The package is the upstream macOS app bundle
  # (bundled Python runtime + precompiled Metal kernels) exposed as a CLI;
  # launchd runs `omlx serve` from hosts/darwin/work.nix.
  home.packages = [
    inputs.mattware.packages.${pkgs.stdenv.hostPlatform.system}.omlx
  ];
}
