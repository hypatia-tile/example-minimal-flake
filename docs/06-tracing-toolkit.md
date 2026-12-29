# 6. Tracing toolkit

Chapters 2–5 told you *where* to look. This chapter is about *how* to find
things yourself, for any package or function, in any nixpkgs revision. All
commands were tested with Nix 2.35 against this flake.

## Get the right source on disk

Always read the nixpkgs revision you are actually evaluating, not whatever
is on GitHub's default branch:

```sh
nix develop          # this flake's shell
cd "$NIXPKGS"        # the locked nixpkgs source in the store (read-only)
```

If you want to *edit* nixpkgs to add traces, use a local clone and point the
input at it **for one command**, without touching `flake.lock`:

```sh
git clone https://github.com/NixOS/nixpkgs ~/src/nixpkgs
git -C ~/src/nixpkgs checkout "$(jq -r .nodes.nixpkgs.locked.rev flake.lock)"
nix build .#hello --override-input nixpkgs ~/src/nixpkgs --no-write-lock-file
```

## Question 1: "Where is this defined?"

### Packages: `meta.position` and `nix edit`

`mkDerivation` records the position of `meta.description` (or `version`, or
`name`) as `meta.position`:

```console
$ nix eval .#hello.meta.position
"/nix/store/…-source/pkgs/by-name/he/hello/package.nix:55"
$ nix edit .#hello          # opens that file at that line in $EDITOR
```

In `nix repl`, `:e pkgs.hello` does the same.

### Any attribute: `builtins.unsafeGetAttrPos`

```nix
nix-repl> builtins.unsafeGetAttrPos "mkShell" pkgs
{ column = 3; file = "…/pkgs/top-level/all-packages.nix"; line = 742; }
nix-repl> builtins.unsafeGetAttrPos "callPackage" pkgs
{ column = 3; file = "…/pkgs/top-level/splice.nix"; line = 120; }
nix-repl> builtins.unsafeGetAttrPos "hello" pkgs
null
```

`null` is itself information: the attribute was created by a function, not
written as `name = …` in a file. For `hello`, it was created by
`mapAttrs` in `by-name-overlay.nix` (chapter 3). In that case, use
`meta.position`, or look in `pkgs/by-name/<first two letters>/<name>/`.

### Functions: `:doc`

For library functions with doc comments, the REPL shows the documentation
and the file:

```
nix-repl> :doc lib.fix
```

### Plain text search

Some `rg` patterns that work well in `$NIXPKGS`:

```sh
rg -n '^  hello\s*='            pkgs/top-level/all-packages.nix   # defined by hand?
ls pkgs/by-name/he/hello/                                          # by-name?
rg -n '^\s*callPackageWith\s*=' lib/                               # where a lib function lives
rg -n '\bfix\b' lib/default.nix                                    # how lib re-exports it
```

## Question 2: "What value does this have?"

### `nix eval` and `nix repl`

```sh
nix eval .#greet-stdenv.name
nix eval --raw .#greet-stdenv.buildPhase
nix eval .#hello-unchecked.doCheck
nix eval --json .#hello.meta | jq .
```

In the REPL, load the flake and build your own `pkgs`, exactly as
`flake.nix` does:

```
$ nix repl
nix-repl> :lf .
nix-repl> pkgs = import inputs.nixpkgs { system = "x86_64-linux"; config = { }; overlays = [ ]; }
nix-repl> lib = pkgs.lib
nix-repl> pkgs.hello.override.__functionArgs
nix-repl> :p packages.x86_64-linux.greet-stdenv.meta     # :p prints deeply
```

### What a derivation will do: `nix derivation show`

```sh
nix derivation show .#greet-stdenv | jq '.derivations[].env | keys'
```

This shows the exact `builder`, `args` and environment that Nix will use,
after all the Nix-level processing. When you are not sure what
`mkDerivation` did with an attribute, look here.

## Question 3: "How did evaluation get here?"

### `--show-trace`

