{ lib }:

# matt's SSH public keys, sourced from https://mattrobenolt.com/id_ed25519.pub
# and /id_rsa.pub (mirrors github.com/mattrobenolt.keys). The URLs are the
# canonical records;
# the sha256 pins content, so rotating the key means updating the hash here
# (eval fails loudly on mismatch, it never silently swaps keys).
let
  raw = lib.strings.trim (
    builtins.readFile (
      builtins.fetchurl {
        url = "https://mattrobenolt.com/id_ed25519.pub";
        sha256 = "sha256-seWKBEqvkd+YNtWUJjLkuR69SNDQ+3H1JayfbzTrB2M=";
      }
    )
  );
  # RSA-4096 daily key, generated 2026-12, private half in 1Password. It is
  # additive to mattMain rather than a replacement: the tooling that pins the
  # Ed25519 key (the published URL, the EC2 keypair, the agenix recipient)
  # all stay on it. This literal is the source of truth because there is no
  # published RSA counterpart to the id_ed25519.pub URL yet.
  #
  # Why it exists: the NSA advisory excludes 256-bit ECC (Ed25519 included)
  # while treating RSA-3072+ as an acceptable interim. 1Password only holds
  # Ed25519 and RSA, so RSA-4096 is the strongest key that can live in the
  # agent.
  rsa4096 = lib.strings.trim (
    builtins.readFile (
      builtins.fetchurl {
        url = "https://mattrobenolt.com/id_rsa.pub";
        sha256 = "sha256-1P3u7xlJRrjX2/9lE0YSKftFJx2Ilq6105TbWe50mUU=";
      }
    )
  );

  # The launchpad box's own keypair (GitHub auth + signing key; the private
  # half is secrets/launchpad-id-rsa4096.age, see hosts/nixos/launchpad/).
  # RSA-4096 since 2026-12; the box has no ssh agent, so git and ssh use the
  # key file directly.
  launchpad = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQC5/Iq4BQbZA7vMkYUvRXUNpB/jUxd8Zffd5NeJwZMH4fzGiT+YaRWOkJGbPu/puhgIzYpPDo2IHWwMlyasjetfWr32HgDGDBmFWPaQ8akpiQcGPKDnxK4RS+Bb4Cf3fY+1j+WuBth38u3VKuZxZOlOM4wDJZ3D2qrjhIjIjx6zsJk27HQrCf2HDBKecIIQZGtY5sxcO99Ox+hqxTdqQ2MA002Cj99zKBOPjWSdV99hGU2GGcS4i+T2Z9BmNMzIJf2CmlA8aucSYUT9+nn2bHAotFiK4z8RmNlGb1VqrCMQ4qe5b2K9SH/XX3+ThWcGN7RCt7iu6ltVcPpBGgpxga6ze1DAjL/T18eOb5uce2qYNCf0YTE5ArZDEys2dDUtlLKfRJwqxpM3b2Y563IZ+pdLVQx5f0w2KyHXe5ygYHa+MrnNAgH/IpP0Ueop6d1s5Gb1TgGUE2rUGhv5+FQzKRubWrhLWFKwU/6KpJQh2zDVWYUxpUt7DPaDShYR3SzkOlz1DLBsLNpgvVxtc6enxerKCQkV08E5xgmrFTWwp4amlsjc2sQGbI7bOrtJ9++swN6vCCEqs0xKnNT/VRESmIlrPj8+5zeSK7dzLNCIYL/YS3xSI5qGBVjj8JvUUMEXABKE0v7gQ0L//e6KWvxxMIEiekXESpz+c95QLwFuIkf5hQ== launchpad@rsa4096-2026-12";

  # The launchpad key's Ed25519 predecessor, retired 2026-12. Verification
  # only: listed in allowed_signers so commits the box signed before the
  # rotation still verify. Authorized nowhere.
  launchpadLegacyEd25519 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAII13XL4pqymylPqF41vFZP74+91X5O017M/Tu7Jb6MR3 matt@launchpad";

  # "ssh-ed25519 AAAA... comment" -> bare "algo base64" (some consumers,
  # e.g. git user.signingKey, don't want the comment).
  bare = key: builtins.concatStringsSep " " (lib.lists.take 2 (lib.strings.splitString " " key));
in
{
  mattMain = bare raw;
  mattMainWithComment = raw;
  mattRsa4096 = bare rsa4096;
  mattRsa4096WithComment = rsa4096;
  launchpadMain = bare launchpad;
  launchpadMainWithComment = launchpad;
  launchpadLegacy = bare launchpadLegacyEd25519;
}
