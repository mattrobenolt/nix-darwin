# Shared system settings for every NixOS host. The macOS host does not import
# this file.
{
  pkgs,
  ...
}:
{
  # nixpkgs' default `nix` is nixVersions.stable, which lags upstream
  # support. Track the newest release instead.
  nix.package = pkgs.nixVersions.latest;

  # Send cores to systemd-coredump. Without this the kernel writes a `core`
  # file into the crashing process's working directory, which for a dev shell
  # is a git worktree. Cores land compressed in /var/lib/systemd/coredump and
  # stay reachable with coredumpctl.
  systemd.coredump.enable = true;

  # Interactive logins get no cores. Development happens in shells, and those
  # dumps are noise. Services keep their unlimited rlimit, so a crashing
  # daemon still lands in coredumpctl. The hard limit stays unlimited, so one
  # shell can opt back in with `ulimit -c unlimited`.
  security.pam.loginLimits = [
    {
      domain = "*";
      type = "soft";
      item = "core";
      value = "0";
    }
  ];

  # Remove these CAs from /etc/ssl/certs/ca-certificates.crt. Each name must
  # match the certificate's label in the NSS trust store, not its subject CN.
  #
  # Why: eMudhra's eight intermediate CA private keys were compromised
  # (reported 2026-10-17). The affected intermediates chain to these roots.
  # Blacklisting the roots blocks those chains on clients that do not process
  # revocation data. https://emudhra.we-have-a-problem.com/
  #
  # The eMudhra roots are gone from certdata as of NSS 3.131.1, so naming them
  # here fails the build: buildcatrust rejects a blocklist entry that matches
  # no certificate.
  security.pki.caCertificateBlacklist = [
    "Comodo AAA Services root"
  ];
}