Every error message is the top of a stack. `--show-trace` prints the whole
stack, with file and line for each frame. Read it **from the bottom up**:
the bottom is your flake, and each frame above goes one step deeper into
nixpkgs. Try:

```sh
nix eval .#greet-stdenv --apply 'p: p.override { stdenv = null; }' --show-trace
```

### `builtins.trace` and friends

`builtins.trace msg value` prints `msg` when `value` is forced, and returns
`value`. `lib/debug.nix` has richer versions: `lib.traceVal`,
`lib.traceSeq`, `lib.traceValFn`. You can only add them to code you can edit,
so either edit this repository's files, or use the local-clone approach
above. Because Nix is lazy, **a trace that never prints means the value was
never needed**, and that is a result in itself.

### The debugger

```sh
nix eval .#greet-stdenv --apply 'p: (p.override { stdenv = null; }).name' --debugger
```

The debugger stops on errors (and on `builtins.break`) and opens a REPL in
the scope where the error happened. There you can evaluate any variable in
scope. `:bt` shows the stack of frames, `:st <n>` moves to frame `n`,
`:env` lists the variables visible there, `:s` steps and `:c` continues.

### Evaluation cost

```sh
NIX_SHOW_STATS=1 nix eval .#hello.drvPath             # counters: thunks, function calls, …
nix eval --no-eval-cache --eval-profiler flamegraph --eval-profile-file hello.profile .#hello.drvPath
```

The profile file is in "folded stacks" format. Feed it to `flamegraph.pl`
or `inferno-flamegraph` to see which nixpkgs functions take evaluation time.

## Question 4: "Why does this depend on that?"

```sh
nix why-depends --derivation .#greet-stdenv "$(nix eval --raw .#greet-stdenv.stdenv.cc.drvPath)"
nix-tree .#greet-stdenv              # interactive (in `nix develop`)
nix path-info -rsSh .#hello          # runtime closure with sizes
```

`--derivation` follows build-time dependencies (`.drv` files). Without it,
`why-depends` follows runtime references, the store paths found inside the
built output.

## Question 5: "What happened during the build?"

```sh
nix build .#hello-unchecked -L --rebuild   # stream the full build log
nix log .#hello                            # log of a previous build
nix build .#greet-stdenv --keep-failed     # on failure, keep the build directory
nix develop .#greet-stdenv                 # replay the phases yourself (chapter 5)
```

Inside a `nix develop` shell, `type <phase>` shows the shell function that
`setup.sh` defined, and `echo "$<phase>"` shows an override set as an
attribute.

## A worked trace: "where does `hello`'s `fetchurl` come from?"

1. `nix edit .#hello`: the argument list contains `fetchurl`.
2. Chapter 4: arguments come from `callPackage`, so it is `pkgs.fetchurl`.
3. `builtins.unsafeGetAttrPos "fetchurl" pkgs` gives line 543 of
   `all-packages.nix`. Open it: this one is *not* a `callPackage`. It is
   `makeOverridable (import ../build-support/fetchurl) { … }` with
   hand-picked arguments, because `fetchurl` needs `curl`, and `curl`'s own
   source must be fetched too. The `curl` passed in is overridden to use
   `stdenv.fetchurlBoot`, which breaks the dependency cycle. Notice the
   `makeOverridable` from chapter 4, used directly.
4. `:e pkgs.fetchurl` will not work, because `fetchurl` is a function, not a
   derivation. Open `pkgs/build-support/fetchurl/default.nix` instead. It
   builds with `stdenvNoCC.mkDerivation` and sets `outputHash`: a
   **fixed-output derivation**. Because its output is known in advance, Nix
   lets it access the network while other builds may not.
5. Confirm with
   `nix derivation show "$(nix eval --raw .#hello.src.drvPath)"`: look for
   `"outputHash"` and `"outputHashMode": "flat"`.

Use this five-step pattern for any question: source, argument, definition,
implementation, confirmation in the derivation.
