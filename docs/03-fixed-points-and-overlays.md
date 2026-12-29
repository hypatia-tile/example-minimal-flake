# 3. Fixed points and overlays

Chapter 2 ended at `lib.fix toFix` in `pkgs/top-level/stage.nix`. This
chapter explains that line. Once it makes sense, you can answer most "where
does this value come from?" questions in nixpkgs yourself.

All the functions here live in
[`lib/fixed-points.nix`](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/lib/fixed-points.nix).
Try every snippet in `nix repl` after `:lf .` and `lib = inputs.nixpkgs.lib`.

## The problem: packages refer to each other

`hello` needs `stdenv` and `fetchurl`. `fetchurl` needs `curl`. `curl` needs
`openssl`, and so on. The package set therefore needs to refer to **itself**.
At the same time, users must be able to *replace* a package (say, a patched
`openssl`) and have every other package pick up the replacement.

A plain `rec { … }` attribute set handles the first requirement but not the
second: once written, the references inside `rec` are fixed. Nixpkgs uses a
fixed point instead.

## `lib.fix`

[Source, L92](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/lib/fixed-points.nix#L92):

```nix
fix = f: let x = f x; in x;
```

`f` is a function that takes "the final result" and returns an attribute
set. `fix` passes the result back into the function that produces it. This
only terminates because Nix is lazy: as long as `f` does not need to inspect
`x` to decide *which attribute names* it returns, everything works.

```nix
nix-repl> lib.fix (self: { a = 1; b = self.a + 1; })
{ a = 1; b = 2; }
```

Compare this with `rec { a = 1; b = a + 1; }`. The difference is that
`self` is a function argument, so somebody else can decide what gets passed
in.

## `lib.extends` and overlays

[Source, L325](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/lib/fixed-points.nix#L325):

```nix
extends = overlay: f:
  final:
  let prev = f final;
  in prev // overlay final prev;
```

An **overlay** is a function of two arguments, by convention
`final: prev:` (older code says `self: super:`):

- `prev` is the attribute set *before* this overlay, which is what the
  previous layers produced.
- `final` is the attribute set *after all overlays*, the result of `fix`.

`extends overlay f` returns a new function of `final` that first computes
the old layer, then merges the overlay's attributes on top with `//`.

```nix
nix-repl> base = final: { a = 1; b = final.a + 1; }
nix-repl> ov   = final: prev: { a = 10; }
nix-repl> lib.fix (lib.extends ov base)
{ a = 10; b = 11; }
```

This is the key result: `b` was defined in `base`, but because it reads
`final.a`, it sees the overlay's value. **This is how replacing `openssl` in
an overlay rebuilds everything that depends on it.**

### The rule of thumb: `final` for dependencies, `prev` for the thing you override

Inside an overlay:

- Use `prev.foo` when you modify `foo` itself, for example
  `foo = prev.foo.override { … }`. Writing `final.foo` there would refer to
  your own result and cause infinite recursion.
- Use `final.bar` for everything else, so that you see the final versions of
  your dependencies, including changes made by later overlays.

## Back to `stage.nix`

Now re-read
[the end of `stage.nix`](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/pkgs/top-level/stage.nix#L356-L381):

```nix
toFix = lib.foldl' (lib.flip lib.extends) (self: { }) ([ stdenvBootstappingAndPlatforms … allPackages … ] ++ overlays ++ [ stdenvOverrides ]);
in lib.fix toFix
```

`foldl'` with `flip extends` starts from the empty layer `self: { }` and
wraps it in each overlay in turn. Earlier overlays end up *inside*, so later
ones see their results as `prev`. Your overlays come after
`all-packages.nix`, which is why you can override anything defined there.

All of nixpkgs is overlays. Here are three of them, each worth opening:

- **`allPackages`**
  ([L146](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/pkgs/top-level/stage.nix#L146))
  is `self: super:` and calls `import ./all-packages.nix { … } self`. Open
  `all-packages.nix` and look at its first lines: it is
  `{ lib, noSysDirs, config, overlays }: pkgs: { … }`, a function of the
  *final* package set only. It never looks at `prev`, and `stage.nix` asserts
  that none of its names were already defined by an earlier layer (for
  example by `pkgs/by-name`).
- **`autoCalledPackages`**
  ([`by-name-overlay.nix`](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/pkgs/top-level/by-name-overlay.nix))
  ends with:
  ```nix
  self: super: mapAttrs (_attrName: flip self.callPackage { }) packageFiles
  ```
  For each `pkgs/by-name/xx/<name>/package.nix`, the attribute `<name>`
  becomes `self.callPackage <file> { }`. `self` is `final` here: the
  dependencies of `hello` are taken from the final package set.
- **`aliases`** imports `aliases.nix`: old names that throw or warn, for
  example a renamed package. Disabled by `config.allowAliases = false`.

## `makeExtensible` and `.extend`

[`makeExtensible`](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/lib/fixed-points.nix#L433)
packages the same idea as a value that carries an `extend` method:

```nix
nix-repl> s = lib.makeExtensible (self: { a = 1; b = self.a + 1; })
nix-repl> (s.extend (final: prev: { a = 10; })).b
11
```

You will meet this pattern repeatedly: `lib.extend`, `pkgs.extend`, and
package scopes made with `lib.makeScope` (chapter 4) are all variations of
it.

## Exercises

1. In `nix repl`, rebuild the example above, but add a second overlay
   `final: prev: { b = prev.b * 2; }` after the first one. Predict the
   result before evaluating. Then swap the order of the two overlays.
2. Write an overlay that uses `final.a` instead of `prev.a` to redefine `a`
   (`final: prev: { a = final.a + 1; }`). Read the error. Find the comment
   in `pkgs/stdenv/generic/make-derivation.nix` that starts with
   `# An infinite recursion here can be caused by` and explain the
   connection.
3. **Add an overlay to this flake.** In `flake.nix`, change
   `overlays = [ ];` to
   ```nix
   overlays = [
     (final: prev: {
       greet-stdenv = final.callPackage ./pkgs/greet-stdenv.nix { };
     })
   ];
   ```
   and change the `greet-stdenv` output to `pkgs.greet-stdenv`. The package
   is now *part of* nixpkgs' fixed point. Confirm with
   `nix eval .#greet-stdenv.name`. What would another overlay see as
   `prev.greet-stdenv`?
4. Find `appendOverlays` in `pkgs/top-level/stage.nix`. Explain why
   `pkgs.extend` re-evaluates the whole of nixpkgs instead of patching the
   existing `pkgs`. (Hint: `nixpkgsFun`, chapter 2.)
