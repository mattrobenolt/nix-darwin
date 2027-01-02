{
  # Inputs live in .tack/pins.toml and .tack/pins.lock.json, not here: a flake
  # with no inputs lets tack fetch each pin itself. `tack update` rewrites the
  # lock; `tack look` shows drift.
  outputs =
    { self, ... }@args:
    let
      inputs = (import ./.tack) { overrides = args.tackOverrides or { }; };
      inherit (inputs)
        nixpkgs
        mattware
        nix-darwin
        home-manager
        llm-agents
        ;
      forAllSystems = nixpkgs.lib.genAttrs [
        "aarch64-darwin"
        "x86_64-linux"
        "aarch64-linux"
      ];
      llmAgentsRtkOverlay = final: _prev: {
        inherit (final.llm-agents) rtk;
      };
    in
    {
      formatter = forAllSystems (system: nixpkgs.legacyPackages.${system}.nixfmt-tree);

      devShells = forAllSystems (system: {
        default = nixpkgs.legacyPackages.${system}.mkShell {
          packages =
            with nixpkgs.legacyPackages.${system};
            [
              fd
              gum
              just
              lua5_4
              nixfmt
              # nixos-rebuild-ng propagates nixpkgs' default nix
              # (nixVersions.stable, which lags). Track the newest release.
              nixVersions.latest
              nixos-rebuild
              nushell
              opentofu
              awscli2
            ]
            ++ [
              # the nixpkgs attr doesn't exist under this name; use the input's
              # own package so CLI and module versions match.
              inputs.agenix.packages.${system}.default
              # pin management. Comes from the tack pin so the CLI matches the
              # resolver that wrote .tack/pins.lock.json.
              inputs.tack.packages.${system}.default
              # single Nix linter and language server; replaces statix and deadnix.
              inputs.nib.packages.${system}.default
            ];
          # Do not export GH_TOKEN here: it overrides gh's keyring/refresh and
          # snapshots a token whose lifetime can be 8 hours. Let tack pull
          # access-tokens from nix.conf itself (updated token fragment comes
          # from the host's gh-backed timer module).
          shellHook = ''
            export TACK_NIX_CONF_TOKENS=1
          '';
        };

      });
      # ============================================================================
      # macOS Systems (nix-darwin)
      # ============================================================================

      darwinConfigurations = {
        # Work MacBook Pro
        "Matts-MacBook-Pro" = nix-darwin.lib.darwinSystem {
          specialArgs = { inherit inputs mattware llm-agents; };
          modules = [
            # Shared config (common packages, settings)
            ./common.nix

            {
              nixpkgs.overlays = [
                llm-agents.overlays.shared-nixpkgs
                llmAgentsRtkOverlay
              ];
            }

            # Host-specific config
            ./hosts/darwin/work.nix

            # Set git commit hash for darwin-version
            {
              system.configurationRevision = self.rev or self.dirtyRev or null;
            }

            # home-manager integration
            home-manager.darwinModules.home-manager
            {
              home-manager = {
                useGlobalPkgs = true;
                useUserPackages = true;
                backupFileExtension = "backup";
                users.matt = import ./home.nix;
                extraSpecialArgs = { inherit inputs; };
                # Disable home-manager's nix management when system nix is disabled
                sharedModules = [
                  { nix.enable = false; }
                ];
              };
            }
          ];
        };
      };

      # ============================================================================
      # NixOS Systems
      # ============================================================================

      nixosConfigurations = {
        # EC2 agent box (aarch64-linux, playground account, us-west-2).
        # Infra lives in infra/launchpad/; bring-up runbook in
        # infra/launchpad/README.md.
        launchpad = nixpkgs.lib.nixosSystem {
          system = "aarch64-linux";
          specialArgs = { inherit inputs; };
          modules = [
            inputs.agenix.nixosModules.default
            inputs.z53.nixosModules.default
            inputs.rex.nixosModules.default
            inputs.ncro.nixosModules.default
            ./hosts/nixos/launchpad/default.nix

            {
              nixpkgs.overlays = [
                llm-agents.overlays.shared-nixpkgs
                mattware.overlays.default
                llmAgentsRtkOverlay
              ];
            }

            home-manager.nixosModules.home-manager
            {
              home-manager = {
                useGlobalPkgs = true;
                useUserPackages = true;
                # Agent tools write their own config files into HM-managed
                # paths; back up rather than fail activation.
                backupFileExtension = "backup";
                users.matt = import ./hosts/nixos/launchpad/home.nix;
                extraSpecialArgs = { inherit inputs; };
              };
            }
          ];
        };

        # OrbStack VM (aarch64-linux, shares filesystem with Mac)
        orbstack = nixpkgs.lib.nixosSystem {
          system = "aarch64-linux";
          modules = [
            ./hosts/nixos/orbstack/default.nix

            # Apply package overlays used by home-manager and system packages
            {
              nixpkgs.overlays = [
                llm-agents.overlays.shared-nixpkgs
                mattware.overlays.default
                llmAgentsRtkOverlay
              ];
            }

            home-manager.nixosModules.home-manager
            {
              home-manager = {
                useGlobalPkgs = true;
                useUserPackages = true;
                # Agent tools write their own config files into HM-managed
                # paths; back up rather than fail activation.
                backupFileExtension = "backup";
                users.matt = import ./hosts/nixos/orbstack/home.nix;
                extraSpecialArgs = { inherit inputs; };
              };
            }
          ];
        };

        # Desktop PC (x86_64-linux)
        nixos = nixpkgs.lib.nixosSystem {
          system = "x86_64-linux";
          specialArgs = { inherit inputs; };
          modules = [
            ./hosts/nixos/nixos/default.nix

            {
              nixpkgs.overlays = [
                llm-agents.overlays.shared-nixpkgs
                mattware.overlays.default
              ];
            }

            home-manager.nixosModules.home-manager
            {
              home-manager = {
                useGlobalPkgs = true;
                useUserPackages = true;
                # Without this, any file on the box that HM did not create
                # aborts the whole activation (eg. a hand-edited
                # ~/.config/gh/config.yml). Matches launchpad.
                backupFileExtension = "backup";
                users.matt = import ./hosts/nixos/nixos/home;
                extraSpecialArgs = { inherit inputs; };
              };
            }
          ];
        };
      };
    };
}
