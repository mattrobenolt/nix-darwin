{
  pkgs,
  inputs,
  lib,
  ...
}:

let
  mbx = inputs.mbx.packages.${pkgs.stdenv.hostPlatform.system}.mbx;
in
{
  # The flake puts the Cargo shim in libexec/mbx so installing the package
  # does not shadow cargo. Put the shim first on PATH without replacing the
  # package's bin/mbx entrypoint.
  home = {
    packages = [ mbx ];
    sessionPath = lib.mkBefore [ "${mbx}/libexec/mbx" ];
  };
}
