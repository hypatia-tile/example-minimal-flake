# 2. From `import nixpkgs` to `pkgs`

In chapter 1 we wrote:

```nix
import nixpkgs { inherit system; config = { }; overlays = [ ]; }
```

This chapter follows that call through the nixpkgs source until it returns
the package set. Keep `$NIXPKGS` open in an editor (`nix develop`, then
`cd $NIXPKGS`) and read each file as we reach it.

Links point to the pinned revision
[`08188e72`](https://github.com/NixOS/nixpkgs/tree/08188e72276848880a783b2a36619fe3766f3173).

## The call chain at a glance

```
flake.nix (ours)            import nixpkgs { system; config; overlays; }
  │
  ▼
default.nix                 checks the Nix version, then:
  │                           import ./pkgs/top-level/impure.nix
  ▼
pkgs/top-level/impure.nix   fills in defaults that need the environment
  │                         (system, config, overlays), then:
  │                           import ./. args        (./ = pkgs/top-level)
  ▼
pkgs/top-level/default.nix  elaborates the platform, evaluates config,
  │                         asks pkgs/stdenv for a list of bootstrap stages,
  │                         and folds them with pkgs/stdenv/booter.nix
  ▼
pkgs/stdenv/booter.nix      calls pkgs/top-level/stage.nix once per stage
  │
  ▼
pkgs/top-level/stage.nix    builds ONE package set as a fixed point of
                            a list of overlays (all-packages.nix, by-name, …)
                            ─► this is `pkgs`
```

## Step 1: `default.nix`

[`default.nix`](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/default.nix)
is short. It checks that your Nix is new enough (using
`lib/minfeatures.nix`) and then does one thing:

```nix
import ./pkgs/top-level/impure.nix
```

Note what this returns: not a package set, but the **function** defined in
`impure.nix`. Our `{ system = …; … }` argument is applied to that function.

## Step 2: `pkgs/top-level/impure.nix`: defaults from the environment

[`impure.nix`](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/pkgs/top-level/impure.nix)
exists for the non-flake world. Its arguments all have defaults that read
the environment:

- `localSystem ? { system = args.system or builtins.currentSystem; }`.
  `builtins.currentSystem` is not available in pure flake evaluation, which
  is why a flake must always pass `system`.
- `config ?` reads `$NIXPKGS_CONFIG` or `~/.config/nixpkgs/config.nix`.
- `overlays ? import ./impure-overlays.nix`, which reads
  `~/.config/nixpkgs/overlays`.

Because we pass `config` and `overlays`, those defaults are never computed.
At the bottom, the file forwards everything to the *pure* entry point:

```nix
import ./. (removeAttrs args [ "system" ] // { inherit config overlays localSystem; })
```

`./.` here is `pkgs/top-level/`, so this imports
`pkgs/top-level/default.nix`. Notice that `system` has been turned into
`localSystem = { system = "x86_64-linux"; }`.

> **Takeaway.** `impure.nix` is the *only* place where nixpkgs looks at the
> environment. Everything after it is a pure function of its arguments.

## Step 3: `pkgs/top-level/default.nix`: setting up the stages

[`pkgs/top-level/default.nix`](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/pkgs/top-level/default.nix)
is the real entry point. Its header comment lists five steps, which
correspond to code as follows.

**Arguments** ([L21–L50](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/pkgs/top-level/default.nix#L21-L50)):
`localSystem`, `crossSystem`, `config`, `overlays`, `crossOverlays`,
`stdenvStages`. You can list them yourself:

```nix
builtins.attrNames (builtins.functionArgs (import "${inputs.nixpkgs}/pkgs/top-level/default.nix"))
```

**Platform elaboration** ([L119](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/pkgs/top-level/default.nix#L119)):
`lib.systems.elaborate` turns the short string `"x86_64-linux"` into a large
attribute set describing the platform: CPU, kernel, libc, `isLinux`,
`isDarwin`, and so on. Packages later read these as
`stdenv.hostPlatform.isLinux`. Read `lib/systems/default.nix` if you want to
see how.

**Config as a module system** ([L142–L168](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/pkgs/top-level/default.nix#L142-L168)):
`config` is evaluated by `lib.evalModules` against the options declared in
`pkgs/top-level/config.nix`. This is the same module system NixOS uses, so
declared options are type-checked: `config.allowUnfree = "yes"` fails with
"is not of type `boolean`". Undeclared options are still *accepted*, because
`config.nix` sets a `freeformType` (old code relies on reading arbitrary
`config.*` names); they only produce a warning when
`warnUndeclaredOptions = true`.

**`nixpkgsFun`** ([L195](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/pkgs/top-level/default.nix#L195)):
a function that re-imports nixpkgs with changed arguments. This is how
`pkgsCross.*`, `pkgsi686Linux` and `pkgs.extend` create whole new package
sets.

**Stages and booting** ([L199–L221](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/pkgs/top-level/default.nix#L199-L221)):

```nix
allPackages = newArgs: import ./stage.nix ({ inherit lib nixpkgsFun; } // newArgs);
boot        = import ../stdenv/booter.nix { inherit lib allPackages; };
stages      = stdenvStages { inherit lib localSystem crossSystem config overlays crossOverlays; };
fixedPoint  = boot stages;
```

These four lines are the heart of the file, so it pays to read them slowly.
`allPackages` is "make one package set". `stages` is a list of functions,
one per bootstrap step. `boot` threads them together, and `fixedPoint` is
the final package set that the file returns as `pkgs`.

## Step 4: `pkgs/stdenv/` and the bootstrap

Why stages at all? Every package is built with a C compiler, but the C
compiler is itself a package in nixpkgs. Nixpkgs breaks the cycle by
starting from a small set of prebuilt **bootstrap tools** (a tarball with
`gcc`, `bash`, `coreutils`, … downloaded as a fixed-output derivation) and
rebuilding the toolchain several times, each stage using the previous
stage's compiler.

`stdenvStages` defaults to
[`pkgs/stdenv/default.nix`](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/pkgs/stdenv/default.nix),
which picks a list of stages by platform: `./linux`, `./darwin`, `./cross`,
`./native`, …. On Linux, read
[`pkgs/stdenv/linux/default.nix`](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/pkgs/stdenv/linux/default.nix).
The long comment at its top explains each stage. The stages are named
`bootstrap-stage0` (in `stage0.nix`), `bootstrap-stage1`,
`bootstrap-stage-xgcc`, `bootstrap-stage2`, `bootstrap-stage3` and
`bootstrap-stage4`, followed by the final stage, which produces the `stdenv`
you use.

[`pkgs/stdenv/booter.nix`](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/pkgs/stdenv/booter.nix)
folds the list. Each stage receives the previous stage's package set and
returns arguments (chiefly a `stdenv`) for the next call to `stage.nix`. The
previous set stays reachable as `stdenv.__bootPackages`, which is handy for
exploring:

```nix
pkgs.stdenv.__bootPackages.stdenv.name
```

> **Reading tip.** The bootstrap is the hardest part of nixpkgs. On a first
> pass, accept that "booter.nix calls stage.nix several times and the last
> result is `pkgs`" and move on. Come back after chapter 5.

## Step 5: `pkgs/top-level/stage.nix`: one package set

[`stage.nix`](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/pkgs/top-level/stage.nix)
receives a `stdenv`, `config`, `overlays`, … and builds **one** package
set. The end of the file
([L356–L381](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/pkgs/top-level/stage.nix#L356-L381))
is the most important code in nixpkgs:

```nix
toFix = lib.foldl' (lib.flip lib.extends) (self: { }) (
  [
    stdenvBootstappingAndPlatforms
    stdenvAdapters
    trivialBuilders
    splice
    autoCalledPackages      # pkgs/by-name/**
    allPackages             # pkgs/top-level/all-packages.nix
    otherPackageSets
    aliases
    variants
    configOverrides
    internallyDisallowedAttrPathsOverlay
  ]
  ++ overlays               # <- the overlays WE pass in
  ++ [ stdenvOverrides ]
);
in
lib.fix toFix
```

Every item in the list is an **overlay**, a function `self: super: { … }`.
nixpkgs' own packages are added by overlays, and yours are just appended
after them. `lib.fix` then ties them together into one self-referential set.
How `extends` and `fix` work is the subject of chapter 3, and it is worth
understanding properly: almost every "how does X find Y?" question in
nixpkgs is answered by this fixed point.

Two of the overlays deserve a first look now:

- `autoCalledPackages` comes from
  [`by-name-overlay.nix`](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/pkgs/top-level/by-name-overlay.nix).
  It reads the directory tree `pkgs/by-name/<2 letters>/<name>/package.nix`
  and calls `self.callPackage` on every file. This is how `pkgs.hello`
  exists: there is no line `hello = …` anywhere, only the file
  `pkgs/by-name/he/hello/package.nix`.
- `allPackages` imports
  [`all-packages.nix`](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/pkgs/top-level/all-packages.nix),
  a very large attribute set written by hand. Packages that need special
  arguments, aliases between versions, or package sets (`python3Packages`,
  …) are defined here. For example, `mkShell` is defined at
  [L742](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/pkgs/top-level/all-packages.nix#L742).

## Laziness: why this is fast

All of this looks expensive. It is cheap because Nix is lazy. `lib.fix`
creates a set whose ~100 000 attribute *names* are known, but whose values
are unevaluated thunks. `pkgs.hello` forces only `hello`, its `stdenv`,
`fetchurl`, and what they need. The bootstrap stages are only evaluated as
far as the final `stdenv` requires.

## Exercises

1. Skip `default.nix` and `impure.nix` entirely. In `nix repl` (after
   `:lf .`), evaluate
   `(import "${inputs.nixpkgs}/pkgs/top-level/default.nix" { localSystem = { system = "x86_64-linux"; }; }).hello.drvPath`
   and compare it with `packages.x86_64-linux.hello.drvPath`. Why are they
   equal? Which arguments did `impure.nix` contribute in our flake's case?
2. Evaluate
   `(import inputs.nixpkgs { system = "x86_64-linux"; config.allowUnfree = "yes"; }).config.allowUnfree`.
   Read the error. Then try `config = { allowUnfre = true; warnUndeclaredOptions = true; }`
   and ask for `.hello.name`. Find `freeformType` and `warnUndeclaredOptions`
   in `pkgs/top-level/config.nix` to explain both results.
3. In `pkgs/top-level/stage.nix`, find `pkgsCross` and `extend`. Both call
   `nixpkgsFun`. What arguments do they change?
4. Find `hello` in `pkgs/by-name`. Then try `rg -n '^\s+hello\s*=' pkgs/top-level/all-packages.nix`.
   Why does the search find nothing?
