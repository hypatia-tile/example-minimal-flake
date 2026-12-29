# example-minimal-flake

A deliberately small Nix flake for learning how **nixpkgs works internally**.
It uses one input (`nixpkgs`) and no helper libraries. Every line of
`flake.nix` is commented, so you can follow each value from this repository
into the nixpkgs source and back.

The accompanying documentation in [`docs/`](docs/) is a self-study course: it
explains the setup, the mechanisms underneath it, and which nixpkgs files to
read, in which order.

## Quick start

```sh
nix flake show                 # what this flake provides
nix build .#greet-raw          # level 0: a raw `derivation`
nix build .#greet-stdenv       # level 1: stdenv.mkDerivation
nix run   .#hello              # level 2: a real nixpkgs package
nix run   .#hello-unchecked    #          ... and an overridden copy of it
nix develop                    # a shell with $NIXPKGS pointing at the locked nixpkgs source
```

Inside `nix develop`, `cd $NIXPKGS` takes you to the **exact** nixpkgs source
this flake is locked to. All file paths in the documentation are relative to
that directory.

## Repository layout

```
flake.nix               the flake: inputs, the `import nixpkgs` call, outputs
flake.lock              the pinned nixpkgs revision
pkgs/greet-raw.nix      a package written with the `derivation` primitive
pkgs/greet-stdenv.nix   the same idea, written with stdenv.mkDerivation
src/greet.c             the C source that greet-stdenv compiles
docs/                   the course
```

## The course

Read the chapters in order. Each one ends with exercises.

| # | Chapter | Main nixpkgs files |
|---|---------|--------------------|
| 1 | [The flake, line by line](docs/01-the-flake.md) | `flake.nix` (of nixpkgs) |
| 2 | [From `import nixpkgs` to `pkgs`](docs/02-evaluating-nixpkgs.md) | `default.nix`, `pkgs/top-level/{impure,default,stage}.nix`, `pkgs/stdenv/` |
| 3 | [Fixed points and overlays](docs/03-fixed-points-and-overlays.md) | `lib/fixed-points.nix`, `pkgs/top-level/stage.nix`, `pkgs/top-level/by-name-overlay.nix` |
| 4 | [`callPackage` and overriding](docs/04-callpackage-and-overriding.md) | `lib/customisation.nix`, `pkgs/top-level/splice.nix` |
| 5 | [`mkDerivation` and the stdenv](docs/05-mkderivation-and-stdenv.md) | `pkgs/stdenv/generic/{make-derivation.nix,setup.sh}` |
| 6 | [Tracing toolkit](docs/06-tracing-toolkit.md) | — (techniques) |
| 7 | [Study plan and further reading](docs/07-study-plan.md) | everything above, plus what comes next |

## About the pinned revision

The documentation was written against nixpkgs revision
[`08188e72`](https://github.com/NixOS/nixpkgs/tree/08188e72276848880a783b2a36619fe3766f3173)
(nixos-unstable, 2026-12-26), the revision in `flake.lock`. Line numbers and
links refer to that revision. If you run `nix flake update`, line numbers will
drift; every reference therefore also names a function or attribute you can
search for with `rg` in `$NIXPKGS`.
