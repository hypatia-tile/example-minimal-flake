{
  description = "A minimal flake for reading and tracing nixpkgs";

  # ---------------------------------------------------------------------------
  # Inputs
  # ---------------------------------------------------------------------------
  # One input, nothing else: no flake-utils, no flake-parts.
  # The exact revision is recorded in flake.lock; `nix flake update` moves it.
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  # ---------------------------------------------------------------------------
  # Outputs
  # ---------------------------------------------------------------------------
  # `outputs` is an ordinary Nix function. Nix calls it with:
  #   self    - this flake's own outputs plus its source (self.outPath)
  #   nixpkgs - the nixpkgs flake: its outputs (lib, legacyPackages, ...)
  #             plus `outPath`, the store path of the nixpkgs source tree.
  outputs =
    { self, nixpkgs }:
    let
      # The systems this flake supports. `nixpkgs.lib.genAttrs` turns a list
      # of names into an attribute set:
      #   genAttrs [ "a" "b" ] f  ==>  { a = f "a"; b = f "b"; }
      # (defined in nixpkgs: lib/attrsets.nix)
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f (pkgsFor system));

      # THE entry point into nixpkgs.
      #
      # `import nixpkgs` works because `nixpkgs` has an `outPath`, so it is
      # treated like the path of the nixpkgs source tree. Importing a
      # directory evaluates its default.nix, which is the start of the trace
      # described in docs/02-evaluating-nixpkgs.md.
      #
      # `config` and `overlays` are passed explicitly (and empty) so that
      # nothing outside this file can change the package set. Without them,
      # nixpkgs' impure.nix would look for ~/.config/nixpkgs/config.nix and
      # ~/.config/nixpkgs/overlays (ignored anyway in pure flake evaluation).
      #
      # Alternative you will often see: `nixpkgs.legacyPackages.${system}`.
      # It is the same call made once inside nixpkgs' own flake.nix.
      pkgsFor =
        system:
        import nixpkgs {
          inherit system;
          config = { };
          overlays = [ ];
        };
    in
    {
      # `nix build .#<name>` builds packages.<current system>.<name>.
      packages = forAllSystems (pkgs: {
        # Level 0: the `derivation` primitive built into Nix. No nixpkgs
        # machinery except two packages used as tools.
        greet-raw = pkgs.callPackage ./pkgs/greet-raw.nix { };

        # Level 1: stdenv.mkDerivation, the function almost every package in
        # nixpkgs is built with. Compiles a C file through the standard phases.
        greet-stdenv = pkgs.callPackage ./pkgs/greet-stdenv.nix { };

        # Level 2: a real nixpkgs package, unchanged...
        hello = pkgs.hello;

        # ...and the same package, overridden. See docs/04.
        hello-unchecked = pkgs.hello.overrideAttrs {
          pname = "hello-unchecked";
          doCheck = false;
        };

        default = self.packages.${pkgs.stdenv.hostPlatform.system}.greet-stdenv;
      });

      # `nix develop` enters devShells.<current system>.default.
      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell {
          packages = [
            pkgs.ripgrep # search the nixpkgs source
            pkgs.jq # read `nix derivation show` output
            pkgs.nix-tree # browse a package's dependency graph
          ];

          # Every attribute mkShell does not know becomes an environment
          # variable. `"${nixpkgs}"` is the store path of the exact nixpkgs
          # source this flake is locked to, so `cd $NIXPKGS` takes you there.
          NIXPKGS = "${nixpkgs}";
        };
      });
    };
}
