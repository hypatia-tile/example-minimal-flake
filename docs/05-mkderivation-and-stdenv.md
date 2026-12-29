# 5. `mkDerivation` and the stdenv

So far we have studied *evaluation*: how Nix computes the value `pkgs.hello`.
This chapter connects evaluation to *building*. We compare the two local
packages:

- [`pkgs/greet-raw.nix`](../pkgs/greet-raw.nix) uses the `derivation`
  primitive directly.
- [`pkgs/greet-stdenv.nix`](../pkgs/greet-stdenv.nix) uses
  `stdenv.mkDerivation`.

and trace how the second one turns into the first.

## Level 0: `derivation`

`derivation` is built into Nix. It takes an attribute set with at least
`name`, `system` and `builder`, writes a **store derivation** (a `.drv`
file describing the build exactly), and returns an attribute set with
`drvPath`, `outPath` and the original attributes. Building means: in a
sandbox, run `builder` with `args`, with every attribute exported as an
environment variable, and expect it to create `$out`.

Look at what Nix recorded for `greet-raw`:

```console
$ nix derivation show .#greet-raw
…
  "builder": "/nix/store/…-bash-interactive-5.3p20/bin/bash",
  "args": [ "-c", "set -eu\n/nix/store/…-coreutils-9.12/bin/mkdir -p \"$out/bin\"\n…" ],
  "env": {
    "builder": "/nix/store/…-bash-interactive-5.3p20/bin/bash",
    "name": "greet-raw",
    "out": "/nix/store/…-greet-raw",
    "system": "x86_64-linux"
  },
…
```

That is the whole contract between Nix and nixpkgs. **Everything else
nixpkgs does, such as phases, compilers and setup hooks, is a convenience
built on top of `derivation`.** Interpolating `${bash}` and `${coreutils}`
into strings is what records them as `inputDrvs`, the build-time
dependencies.

## Level 1: `stdenv.mkDerivation`

Now the same for `greet-stdenv`:

```console
$ nix derivation show .#greet-stdenv
  "builder": "/nix/store/…-bash-5.3p20/bin/bash",
  "args": [ "-e", "/nix/store/…-source-stdenv.sh", "/nix/store/…-default-builder.sh" ],
  "env": { "buildInputs": "", "buildPhase": "…", "installPhase": "…",
           "nativeBuildInputs": "", "out": "…", "pname": "greet-stdenv",
           "src": "/nix/store/…-src", "stdenv": "/nix/store/…-stdenv-linux",
           "version": "0.1.0", … }
```

It is still a `derivation`. The builder is still bash. What changed is that
`mkDerivation` chose the builder and arguments for us and added many
environment variables. Let us find where.

### Evaluation: from `stdenv.mkDerivation` to `derivation`

Follow these locations in order:

