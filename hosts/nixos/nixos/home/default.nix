{ inputs, ... }:

{
  # Shared NixOS layer (home-common.nix + linux package set) lives in
  # hosts/nixos/home.nix. The desktop is a pure terminal host with no
  # DE/WM; everything else comes from the shared config.
  imports = [
    ../../home.nix
    ../../../../common/leaf.nix
    inputs.rex.homeManagerModules.default
  ];

  # Rex personal server, reached from the Mac over ssh (`ssh://matt@nixos`),
  # so nothing listens on the network but sshd. It replaces the login server
  # this box would otherwise need: the server runs as matt, under his systemd
  # user manager, and `users.users.matt.linger` in the system config keeps it
  # up at boot and after logout. Enabling the service also turns on
  # programs.rex, which installs the CLI, the xterm-rex terminfo entry, and
  # the ssh guard for ~/.ssh/config.
  services.rex.enable = true;

  home.stateVersion = "26.05";
}
