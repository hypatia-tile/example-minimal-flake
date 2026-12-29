# Level 0: a package written with `derivation`, the primitive built into Nix.
#
# There is no stdenv here: no phases, no setup.sh, no compiler wrapper.
# Nix runs `builder` with `args` in an empty sandbox, with every attribute
# below exported as an environment variable, and expects the builder to
# create the path in $out.
#
# The function arguments are filled in by `callPackage` from the package set
# (see docs/04-callpackage-and-overriding.md). `stdenv` is only used to learn
# which system we are building for; `bash` and `coreutils` are ordinary
# packages used as tools.
{
  stdenv,
  bash,
  coreutils,
}:

derivation {
  name = "greet-raw";

  # Which kind of machine may build this. Nix refuses to build it elsewhere.
  system = stdenv.buildPlatform.system;

  # The program Nix runs to build. It must be a store path, because the
  # sandbox contains nothing else.
  builder = "${bash}/bin/bash";

  # Arguments to the builder. Here, one inline shell script.
  args = [
    "-c"
    ''
      set -eu
      ${coreutils}/bin/mkdir -p "$out/bin"
      {
        echo '#!${bash}/bin/bash'
        echo 'echo "Hello from a raw derivation"'
      } > "$out/bin/greet-raw"
      ${coreutils}/bin/chmod +x "$out/bin/greet-raw"
    ''
  ];
}
