# herdr-core (hc) from its release binary: what herdr's phone app looks for on a machine it
# reaches over SSH. It is not in nixpkgs. The version and checksums are the release manifest's
# (https://releases.herdr.dev/core/<version>/manifest.json). Linux only: the macOS release is a
# signed app bundle that its own installer places.
{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
}:
let
  version = "0.1.22";
  sha256 = {
    x86_64-linux = "3054ec3992ce80c5715d721caa9dcefa6056721d15dc113f4750afce763ba5df";
    aarch64-linux = "98757985245d45f8d73dd85e68b139b7f167c28488bb89edd9834c3f5a5cf4cf";
  };
  system = stdenv.hostPlatform.system;
  # The release names its tarballs after `uname -m`: x86_64 or aarch64.
  arch = stdenv.hostPlatform.parsed.cpu.name;
in
stdenv.mkDerivation {
  pname = "herdr-core";
  inherit version;

  src = fetchurl {
    url = "https://releases.herdr.dev/core/${version}/herdr-core-linux-${arch}.tar.gz";
    sha256 = sha256.${system} or (throw "herdr-core: no release binary pinned for ${system}");
  };

  sourceRoot = ".";
  dontConfigure = true;
  dontBuild = true;
  # Points the binary at the store's loader and libraries where it is not static.
  nativeBuildInputs = [ autoPatchelfHook ];
  buildInputs = [ stdenv.cc.cc.lib ];

  installPhase = ''
    runHook preInstall
    install -Dm755 herdr-core $out/bin/herdr-core
    # The installer's second name for it.
    ln -s herdr-core $out/bin/hc
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    $out/bin/herdr-core --version
  '';

  passthru = { inherit sha256; };

  meta = {
    description = "herdr's core, which its phone app talks to over SSH";
    homepage = "https://herdr.dev";
    platforms = builtins.attrNames sha256;
    mainProgram = "herdr-core";
  };
}
