{
  lib,
  buildNpmPackage,
  bun,
  d2,
  imagemagick,
  librsvg,
  makeWrapper,
}:
buildNpmPackage {
  pname = "diagram";
  version = "0.1.0";

  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./diagram.ts
      ./package-lock.json
      ./package.json
      ./theme.d2
    ];
  };

  npmDepsHash = "sha256-7czkVzwlxIculWGLnDYpXyUOQ7WUbyas4RgwiEcRfIk=";

  dontNpmBuild = true;

  nativeBuildInputs = [ makeWrapper ];

  # Spaces each pair of sequence lifelines to fit the widest message label
  # between them, instead of clipping it at the picture's edge.
  preInstall = ''
    patch -p1 -d node_modules/beautiful-mermaid < ${./sequence-label-gap.patch}
  '';

  installPhase = ''
    runHook preInstall

    mkdir -p $out/lib/diagram $out/bin
    cp -r node_modules diagram.ts package.json theme.d2 $out/lib/diagram/
    makeWrapper ${lib.getExe bun} $out/bin/diagram \
      --add-flags $out/lib/diagram/diagram.ts \
      --prefix PATH : ${
        lib.makeBinPath [
          d2
          imagemagick
          librsvg
        ]
      }

    runHook postInstall
  '';

  meta = {
    description = "Diagrams from Mermaid or D2 in the terminal's palette, with a preview";
    license = lib.licenses.mit;
    mainProgram = "diagram";
    platforms = lib.platforms.all;
  };
}
