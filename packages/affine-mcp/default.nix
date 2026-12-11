{
  lib,
  buildNpmPackage,
  fetchFromGitHub,
}:
buildNpmPackage rec {
  pname = "affine-mcp-server";
  version = "3.18.0";

  src = fetchFromGitHub {
    owner = "DAWNCR0W";
    repo = "affine-mcp-server";
    tag = "v${version}";
    hash = "sha256-3NKc7DEYcYrFaRcItG4z2MqULCTdD9Omhy161gDk6d4=";
  };

  npmDepsHash = "sha256-x/boG+HJ3r0r/wmdSqU/yt/JnCEajZfImH7BZTdFtfI=";

  meta = {
    description = "MCP server for AFFiNE workspaces, documents and databases";
    homepage = "https://github.com/DAWNCR0W/affine-mcp-server";
    license = lib.licenses.mit;
    mainProgram = "affine-mcp";
  };
}
