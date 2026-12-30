{
  # The package store is a sibling of the global cache, not a child, so clearing
  # caches never forces a re-download.
  home.sessionVariablesExtra = ''
    export ZIG_LOCAL_PKG_DIR="$HOME/.cache/zig-pkg"
  '';
}
