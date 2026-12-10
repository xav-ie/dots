# Search, a WebKit browser from searchbrowser.app, built from upstream main.
# Ad-hoc signed, so no passkeys, iCloud sync or self-updates, and passwords
# saved by the official build stay with it.
{
  lib,
  src,
  stdenvNoCC,
}:
stdenvNoCC.mkDerivation {
  pname = "search-browser";
  version = "${lib.fileContents "${src}/VERSION"}-${builtins.substring 0 7 (src.rev or "dirty")}";
  inherit src;
  # Vimium C fixes not yet upstream: content-script i18n, InputDeviceCapabilities,
  # API functions called loose, its Vomnibar frame's focus, and offscreen paste.
  patches = [ ./vimium-c.patch ];
  # Xcode's Swift and the macOS SDK live outside the store.
  __noChroot = true;
  # SwiftPM's own sandbox can't start inside Nix's.
  postPatch = ''
    substituteInPlace build.sh --replace-fail 'SWIFTFLAGS=(-c' 'SWIFTFLAGS=(--disable-sandbox -c'
  '';
  dontConfigure = true;
  buildPhase = ''
    runHook preBuild
    export PATH=/usr/bin:/bin:/usr/sbin:/sbin HOME=$TMPDIR
    unset MACOSX_DEPLOYMENT_TARGET SDKROOT DEVELOPER_DIR
    bash ./build.sh release
    runHook postBuild
  '';
  installPhase = ''
    runHook preInstall
    mkdir -p "$out/Applications"
    cp -R build/Search.app "$out/Applications/"
    runHook postInstall
  '';
  # Stripping or patching would break the signature build.sh made.
  dontFixup = true;
  meta.platforms = [ "aarch64-darwin" ];
}
