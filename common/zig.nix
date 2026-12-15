{
  # Zig keeps a per-project local cache (`.zig-cache`) plus a global one. Point
  # the local cache at the global root so every project shares one store, and a
  # single `rm -rf ~/.cache/zig` clears the whole pile. The cost is that a
  # poisoned build can no longer be fixed per project. The package store is a
  # sibling, not a child, so clearing caches never forces a re-download.
  home.sessionVariablesExtra = ''
    export ZIG_LOCAL_CACHE_DIR="$HOME/.cache/zig"
    export ZIG_LOCAL_PKG_DIR="$HOME/.cache/zig-pkg"
  '';
}
