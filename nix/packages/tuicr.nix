# tuicr from its static musl release: nixpkgs carries 0.29.0, below the 0.31.0 the repo needs.
# The version and checksums are the ones bootstrap.sh pins; the tool-versions check compares them.
{
  stdenvNoCC,
  fetchurl,
}:
let
  version = "0.31.0";
  sha256 = {
    x86_64-linux = "8171308b47244e8a072c13922bb62c57bf9ea46149d14f11278021e923da96ae";
    aarch64-linux = "acafb49843dfe86bb7327a5e3d086bc4b2a70ee2dbd6eab08ebd3a159247bb5a";
  };
  system = stdenvNoCC.hostPlatform.system;
  # bootstrap.sh names the tarball after `uname -m`: x86_64 or aarch64.
  arch = stdenvNoCC.hostPlatform.parsed.cpu.name;
in
stdenvNoCC.mkDerivation {
  pname = "tuicr";
  inherit version;

  src = fetchurl {
    url = "https://github.com/agavra/tuicr/releases/download/v${version}/tuicr-${version}-${arch}-unknown-linux-musl.tar.gz";
    sha256 = sha256.${system} or (throw "tuicr: no release binary pinned for ${system}");
  };

  sourceRoot = ".";
  dontConfigure = true;
  dontBuild = true;
  # A static binary: nothing to patch.
  dontFixup = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 tuicr $out/bin/tuicr
    runHook postInstall
  '';

  passthru = { inherit sha256; };

  meta = {
    description = "Terminal diff review for git and jj";
    homepage = "https://github.com/agavra/tuicr";
    platforms = builtins.attrNames sha256;
    mainProgram = "tuicr";
  };
}
