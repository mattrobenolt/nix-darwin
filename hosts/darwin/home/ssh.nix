_:

{
  programs.ssh = {
    enable = true;
    enableDefaultConfig = false;

    # Rex owns ~/.config/rex/ssh_config (written by `rex terminfo setup`,
    # rewritten by Rex, so it stays out of this file). The Include must stay
    # above any SetEnv: ssh keeps the first one it sees. The guard downgrades
    # TERM=xterm-rex to xterm-256color for hosts without the terminfo entry.
    # Remove with `rex terminfo remove`.
    includes = [
      "~/.config/rex/ssh_config"
      # Include OrbStack SSH config
      "~/.orbstack/ssh/config"
    ];

    settings = {
      # Global settings for all hosts
      "*" = {
        AddKeysToAgent = "yes";
        # No UseKeychain here: nixpkgs' OpenSSH rejects it, and Pi Roam's ssh
        # passes -o IgnoreUnknown=KnownHostsCommand, which wins over the
        # config's IgnoreUnknown. Auth goes through the 1Password IdentityAgent
        # either way, so UseKeychain did nothing.
        IdentityAgent = "\"~/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock\"";
      };

      # Diskstation - password auth only
      "diskstation.local" = {
        PubkeyAuthentication = "no";
        PreferredAuthentications = "password";
      };

      # GitHub
      "github.com" = {
        User = "git";
      };

      # Personal server
      "robenolt.com" = {
        User = "m";
      };

      # Desktop PC
      "nixos.local" = {
        User = "matt";
        ForwardAgent = true;
      };

      "launchpad" = {
        # MagicDNS over the tailnet; the security group no longer opens 22/tcp.
        HostName = "launchpad.tail45c3.ts.net";
        User = "matt";
      };

      # Break-glass: public IP still assigned (EIP), but 22/tcp is closed at the
      # SG. Needs an SG change or SSM before it connects.
      "launchpad-eip" = {
        HostName = "52.25.100.5";
        User = "matt";
      };
    };
  };
}
