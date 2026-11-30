{ pkgs, inputs, ... }:

{
  # Enabling this module takes over ~/.config/gh/config.yml as a store symlink,
  # so `gh config set` no longer writes. Settings belong here instead.
  # ~/.config/gh/hosts.yml stays a real file: `programs.gh.hosts` is unset, so
  # `gh auth login` keeps working.
  programs.gh = {
    enable = true;

    # Each package lands in ~/.local/share/gh/extensions/<pname>/<pname>. That
    # directory becomes a store symlink too, so `gh extension install` fails
    # for anything not listed here. Add the package rather than installing
    # out of band, otherwise the entry disappears on the next activation.
    extensions = [
      pkgs.gh-dash
      pkgs.gh-stack
      pkgs.gh-actions-lock
      inputs.gh-worktree.packages.${pkgs.stdenv.hostPlatform.system}.default
    ];

    settings = {
      color_labels = "enabled";
      git_protocol = "https";
      pager = "${pkgs.less}/bin/less -RF";
      prefer_editor_prompt = "disabled";
      prompt = "enabled";
      telemetry = "disabled";
    };
  };
}
