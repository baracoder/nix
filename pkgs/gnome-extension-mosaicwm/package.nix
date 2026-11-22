{
  lib,
  stdenvNoCC,
  fetchFromGitHub,
  glib,
  nixosTests,
}:

# Not on extensions.gnome.org yet. Unrelated to nixpkgs' gnomeExtensions.mosaic
# (gnome-mosaic@jardon.github.com).
let
  uuid = "mosaicwm@cleomenezesjr.github.io";
in
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "gnome-shell-extension-mosaicwm";
  version = "0-unstable-2026-11-16";

  src = fetchFromGitHub {
    owner = "CleoMenezesJr";
    repo = "MosaicWM";
    rev = "b3792e579b22217c3e14fd04e5f258fad8f09e6e";
    hash = "sha256-TNEEEPkUJyfbULkaxJ4Gf+h/AESM1IDjW4YuuH40YiI=";
  };

  sourceRoot = "${finalAttrs.src.name}/extension";

  nativeBuildInputs = [ glib ];

  buildPhase = ''
    runHook preBuild
    glib-compile-schemas --strict schemas
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    mkdir -p $out/share/gnome-shell/extensions
    cp -r -T . $out/share/gnome-shell/extensions/${uuid}
    runHook postInstall
  '';

  passthru = {
    extensionPortalSlug = finalAttrs.pname;
    extensionUuid = uuid;

    updateScript = ./update.py;

    tests = {
      gnome-extensions = nixosTests.gnome-extensions;
    };
  };

  meta = {
    description = "Rethinking window management for GNOME Shell";
    homepage = "https://github.com/CleoMenezesJr/MosaicWM";
    license = lib.licenses.gpl2Plus;
    platforms = lib.platforms.linux;
  };
})
