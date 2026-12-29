# 7. Study plan and further reading

This chapter turns the course into a reading schedule. Each session is
meant to take one to two hours: read the listed files with the chapter
open, do the exercises, and write down anything you could not explain. Tick
the boxes as you go.

## Part A: the path this flake exercises

These are the files on the path from `flake.nix` to a built `greet-stdenv`,
in the order evaluation reaches them. Read them in this order on your first
pass.

### Session 1: flakes and the entry point (chapter 1, 2)

- [ ] `flake.nix` (this repository), every comment
- [ ] `$NIXPKGS/flake.nix`: find `lib`, `legacyPackages`, `nixosModules`
- [ ] `$NIXPKGS/default.nix`
- [ ] `$NIXPKGS/pkgs/top-level/impure.nix`
- [ ] Exercises in chapter 1

### Session 2: the top level (chapter 2)

- [ ] `pkgs/top-level/default.nix`, all of it; it is short
- [ ] `pkgs/top-level/config.nix`: skim the option list
- [ ] `lib/systems/default.nix`: only `elaborate`
- [ ] Exercises in chapter 2

### Session 3: fixed points (chapter 3)

- [ ] `lib/fixed-points.nix`: `fix`, `extends`, `composeExtensions`,
      `composeManyExtensions`, `makeExtensible`
- [ ] `pkgs/top-level/stage.nix`: the `toFix` list and every overlay in it
- [ ] `pkgs/top-level/by-name-overlay.nix`
- [ ] `pkgs/by-name/README.md`: the conventions for `pkgs/by-name`
- [ ] Exercises in chapter 3, especially exercise 3 (an overlay in this
      flake)

### Session 4: `callPackage` (chapter 4)

- [ ] `lib/customisation.nix`: `callPackageWith`, `makeOverridable`,
      `extendDerivation`, `makeScope`
- [ ] `pkgs/top-level/splice.nix`: `callPackage`, `newScope`; skip
      splicing itself for now
- [ ] `pkgs/top-level/all-packages.nix`: read the first 200 lines and search
      for three packages you use
- [ ] Exercises in chapter 4

### Session 5: `mkDerivation`, evaluation side (chapter 5)

- [ ] `pkgs/stdenv/generic/default.nix`: what a stdenv *is* as a value
- [ ] `pkgs/stdenv/generic/make-derivation.nix`: `mkDerivation`,
      `makeDerivationExtensible`, `makeDerivationArgument`,
      `mkDerivationSimple`, in that order
- [ ] `pkgs/stdenv/generic/check-meta.nix`: `allowUnfree`, `broken`,
      `platforms`
- [ ] Exercises 1–2 in chapter 5

### Session 6: `mkDerivation`, build side (chapter 5)

- [ ] `pkgs/stdenv/generic/builder.sh`, `source-stdenv.sh`,
      `default-builder.sh`
- [ ] `pkgs/stdenv/generic/setup.sh`: `genericBuild`, `definePhases`,
      `runPhase`, every `*Phase` function, `runHook`, and how
      `nativeBuildInputs` reach `PATH` (search for `findInputs` and
      `addToSearchPath`)
- [ ] `pkgs/build-support/cc-wrapper/setup-hook.sh` and `cc-wrapper.sh`
- [ ] Exercises 3–5 in chapter 5, by stepping through phases in
      `nix develop .#greet-stdenv`

### Session 7: the bootstrap (chapter 2, revisited)

- [ ] `pkgs/stdenv/default.nix`
- [ ] `pkgs/stdenv/booter.nix`: `dfold` and `folder`
- [ ] `pkgs/stdenv/linux/default.nix`: the comment at the top, then each
      stage; `pkgs/stdenv/linux/stage0.nix`
- [ ] In `nix repl`: walk `pkgs.stdenv.__bootPackages` back through the
      stages and print `stdenv.cc.name` at each one

## Part B: where to go next

After Part A you can read almost any package. The following areas build on
it, and each is a self-contained next step.

| Topic | Start reading | Prerequisite |
|---|---|---|
| Trivial builders (`writeShellScriptBin`, `runCommand`, `symlinkJoin`) | `pkgs/build-support/trivial-builders/default.nix` | sessions 4–6 |
| Fetchers and fixed-output derivations | `pkgs/build-support/fetchurl/`, `fetchgit/`, `fetchFromGitHub` | session 6 |
| Setup hooks (`makeWrapper`, `cmake`, `autoreconfHook`) | `pkgs/build-support/setup-hooks/` | session 6 |
| `mkShell` and `nix develop` | `pkgs/build-support/mkshell/default.nix` | session 5 |
| Language ecosystems | `pkgs/development/interpreters/python/`, `pkgs/development/haskell-modules/`, `pkgs/build-support/rust/` | session 4 (`makeScope`) |
| Cross-compilation and splicing | `pkgs/top-level/splice.nix`, `pkgs/stdenv/cross/`, the manual's "Cross-compilation" chapter | sessions 4, 7 |
| The module system (NixOS) | `lib/modules.nix`, `lib/types.nix`, `nixos/lib/eval-config.nix` | session 2 (`config.nix` already uses it) |

## Reference material

The source is the ground truth, but these explain the design behind it:

- **Nixpkgs manual**: <https://nixos.org/manual/nixpkgs/unstable/>.
  Chapters "The Standard Environment", "Overlays" and "Overriding" match
  chapters 3–5 here.
- **Nix manual**, the `derivation` builtin and the store:
  <https://nix.dev/manual/nix/latest/language/derivations>.
- **nix.dev tutorials**: <https://nix.dev/tutorials/>.
- **Nix Pills**: <https://nixos.org/guides/nix-pills/>. They are older and
  predate flakes, `pkgs/by-name` and `finalAttrs`, but pills 12–20
  (`callPackage`, overrides, `stdenv`, setup hooks) build the same ideas
  from scratch, and pair well with chapters 4–5.
- `lib` function reference with search: <https://noogle.dev/>.

## Keeping this course in sync

The documentation cites revision `08188e72`. When you update the lock file:

1. `nix flake update && nix flake check`
2. Re-run the commands in chapter 6, "Question 1" for the functions cited
   here (`unsafeGetAttrPos`, `rg -n '^\s*<name>\s*='`) to find their new
   lines.
3. Treat any function that has moved or changed as a reading exercise:
   `git log -L :<function>:<file>` in a nixpkgs clone shows how it got
   there.
