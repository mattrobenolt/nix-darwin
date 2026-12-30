{
  config,
  lib,
  inputs,
  pkgs,
  ...
}:

let
  # The Rex palette plugin ships with the leaf package, so the actions and the
  # binary that runs them always come from one version.
  leaf = inputs.mattware.packages.${pkgs.stdenv.hostPlatform.system}.leaf;
in
{
  # Rex (beta, superlogical.com) — the app embeds its own Rex server and
  # Ghostty's renderer. Keys and Lua are declarative via xdg.configFile
  # (reload with `rex config reload`); appearance has no config-file
  # surface at all — it lives in com.superlogical.rex defaults — so the
  # activation at the bottom owns the look, mapping the ghostty config
  # onto Rex key by key.
  xdg.configFile = {
    "rex/init.lua".text = ''
      -- Managed by home-manager (hosts/darwin/home/rex.nix).
      -- Ref: https://www.superlogical.com/rex/docs/reference/lua.md

      -- No resume.trust.pi override on purpose. Rex ships a pi rule that
      -- trusts `pi --session <uuid>` and keeps PI_CODING_AGENT_DIR. Pi 1.8
      -- reports the session ID when its file sits in the default session
      -- directory and the absolute path otherwise, so an override that only
      -- matched `rex.match.under("~/.pi/agent/sessions")` rejected every
      -- report (`no_rule`), and an untrusted record is never saved to resume.

      -- Skink reports `skink <absolute doc path>` (no flags), and Rex ships
      -- no rule for it, so every report hit `no_rule`. Under `/` trusts a
      -- document anywhere, not just under home. Matches
      -- hosts/nixos/home.nix.
      rex.set("resume.trust.skink", {
        command = { "skink", rex.match.under("/") },
      })

      -- Open the focused pane's working directory in Zed by running `zed .`
      -- in a block on the host that owns the session. That block runs where
      -- the session is, so on a Rex host the `zed` there is porthole's shim,
      -- which hands the path to this Mac's Zed over ssh. Config actions run
      -- on the client, so `rex.exec` would always exec on the Mac and give a
      -- local editor a remote path; `rex.exec.session` is the one that
      -- follows the session. `.` resolves on that side, so nothing here
      -- translates between machines.
      -- Unbound on purpose; bind it with
      --   rex.bind("cmd+shift+o", "open_in_zed")
      rex.action{
        name = "open_in_zed",
        title = "Open in Zed",
        description = "Run zed on the working directory of this pane, wherever the session lives",
        category = "Workspace",
        keywords = "editor project folder remote ssh",
        run = function(ctx, args)
          -- The block supplies the directory, so `.` is the pane's own.
          local r, err = rex.exec.session({ "zed", "." }, { block = ctx.block_id })
          if not r then error(err, 0) end
          if not r.ok then
            local out = r.output:gsub("%s+$", "")
            error("zed failed: " .. (out ~= "" and out or ("exit " .. tostring(r.code))), 0)
          end
          return { output = r.output }
        end,
      }

      -- Close every terminal pane in this session whose program has exited
      -- and been kept open. The terminal's process method reports last_exit
      -- once its own program exits; a running shell or command reports null.
      -- Unbound on purpose; run it with `rex do close_exited` or bind it with
      --   rex.bind("cmd+shift+w", "close_exited")
      rex.action{
        name = "close_exited",
        title = "Close Exited Panes",
        description = "Close every terminal pane in this session whose program has exited",
        category = "Workspace",
        keywords = "cleanup dead finished close exit",
        run = function(ctx, args)
          local terminal = "com.superlogical.terminal"
          local listing, err = rex.session.list_blocks{}
          if not listing then error(err, 0) end
          local closed, failed = {}, {}
          for _, b in ipairs(listing.blocks) do
            if b.creator_name == terminal then
              local p = rex.block.call(terminal, "process", { block_id = b.block_id })
              if p and p.last_exit ~= nil then
                local ok, cerr = rex.call("block.close", {
                  session_id = ctx.session_id,
                  block_id = b.block_id,
                })
                if ok then
                  table.insert(closed, b.block_id)
                else
                  table.insert(failed, { block_id = b.block_id, error = cerr })
                end
              end
            end
          end
          return { closed = closed, failed = failed }
        end,
      }

      -- leaf's Rex plugin: read a document in a pane, review diffs and pull
      -- requests, read aloud, ask an agent about a selection.
      --
      -- `leaf rex install` would write plugins/leaf/init.lua and append a
      -- marked block here instead. Home-manager owns both, and the managed
      -- block is deliberately absent from this file: leaf rewrites a
      -- `-- open: <what>` line inside that block every time a document
      -- opens, which cannot work under a store symlink. Without the block,
      -- leaf's own rewrite is a no-op and nothing fights activation. The
      -- cost is that Rex reloads the palette when leaf changes, not when a
      -- document opens.
      dofile((os.getenv("HOME") or "") .. "/.config/rex/plugins/leaf/init.lua").setup({
        bin = { "${leaf}/bin/leaf" },
      })
    '';

    # Shipped by the leaf package, so the palette and the binary match.
    "rex/plugins/leaf/init.lua".source = "${leaf}/share/leaf/rex/init.lua";

    # rex.on only works under `rex do`, never in init.lua, so tab labels
    # need this kept running in a spare block: rex do labels.lua --all
    "rex/labels.lua".text = ''
      -- Label each terminal with its working directory.
      rex.on("terminal.pwd_changed", function(ctx, ev)
        local dir = ev.pwd:match("([^/]+)/?$")
        rex.session.set_block_label{
          block_id = ctx.block_id,
          label    = dir,
        }
      end)
    '';

    # The exact theme JSON Rex's Ghostty importer wrote from
    # ghostty/Dracula (captured 2026-10-15, byte-identical object). The
    # activation feeds these bytes to Workspace.customThemes. Colors are
    # srgb floats; the readable hex source of truth is ghostty/Dracula,
    # which produced them.
    "rex/dracula-theme.json".text = ''
      [
        {
          "id": "custom-CC573C07-C54A-4A4B-89E9-5862B9BEF33D",
          "name": "Dracula",
          "appearance": "dark",
          "palette": {
            "selectionForeground": {
              "colorSpace": "srgb",
              "red": 1,
              "green": 1,
              "blue": 1,
              "alpha": 1
            },
            "paletteBase": {},
            "paletteHarmonious": true,
            "selectionBackground": {
              "colorSpace": "srgb",
              "red": 0.26666666666666666,
              "green": 0.2784313725490196,
              "blue": 0.35294117647058826,
              "alpha": 1
            },
            "cursor": {
              "colorSpace": "srgb",
              "red": 0.7333333333333333,
              "green": 0.7333333333333333,
              "blue": 0.7333333333333333,
              "alpha": 1
            },
            "ansi": [
              {
                "colorSpace": "srgb",
                "red": 0,
                "green": 0,
                "blue": 0,
                "alpha": 1
              },
              {
                "colorSpace": "srgb",
                "red": 1,
                "green": 0.3333333333333333,
                "blue": 0.3333333333333333,
                "alpha": 1
              },
              {
                "colorSpace": "srgb",
                "red": 0.3137254901960784,
                "green": 0.9803921568627451,
                "blue": 0.4823529411764706,
                "alpha": 1
              },
              {
                "colorSpace": "srgb",
                "red": 0.9450980392156862,
                "green": 0.9803921568627451,
                "blue": 0.5490196078431373,
                "alpha": 1
              },
              {
                "colorSpace": "srgb",
                "red": 0.7411764705882353,
                "green": 0.5764705882352941,
                "blue": 0.9764705882352941,
                "alpha": 1
              },
              {
                "colorSpace": "srgb",
                "red": 1,
                "green": 0.4745098039215686,
                "blue": 0.7764705882352941,
                "alpha": 1
              },
              {
                "colorSpace": "srgb",
                "red": 0.5450980392156862,
                "green": 0.9137254901960784,
                "blue": 0.9921568627450981,
                "alpha": 1
              },
              {
                "colorSpace": "srgb",
                "red": 0.7333333333333333,
                "green": 0.7333333333333333,
                "blue": 0.7333333333333333,
                "alpha": 1
              },
              {
                "colorSpace": "srgb",
                "red": 0.3333333333333333,
                "green": 0.3333333333333333,
                "blue": 0.3333333333333333,
                "alpha": 1
              },
              {
                "colorSpace": "srgb",
                "red": 1,
                "green": 0.3333333333333333,
                "blue": 0.3333333333333333,
                "alpha": 1
              },
              {
                "colorSpace": "srgb",
                "red": 0.3137254901960784,
                "green": 0.9803921568627451,
                "blue": 0.4823529411764706,
                "alpha": 1
              },
              {
                "colorSpace": "srgb",
                "red": 0.9450980392156862,
                "green": 0.9803921568627451,
                "blue": 0.5490196078431373,
                "alpha": 1
              },
              {
                "colorSpace": "srgb",
                "red": 0.7411764705882353,
                "green": 0.5764705882352941,
                "blue": 0.9764705882352941,
                "alpha": 1
              },
              {
                "colorSpace": "srgb",
                "red": 1,
                "green": 0.4745098039215686,
                "blue": 0.7764705882352941,
                "alpha": 1
              },
              {
                "colorSpace": "srgb",
                "red": 0.5450980392156862,
                "green": 0.9137254901960784,
                "blue": 0.9921568627450981,
                "alpha": 1
              },
              {
                "colorSpace": "srgb",
                "red": 1,
                "green": 1,
                "blue": 1,
                "alpha": 1
              }
            ],
            "paletteGenerate": true,
            "foreground": {
              "colorSpace": "srgb",
              "red": 0.9725490196078431,
              "green": 0.9725490196078431,
              "blue": 0.9490196078431372,
              "alpha": 1
            },
            "cursorText": {
              "colorSpace": "srgb",
              "red": 0.09803921568627451,
              "green": 0.10196078431372549,
              "blue": 0.1411764705882353,
              "alpha": 1
            },
            "paletteOverrides": {},
            "background": {
              "colorSpace": "srgb",
              "red": 0.09803921568627451,
              "green": 0.10196078431372549,
              "blue": 0.1411764705882353,
              "alpha": 1
            }
          },
          "source": {
            "ghosttyFile": {
              "fileName": "Dracula"
            }
          },
          "createdAt": 813826763.611004
        }
      ]
    '';
  };

  # Rex's Ghostty migration only searches ~/Library/Application
  # Support/com.mitchellh.ghostty (it misses the XDG path), so make our
  # home-managed config visible there. Ghostty itself never reads this
  # copy (XDG wins in its search order, identical content anyway).
  home.file = {
    "Library/Application Support/com.mitchellh.ghostty/config".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/.config/ghostty/config";
    # `config-file = ./Dracula` resolves relative to the config's location,
    # so the theme needs to resolve there too.
    "Library/Application Support/com.mitchellh.ghostty/Dracula".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/.config/ghostty/Dracula";
  };

  # Appearance. Rex keeps looks in com.superlogical.rex defaults, written
  # by its Settings UI; there is no config file for them. defaults write
  # is the only declarative route, including for keys the UI never
  # exposes (terminalCellHeightPercent). Managed keys revert UI changes
  # on the next `just apply`.
  home.activation.rexDefaults = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    # Activation runs without /usr/bin on PATH, so the macOS tools get
    # absolute paths.
    _rex() { /usr/bin/defaults write com.superlogical.rex "$@"; }
    _rex_hex() { /usr/bin/od -An -v -tx1 < "$1" | /usr/bin/tr -d ' \n'; }

    # Theme imported from ghostty/Dracula.
    _rex Workspace.darkThemeID -string custom-CC573C07-C54A-4A4B-89E9-5862B9BEF33D
    _rex Workspace.customThemes -data "$(_rex_hex ${config.xdg.configHome}/rex/dracula-theme.json)"

    # ghostty config equivalents.
    _rex Workspace.terminalFontName -string "Hack Nerd Font Mono Masked"  # font-family
    _rex Workspace.terminalFontPointSize -int 13                          # font-size
    _rex Workspace.terminalCellHeightPercent -int 10                      # adjust-cell-height = 10%
    _rex Workspace.terminalCursorStyle -string bar                        # cursor-style = bar
    _rex Workspace.terminalOptionKeyBehavior -string left                 # macos-option-as-alt = left
    _rex Workspace.terminalImproveTextContrast -bool false                # minimum-contrast = 1
  '';
}
