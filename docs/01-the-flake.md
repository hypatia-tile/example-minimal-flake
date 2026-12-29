# 1. The flake, line by line

This chapter explains what a flake is in terms of plain Nix values, and
walks through this repository's `flake.nix`. The goal is that nothing in it
feels like magic before we step into nixpkgs.

## A flake is an attribute set with an `outputs` function

Strip away the CLI and a flake is a file that evaluates to an attribute set
with up to three interesting attributes: `description`, `inputs` and
`outputs`. `inputs` says *where* other flakes come from. `outputs` is an
ordinary Nix function. Nix fetches every input, evaluates each input's own
`flake.nix`, and then calls our `outputs` function with the results.

```nix
{
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  outputs = { self, nixpkgs }: { ... };
}
```

The argument names of `outputs` must match the input names. `self` is
always passed and refers to this flake's own result.

### What exactly is the `nixpkgs` argument?

This is the single most important fact for following the rest of the
course. The value bound to `nixpkgs` is **the evaluated outputs of nixpkgs'
own `flake.nix`, merged with some metadata about its source**. You can see
it for yourself:

```console
$ nix repl
nix-repl> :lf .
nix-repl> builtins.attrNames inputs.nixpkgs
[ "_type" "checks" "devShells" "formatter" "htmlDocs" "inputs" "lastModified"
  "lastModifiedDate" "legacyPackages" "lib" "narHash" "nixosModules" "outPath"
  "outputs" "rev" "shortRev" "sourceInfo" ]
```

(The exact list may differ slightly between revisions.)

Two attributes matter here:

- `outPath`: the store path of the nixpkgs source tree, for example
  `/nix/store/g0d5ssnz…-source`. Nix treats any attribute set with an
  `outPath` as something that can be turned into a path or string. That is
  why `import nixpkgs` and `"${nixpkgs}"` both work.
- `lib`, `legacyPackages`, … : the outputs nixpkgs itself declares. Open
  `$NIXPKGS/flake.nix` to see them defined.

### `flake.lock` pins the input

`inputs.nixpkgs.url` names a *branch*, which moves. `flake.lock` records the
exact commit (`rev`) and a content hash (`narHash`) that was used the first
time. Every later evaluation uses the locked revision until you run
`nix flake update`. This is what makes the line numbers in this course
stable: everyone using this lock file reads the same nixpkgs.

## Walking through `flake.nix`

Open [`flake.nix`](../flake.nix) next to this text.

### `systems` and `forAllSystems`

Flake outputs such as `packages` and `devShells` are keyed by system:
`packages.x86_64-linux.hello`. Rather than writing that out three times, we
use `nixpkgs.lib.genAttrs`, which maps a list of names to an attribute set:

```nix
genAttrs [ "a" "b" ] f  ==>  { a = f "a"; b = f "b"; }
```

`forAllSystems f` calls `f` once per system with that system's package set.
Many flakes use the `flake-utils` library for this. We avoid it because it
is one more layer to read, and `genAttrs` is a five-line function in
`lib/attrsets.nix`
([source](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/lib/attrsets.nix#L1338)).

### `pkgsFor`: the entry point into nixpkgs

```nix
pkgsFor = system: import nixpkgs {
  inherit system;
  config = { };
  overlays = [ ];
};
```

This is the line the whole course is about. `import nixpkgs` imports the
directory `nixpkgs.outPath`, which means Nix evaluates
`$NIXPKGS/default.nix`. That file evaluates to a **function**, and we call
it with an attribute set of arguments. What comes back is the package set
everyone calls `pkgs`. Chapter 2 traces this call step by step.

We pass `config` and `overlays` explicitly. If we left them out, nixpkgs
would compute defaults by reading `$NIXPKGS_CONFIG`,
`~/.config/nixpkgs/config.nix` and `~/.config/nixpkgs/overlays/`. In pure
flake evaluation these reads return nothing, so the result would be the
same, but passing them makes the behaviour visible in our own file instead
of hidden in nixpkgs.

#### The alternative: `nixpkgs.legacyPackages.${system}`

Most flakes write `nixpkgs.legacyPackages.${system}` instead of calling
`import`. Look at nixpkgs' own `flake.nix`
([source](https://github.com/NixOS/nixpkgs/blob/08188e72276848880a783b2a36619fe3766f3173/flake.nix#L224-L242)):

```nix
legacyPackages = forAllSystems' (system:
  (import ./. {
    inherit system;
    overlays = import ./pkgs/top-level/impure-overlays.nix ++ [ ... ];
  }));
```

It is the same `import ./.` call, made once by nixpkgs for every supported
system. The only differences are the default `config` and a small overlay
that adds version information to `lib`. The word "legacy" is explained in
the comment just above it: it does not mean the packages are old, it just
stops `nix flake show` from trying to list ~100 000 packages. We use our own
`import` so the call is visible, and so that you can later experiment with
`config` and `overlays` (see the exercises).

### `packages`

Five packages, chosen to show three levels of abstraction:

| Output | Built with | Read in |
|---|---|---|
| `greet-raw` | the `derivation` primitive | [`pkgs/greet-raw.nix`](../pkgs/greet-raw.nix), chapter 5 |
| `greet-stdenv` | `stdenv.mkDerivation` | [`pkgs/greet-stdenv.nix`](../pkgs/greet-stdenv.nix), chapter 5 |
| `hello` | a real nixpkgs package | `$NIXPKGS/pkgs/by-name/he/hello/package.nix`, chapters 3–5 |
| `hello-unchecked` | `hello` with `overrideAttrs` | chapter 4 |
| `default` | an alias for `greet-stdenv` | — |

Both local packages are loaded with `pkgs.callPackage ./pkgs/<file>.nix { }`,
exactly as nixpkgs loads its own packages. Chapter 4 explains what that call
does.

Note how `default` refers to another output via `self.packages.${…}`. That
is what `self` is for: referring to your own outputs.

### `devShells`

`pkgs.mkShell` is itself a thin wrapper around `stdenv.mkDerivation`
(see `$NIXPKGS/pkgs/build-support/mkshell/default.nix`). Any attribute it does
not recognise ends up as an environment variable in the shell, which is how
`NIXPKGS = "${nixpkgs}"` becomes `$NIXPKGS`. The string interpolation uses
`outPath`, as described above.

## Exercises

1. Run `nix flake metadata` and compare the `Locked URL` with `flake.lock`.
2. In `nix repl` after `:lf .`, evaluate `inputs.nixpkgs.outPath` and
   `"${inputs.nixpkgs}"`. Why are they equal?
3. Evaluate `inputs.nixpkgs.legacyPackages.x86_64-linux.hello.drvPath` and
   `packages.x86_64-linux.hello.drvPath`. Are they the same derivation?
   Explain why, using the source of `legacyPackages` quoted above.
4. Open `$NIXPKGS/flake.nix` and find where `lib` is defined. What is
   `lib.nixosSystem`, and why does it live in the flake rather than in
   `lib/`?
