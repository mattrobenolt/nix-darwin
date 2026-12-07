{ pkgs, lib, ... }:

let
  nixSettings = import ../../../common/nix-settings.nix;
  sshKeys = import ../../../common/ssh-keys.nix { inherit lib; };
in
{
  imports = [
    ../common.nix
    ./hardware-configuration.nix
  ];

  boot = {
    kernelPackages = pkgs.linuxPackages_latest;

    loader = {
      systemd-boot = {
        enable = true;
        configurationLimit = 2;
        consoleMode = "max";
      };
      timeout = 5;
      efi.canTouchEfiVariables = true;
    };
  };

  networking = {
    hostName = "nixos";
    networkmanager.enable = true;
    firewall.allowedTCPPorts = [ 22 ];
  };

  time.timeZone = "America/Los_Angeles";

  users.users.matt = {
    shell = pkgs.zsh;
    isNormalUser = true;
    # Keep matt's systemd user manager, and so his Rex server, running at boot
    # and after logout. The Mac reaches this box over ssh, and Rex's ssh
    # transport talks to that personal server.
    linger = true;
    extraGroups = [
      "wheel"
      "networkmanager"
    ];
    # RSA-4096 only. The published Ed25519 key is no longer in this list; it
    # stays canonical for the other consumers (agenix, the EC2 keypair,
    # mattrobenolt.com/id_ed25519.pub) but nothing on this box needs it.
    openssh.authorizedKeys.keys = [ sshKeys.mattRsa4096WithComment ];
  };

  environment = {
    systemPackages = with pkgs; [
      curl
      dig
      fd
      file
      git
      perl
      psmisc
      python3
      ripgrep
      strace
      vim
      wget
      zsh
    ];
  };

  security.sudo.wheelNeedsPassword = false;

  services = {
    getty.autologinUser = "matt";

    # Publish nixos.local (mDNS) so the Mac can drive remote rebuilds by
    # name (just desktop-check / desktop-apply).
    avahi = {
      enable = true;
      openFirewall = true;
      publish.enable = true;
      publish.addresses = true;
    };

    openssh = {
      enable = true;
      settings = {
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
        PermitRootLogin = "no";
      };
    };

    # Pure terminal host: no audio stack.
  };

  programs = {
    _1password.enable = true;

    zsh.enable = true;

    nix-ld = {
      enable = true;
      libraries = with pkgs; [
        xz
        openssl
      ];
    };
  };

  nixpkgs.config.allowUnfree = true;

  nix = {
    enable = true;
    settings = {
      extra-substituters = nixSettings.substituters;
      extra-trusted-public-keys = nixSettings.trustedPublicKeys;
      trusted-users = nixSettings.trustedUsers;
      experimental-features = [
        "nix-command"
        "flakes"
      ];
      download-buffer-size = nixSettings.downloadBufferSize;
      eval-cache = true;
    };

    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 14d";
    };
  };

  system.stateVersion = "26.05";
}
