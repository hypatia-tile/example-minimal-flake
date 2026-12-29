# 4. `callPackage` and overriding

Every package file in nixpkgs, and both files in this repository's `pkgs/`,
starts with a function header such as:

```nix
{ stdenv, bash, coreutils }:
```

Nobody calls these functions with a hand-written argument set. `callPackage`
fills in the arguments from the package set, and wraps the result so that
it can be overridden afterwards. This chapter reads both halves of that.

Main file:
[`lib/customisation.nix`](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/lib/customisation.nix).

## Where `pkgs.callPackage` is defined

Ask Nix:

```nix
nix-repl> builtins.unsafeGetAttrPos "callPackage" pkgs
{ column = 3; file = "…/pkgs/top-level/splice.nix"; line = 120; }
```

[`pkgs/top-level/splice.nix`, L117–L124](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/pkgs/top-level/splice.nix#L117-L124):

```nix
callPackage = pkgs.newScope { };
newScope = extra: lib.callPackageWith (pkgsForCall // extra);
```

So `pkgs.callPackage` is `lib.callPackageWith pkgsForCall`, where
`pkgsForCall` is the package set itself. When cross-compiling, it is a
"spliced" variant of the package set that knows, for each package, whether
you need the build-platform or the host-platform version; ignore this until
you study cross-compilation. `splice` is one of the overlays listed in
`stage.nix` (chapter 3), which is how `callPackage` ends up as an attribute
of `pkgs`.

## `lib.callPackageWith`

[Source, L271](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/lib/customisation.nix#L271).
Without the error-message helper, the code is:

```nix
callPackageWith = autoArgs: fn: args:
  let
    f       = if isFunction fn then fn else import fn;
    fargs   = functionArgs f;
    allArgs = intersectAttrs fargs autoArgs // args;
    unpassedArgs = removeAttrs fargs (attrNames allArgs);
  in
  if unpassedArgs == { } || all (value: value) (attrValues unpassedArgs)
  then makeOverridable f allArgs
  else abort (makeErrorMessage …);
```

Here is what happens, line by line, for our
`pkgs.callPackage ./pkgs/greet-raw.nix { }`:

1. `fn` is a path, so it is `import`ed. Now `f` is the function in
   `greet-raw.nix`.
2. `builtins.functionArgs f` reads the function header **without calling
   it**:
   ```nix
   nix-repl> builtins.functionArgs (import ./pkgs/greet-raw.nix)
   { bash = false; coreutils = false; stdenv = false; }
   ```
   `false` means "no default value".
3. `intersectAttrs fargs autoArgs` picks out of `pkgs` exactly those
   attributes the function asks for: `pkgs.bash`, `pkgs.coreutils`,
   `pkgs.stdenv`. Then `// args` lets the explicit `{ }` (the second
   argument to `callPackage`) win.
4. If an argument without a default is still missing, it aborts with a
   helpful message. Try it:
   ```nix
   nix-repl> pkgs.callPackage ({ helo }: helo) { }
   error: … Function called without required argument "helo" at <unknown location>,
          did you mean "halo", "hello" or "helm"?
   ```
5. Otherwise it returns `makeOverridable f allArgs`.

This is dependency injection by argument name. It is also why the
attribute name in `pkgs` and the argument name in a package file must
match.

## `lib.makeOverridable` and `.override`

[Source, L151](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/lib/customisation.nix#L151).
`makeOverridable f origArgs` calls `f origArgs` and, if the result is an
attribute set (a derivation is one), adds:

- `override`: a function that calls `f` again with `origArgs // newArgs`;
- `overrideDerivation`: the legacy, low-level variant (avoid it);
- `overrideAttrs`: re-wrapped so that `override` still exists on its result.

So `.override` changes **the arguments `callPackage` passed in**, that is,
the package's *dependencies*:

```nix
nix-repl> (pkgs.hello.override { stdenv = pkgs.clangStdenv; }).stdenv.cc.name
"clang-wrapper-23.1.7"
```

A detail worth seeing once: `override` is not a plain function, but a
*functor*: an attribute set with `__functor` and `__functionArgs`. This lets
it carry the original function's argument names:

```nix
nix-repl> builtins.isFunction pkgs.hello.override
false
nix-repl> pkgs.hello.override.__functionArgs
{ callPackage = false; fetchurl = false; gettext = false; hello = false; … }
```

## `overrideAttrs`: a different layer

`overrideAttrs` does **not** come from `lib/customisation.nix`. It is
created by `stdenv.mkDerivation` in
[`make-derivation.nix`, `makeDerivationExtensible`, L228](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/pkgs/stdenv/generic/make-derivation.nix#L228),
and it changes **the attributes passed to `mkDerivation`**: `pname`,
`src`, `patches`, `doCheck`, phases, and so on.

| | `.override` | `.overrideAttrs` |
|---|---|---|
| changes | arguments of the package *function* | arguments of `mkDerivation` |
| typical use | swap a dependency, toggle a feature flag argument | add a patch, change a phase, disable tests |
| defined in | `lib/customisation.nix` (`makeOverridable`) | `pkgs/stdenv/generic/make-derivation.nix` |
| exists on | anything made by `callPackage` | anything made by `mkDerivation` |

Our `hello-unchecked` output uses it:

```nix
pkgs.hello.overrideAttrs { pname = "hello-unchecked"; doCheck = false; }
```

`overrideAttrs` accepts three shapes, as the inlined `toExtension` in
`makeDerivationExtensible` shows:

```nix
hello.overrideAttrs { doCheck = false; }                      # plain set
hello.overrideAttrs (prev: { pname = prev.pname + "-x"; })    # sees previous attrs
hello.overrideAttrs (final: prev: { … })                      # an overlay, again
```

The third form is chapter 3's overlay applied to a single derivation's
attributes. It is also why `hello`'s `package.nix` is written as
`stdenv.mkDerivation (finalAttrs: { … })`: `finalAttrs.version` in its `src`
URL refers to the *final* version, after any `overrideAttrs`. If you only
change `version` and not `src`, nixpkgs warns you, because the source would
not change. That warning is in the same function; trigger it with
`(pkgs.hello.overrideAttrs { version = "9"; }).name`.

## Package scopes: `newScope` and `makeScope`

Sets like `python3Packages` or `gnome` have their own `callPackage`, whose
`autoArgs` is `pkgs` merged with the scope's own packages. That is
`newScope extra` from `splice.nix`, packaged with a fixed point by
[`lib.makeScope`, L628](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/lib/customisation.nix#L628).
You now have every concept needed to read it: `fix`, `extends`,
`callPackageWith` and `makeOverridable`.

## Exercises

1. Evaluate `(packages.x86_64-linux.greet-raw.override { bash = pkgs.bashNonInteractive; }).builder`
   and compare it with the original `.builder`. Why does the store path
   change, and why does that change the output path too?
2. Build `greet-stdenv` with clang:
   `nix build --impure --expr '(builtins.getFlake (toString ./.)).packages.x86_64-linux.greet-stdenv.override { stdenv = (builtins.getFlake (toString ./.)).inputs.nixpkgs.legacyPackages.x86_64-linux.clangStdenv; }'`.
   Run the result and check with `nix derivation show` which compiler was
   used.
3. Add an argument with a default, `{ lib, stdenv, greeting ? "Hello" }:`,
   to `pkgs/greet-stdenv.nix` and use it in `buildPhase`. Then change it
   with `.override { greeting = "Bonjour"; }`. Which line of
   `callPackageWith` makes the default work?
4. Read `makeOverridable` and explain why
   `(hello.overrideAttrs f).override g` still works, that is, why
   `override` survives an `overrideAttrs`.
