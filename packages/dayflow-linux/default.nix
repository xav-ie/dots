# Linux port of Dayflow: screenshots the screen, and every 15 minutes has a
# vision model turn the frames into timeline cards. Only the Go engine (CLI,
# capture daemon, summarizer, MCP server) is built; the repo's Quickshell
# panel is for Omarchy. Pure Go (modernc sqlite); bump `version` + `hash`
# together, then `vendorHash`. go.mod needs Go 1.27.
{
  lib,
  buildGo127Module,
  fetchFromGitHub,
}:
buildGo127Module rec {
  pname = "dayflow-linux";
  version = "1.6.0";

  src = fetchFromGitHub {
    owner = "duketopceo";
    repo = "dayflow-linux";
    tag = "v${version}";
    hash = "sha256-m8WeizsAj6+JEB+iiNJkBlYNkms2Hdo9l1vUxR5srdo=";
  };

  sourceRoot = "${src.name}/engine";

  vendorHash = "sha256-/V+g+e0h/stZkb1n/QdUywt3dij5H+Udti6EQ+DQWlM=";

  ldflags = [
    "-s"
    "-w"
  ];

  # The suite drives grim, hyprctl and a session bus.
  doCheck = false;

  postInstall = ''
    mv $out/bin/engine $out/bin/dayflow
  '';

  meta = {
    description = "Private, automatic work journal for Linux, a Dayflow port";
    homepage = "https://github.com/duketopceo/dayflow-linux";
    license = lib.licenses.mit;
    mainProgram = "dayflow";
    platforms = lib.platforms.linux;
  };
}
