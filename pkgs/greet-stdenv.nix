# Level 1: the same idea as greet-raw.nix, written with stdenv.mkDerivation.
#
# mkDerivation turns these attributes into a call to `derivation` whose
# builder is bash running pkgs/stdenv/generic/default-builder.sh. That
# script sources setup.sh and calls `genericBuild`, which runs the phases
# (unpackPhase, patchPhase, configurePhase, buildPhase, checkPhase,
# installPhase, fixupPhase, ...). See docs/05-mkderivation-and-stdenv.md.
{
  lib,
  stdenv,
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "greet-stdenv";
  version = "0.1.0";

  # A local directory. unpackPhase copies it into the build directory.
  src = ../src;

  # There is no configure script, so configurePhase finds nothing to do.
  # There is no Makefile, so the default buildPhase would also do nothing;
  # we replace it. $CC is set by the compiler wrapper that stdenv provides.
  buildPhase = ''
    runHook preBuild
    $CC -o greet-stdenv greet.c \
      -DGREETING='"Hello from stdenv.mkDerivation (version ${finalAttrs.version})"'
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -Dm755 greet-stdenv "$out/bin/greet-stdenv"
    runHook postInstall
  '';

  meta = {
    description = "Minimal C program built through the stdenv phases";
    license = lib.licenses.mit;
    mainProgram = "greet-stdenv";
    platforms = lib.platforms.unix;
  };
})
