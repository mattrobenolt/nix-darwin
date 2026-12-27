{ pkgs, lib, ... }:

{
  programs = {
    delta = {
      enable = true;

      # Write the [delta] section into git config and install plain delta,
      # instead of the default wrapper that injects --config. The wrapper is
      # shadowed by any delta earlier on PATH, and it breaks `delta --tui`,
      # which has to be delta's first argument.
      enableGitIntegration = true;

      options = {
        # Delta's built-in features are line-numbers, side-by-side, navigate
        # and hyperlinks. Unknown names pass through silently, so a typo here
        # costs nothing and does nothing.
        #
        # navigate is deliberately absent. Delta primes less's n/N through a
        # search regex anchored with ^, and every styled line starts with a
        # color escape, so the pattern never matches. A manual `/Δ` search works
        # and is remembered for the rest of the session, which is enough.
        features = "line-numbers hyperlinks";
        syntax-theme = "Dracula";
        true-color = "always";

        # No mouse flag. less enables button-drag tracking (DEC 1002) whenever
        # any mouse feature is on, including --emouse=vscroll, so there is no
        # wheel-only mode: any mouse support means a Shift-drag to select text.
        # With reporting off, less keeps its output in the normal screen buffer,
        # so the terminal's own scrollback handles the wheel and drag-select
        # works as usual.
        pager = "${pkgs.less}/bin/less --mouse -RF";

        # Side-by-side, decided per hunk: hunks that both remove and add lines
        # are split into two panels, while add-only and remove-only hunks stay
        # single column at full width. Below 140 columns everything falls back
        # to unified. Both the width threshold and the per-hunk logic are delta
        # built-ins; there is no wrapper involved.
        side-by-side = "hunk,140";

        # One number column instead of delta's default pair. The left column
        # repeats the old line number, which is noise when reading a patch.
        line-numbers-left-format = "";
        line-numbers-right-format = "{np:>4}│";

        # Diff colors sampled from Zed's dark theme: muted bands for changed
        # lines, a slightly brighter band only for the words that changed.
        # Anything more saturated is what made hunk hard to look at.
        minus-style = "syntax #32222a";
        minus-emph-style = "syntax #4a3d43";
        plus-style = "syntax #283532";
        plus-emph-style = "syntax #424d4a";
        zero-style = "syntax";
        minus-empty-line-marker-style = "#32222a";
        plus-empty-line-marker-style = "#283532";

        # The glyphs shown before file paths. `/Δ` is how you get file-to-file
        # jumps in less, so the modified label is set explicitly.
        file-modified-label = "Δ";
        file-added-label = "added";
        file-removed-label = "removed";
        file-renamed-label = "renamed";

        # git blame. The defaults are #000000/#222222/#444444, which on a dark
        # theme is invisible: near-black bands and an unstyled metadata column,
        # so blame reads as plain text. The palette cycles per commit; these
        # sit a few steps above the background so consecutive commits separate.
        blame-palette = "#282a36 #2f3244 #363a52";
        blame-format = "{timestamp:<12} {author:<14.14} {commit:<7}";
        blame-timestamp-output-format = "%Y-%m-%d";
        blame-separator-style = "#6272a4";

        # Chrome. One accent on the file name, everything else neutral, so the
        # colored part of the screen stays the diff itself.
        #
        # Delta 0.25 removed the TUI-only `diffstat` word from file-style. The
        # TUI now folds each file to its `git diff --stat` row by default; see
        # file-folded-style under git.settings.delta below.
        file-style = "bold #bd93f9";
        commit-decoration-style = "#bd93f9 ul";

        # Density. Delta's defaults frame every file with a full-width rule and
        # every hunk with a three-line box, which costs about eight rows before
        # the first line of a file. Both are gone: a blank line already
        # separates hunks, and the line numbers already say where you are.
        file-decoration-style = "none";
        hunk-header-style = "omit";
        line-numbers-minus-style = "#6272a4";
        line-numbers-plus-style = "#6272a4";
        line-numbers-zero-style = "#44475a";
        whitespace-error-style = "#ff5555 reverse";
      };
    };

    # TUI pager, on trial. --tui has to be delta's first argument, so it cannot
    # live in the [delta] section; it belongs in the pager commands. The module
    # writes those keys itself, hence mkForce. --quit-if-one-screen keeps diffs
    # that fit on one screen behaving like less -F: print and exit.
    # `git -c pager.diff=delta diff` gives the plain renderer for comparison.
    #
    # blame as a pager renders the same view, but has no commit navigation:
    # gitu only maps a line to its commit when it runs git itself, which is the
    # `delta --tui blame <file>` subcommand, not a piped patch. So this keeps
    # --quit-if-one-screen and is a nicer renderer, nothing more.
    git.iniContent.pager = {
      diff = lib.mkForce "${lib.getExe pkgs.delta} --tui";
      log = lib.mkForce "${lib.getExe pkgs.delta} --tui";
      show = lib.mkForce "${lib.getExe pkgs.delta} --tui";
      blame = lib.mkForce "${lib.getExe pkgs.delta} --tui";
    };

    # The TUI's own settings. Since 0.22 they live in [delta] beside delta's
    # options, and any [delta-tui] key is now a hard error that stops the TUI
    # from starting. Names are gitu's config paths with dashes for underscores;
    # view and feature-key are lists because git repeats the key per item.
    # `delta --tui --migrate-old-config` prints this translation itself.
    git.settings.delta = {
      # Where the TUI finds difftastic, so the dependency is a store path here
      # and not a `difft` that happens to be on PATH. The TUI runs it with
      # `--display=json`; without it the `difftastic` feature does nothing.
      difftastic-command = lib.getExe pkgs.difftastic;

      # Folded files show their `git diff --stat` row, not delta's file header.
      # This is the 0.25 default and the replacement for the old
      # `file-style = "diffstat ..."`, which 0.25 rejects.
      file-folded-style = "diffstat";

      # The TUI owns the screen, so mouse reporting costs nothing that plain
      # less was keeping: the wheel scrolls, a click selects, a second folds.
      mouse-support = true;
      mouse-scroll-lines = 3;

      # gitu's own chrome, in the same Dracula tones as the diff.
      cursor-style = "bold #bd93f9";
      section-header-style = "bold #8be9fd";
      hash-style = "#f1fa8c";

      # Views re-run the git command the screen is showing with an extra
      # argument, so these read the same patch with word-level diffs or with
      # whitespace ignored. `left` goes back to the unmodified view.
      view = [
        "word-diff {command} --word-diff"
        "ignore-whitespace {command} -w"
      ];

      # Keys for the H menu. Setting this replaces the defaults rather than
      # adding to them, so side-by-side and line-numbers are restated.
      # difftastic is TUI-only: the TUI runs `difft` on each file and feeds its
      # JSON to delta, which needs file contents from git, so the plain pager
      # cannot do it. Toggle per view; do not put it in `features`.
      feature-key = [
        "side-by-side S"
        "line-numbers L"
        "ignore-whitespace i"
        "difftastic D"
      ];
    };
  };
}
