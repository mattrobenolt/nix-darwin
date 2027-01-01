{ inputs, ... }:

{
  # Shared home-manager configuration across all machines

  imports = [
    inputs.mattware.homeModules.hunk
    inputs.nix-index-database.homeModules.default
    ./common/gh.nix
    ./common/git.nix
    ./common/hunk.nix
    ./common/lazygit.nix
    ./common/starship.nix
    ./common/zsh.nix
    ./common/atuin.nix
    ./common/bat.nix
    ./common/delta.nix
    ./common/direnv.nix
    ./common/btop.nix
    ./common/eza.nix
    ./common/htop.nix
    ./common/neovim.nix
    ./common/yazi.nix
    ./common/zellij.nix
    ./common/zoxide.nix
    ./common/qmd.nix
    ./common/npm.nix
    ./common/zig.nix
    ./common/terraform.nix
    ./common/terragrunt.nix
    ./common/rtk.nix
  ];

  # command-not-found (flake-native): comma intercepts missing commands and
  # runs them via `nix shell nixpkgs#$attr -c $cmd` — no legacy nix-env /
  # nix-shell / <nixpkgs> (which on Determinate Nix resolves to flakehub's
  # nixpkgs-weekly, not your pinned flake input). Uses nix-index-database's
  # prebuilt weekly index for lookups. The legacy nix-index zsh hook is
  # disabled in favor of comma's handler (wired in common/zsh.nix).
  programs.nix-index = {
    enable = true;
    enableZshIntegration = false;
  };
  programs.nix-index-database.comma.enable = true;
}