1. **`stdenv.mkDerivation` is defined on the stdenv**:
   [`pkgs/stdenv/generic/default.nix`, L240](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/pkgs/stdenv/generic/default.nix#L240):
   `mkDerivation = mkDerivationFromStdenv stdenv;`. The stdenv passes
   itself in, so each stdenv (gcc, clang, cross, …) has its own
   `mkDerivation`.
2. **The public entry point**:
   [`make-derivation.nix`, L225](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/pkgs/stdenv/generic/make-derivation.nix#L225):
   ```nix
   mkDerivation = fnOrAttrs: makeDerivationExtensible (toFunction fnOrAttrs);
   ```
   A plain attribute set is turned into `finalAttrs: { … }`, so both styles
   of package file work.
3. **The fixed point over attributes**:
   [`makeDerivationExtensible`, L228–L311](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/pkgs/stdenv/generic/make-derivation.nix#L228-L311).
   `args = rattrs (args // { inherit finalPackage overrideAttrs; })` is
   `lib.fix` written out by hand (chapter 3), which is how `finalAttrs`
   works. `overrideAttrs` (chapter 4) is defined here, and the last line is
   `finalPackage = mkDerivationSimple overrideAttrs args;`.
4. **Turning attributes into derivation arguments**:
   [`makeDerivationArgument`, L377](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/pkgs/stdenv/generic/make-derivation.nix#L377).
   This long function is where most attributes you know are handled:
   - `nativeBuildInputs`, `buildInputs`, … (L399 onward) are sorted into
     the `deps*` lists by platform;
   - `name` is built from `pname` and `version`;
   - `builder = attrs.realBuilder or stdenvShell;` and `args` default to
     `defaultBuilderArgs`
     ([L130](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/pkgs/stdenv/generic/make-derivation.nix#L130)):
     `[ "-e" ./source-stdenv.sh ./default-builder.sh ]`. These are exactly
     the `builder` and `args` we saw in `nix derivation show`.
5. **Calling the primitive**:
   [`mkDerivationSimple`, L905](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/pkgs/stdenv/generic/make-derivation.nix#L905)
   checks `meta` (license, platforms, broken) with
   [`check-meta.nix`](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/pkgs/stdenv/generic/check-meta.nix),
   and ends with
   ```nix
   extendDerivation validity.handled ({ … passthru overrideAttrs meta … })
     (derivation (derivationArg // checkedEnv));
   ```
   ([L1015–L1071](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/pkgs/stdenv/generic/make-derivation.nix#L1015-L1071)).
   There it is: the builtin `derivation`. `extendDerivation` (in
   `lib/customisation.nix`) adds `meta`, `passthru` and `overrideAttrs` to
   the result. These attributes exist only in the Nix value; they are
   **not** part of the `.drv` file, which is why changing `meta.description`
   does not cause a rebuild.

### Build time: from `bash` to your `buildPhase`

When Nix builds the derivation, it runs:

```
bash -e source-stdenv.sh default-builder.sh
```

1. [`source-stdenv.sh`](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/pkgs/stdenv/generic/source-stdenv.sh)
   runs `source "$stdenv/setup"`. `$stdenv` is an environment variable
   pointing at the stdenv's store path, and `$stdenv/setup` is
   [`setup.sh`](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/pkgs/stdenv/generic/setup.sh)
   with a few variables prepended by
   [`builder.sh`](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/pkgs/stdenv/generic/builder.sh)
   when the stdenv itself was built. Sourcing it defines all the phase
   functions, sets up `PATH` from `nativeBuildInputs`, and runs the
   **setup hooks** of dependencies.
2. Then it sources its first argument,
   [`default-builder.sh`](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/pkgs/stdenv/generic/default-builder.sh),
   whose entire content is: `genericBuild`.
3. [`genericBuild`, setup.sh L1797](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/pkgs/stdenv/generic/setup.sh#L1797)
   calls [`definePhases`, L1777](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/pkgs/stdenv/generic/setup.sh#L1777),
   which builds the list
   `unpackPhase patchPhase configurePhase buildPhase checkPhase installPhase fixupPhase installCheckPhase distPhase`
   (plus any `preXPhases`/`postPhases`), and calls `runPhase` on each.
4. [`runPhase`, L1743](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/pkgs/stdenv/generic/setup.sh#L1743)
   contains the line that explains how our `buildPhase = '' … ''` works:
   ```bash
   # Evaluate the variable named $curPhase if it exists, otherwise the
   # function named $curPhase.
   eval "${!curPhase:-$curPhase}"
   ```
   Our `buildPhase` attribute became an environment variable called
   `buildPhase`, and a variable wins over the function of the same name.
   `runPhase` also skips phases based on `dontBuild`, `doCheck`, and so on,
   and `cd`s into `$sourceRoot` after `unpackPhase`.
5. The default phase functions are worth reading one by one:
   `unpackPhase` (L1301), `configurePhase` (L1428), `buildPhase` (L1511),
   `checkPhase` (L1535), `installPhase` (L1575), `fixupPhase` (L1610). The
   default `buildPhase`, for example, runs `make` if there is a Makefile and
   otherwise prints `no Makefile or custom buildPhase, doing nothing`.
   That is why `greet-stdenv.nix` had to provide its own.

Our phases call `runHook preBuild` and `runHook postBuild`. This keeps the
`preBuild`/`postBuild` hooks working, so users can still add steps with
`overrideAttrs`. Keep that convention whenever you replace a phase.

### Where does `$CC` come from?

`stdenv.cc` is not a bare `gcc`. It is a **wrapper** built from
[`pkgs/build-support/cc-wrapper/`](https://github.com/NixOS/nixpkgs/tree/08188e72276848880a783b2a36619fe3766f3173/pkgs/build-support/cc-wrapper).
Its `setup-hook.sh` exports `CC`, and `cc-wrapper.sh` injects include and
library paths for every dependency in `buildInputs`, plus hardening flags.
This is how a package finds headers without any `-I` flags in its own
build.

### Setup hooks change the phase list

Run `printPhases` in the build environment (next section) and you will see a
phase we never asked for: `updateAutotoolsGnuConfigScriptsPhase`. It comes
from a setup hook
(`pkgs/build-support/setup-hooks/update-autotools-gnu-config-scripts.sh`)
that the Linux stdenv includes by default (search for
`updateAutotoolsGnuConfigScriptsHook` in `pkgs/stdenv/linux/default.nix`). Setup hooks are the mechanism by
which a dependency (for example `cmake`, `meson` or `makeWrapper`) changes
how the packages that use it are built.

## Stepping through the phases yourself

`nix develop .#<package>` gives you the build environment of a package
*before* the build: the same variables and the same functions from
`setup.sh`. In an **empty** scratch directory:

```console
$ mkdir /tmp/greet && cd /tmp/greet
$ nix develop ~/path/to/example-minimal-flake#greet-stdenv
$ printPhases
unpackPhase patchPhase updateAutotoolsGnuConfigScriptsPhase configurePhase buildPhase …
$ type unpackPhase | head        # the default function from setup.sh
$ echo "$buildPhase"             # our override, as a variable
$ runPhase unpackPhase           # copies $src here and cd's into it
$ runPhase buildPhase
$ ./greet-stdenv
Hello from stdenv.mkDerivation (version 0.1.0)
```

Do not run `installPhase` without setting `out=$PWD/out` first, because
`$out` points into the read-only store.

## Exercises

1. Run `nix derivation show .#greet-raw` and `.#greet-stdenv` and list
   every environment variable the second has that the first does not. For
   five of them, find the line in `make-derivation.nix` that sets them.
2. Change `meta.description` in `greet-stdenv.nix` and run
   `nix eval .#greet-stdenv.drvPath` before and after. Then change
   `version`. Explain the difference using `extendDerivation`.
3. Delete the `buildPhase` from `greet-stdenv.nix` and build. Find the
   message `no Makefile or custom buildPhase` in `setup.sh`. Then add a
   `Makefile` to `src/` instead, and build again.
4. Build `hello` with `nix build .#hello-unchecked -L --rebuild` and read
   the log. Identify each `Running phase:` line and find the function it
   ran in `setup.sh`. Why does `checkPhase` not appear?
5. Rewrite `greet-raw.nix` so that it takes only `stdenv`, and uses
   `builder = stdenv.shell`, an attribute `stdenv = stdenv;` (so that
   `$stdenv` is set in the build), and
   `args = [ "-c" "source $stdenv/setup; mkdir -p $out/bin; …" ]`. Without
   `bash` and `coreutils` as inputs, where do `mkdir` and `chmod` come from
   now? You are halfway to `mkDerivation`: what would you need to add to get
   phases?
