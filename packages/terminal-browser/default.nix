{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  alsa-lib,
  at-spi2-atk,
  at-spi2-core,
  atk,
  cairo,
  cups,
  dbus,
  expat,
  glib,
  gtk3,
  libgbm,
  libGL,
  libx11,
  libxcb,
  libxcomposite,
  libxdamage,
  libxext,
  libxfixes,
  libxkbcommon,
  libxrandr,
  nspr,
  nss,
  pango,
  systemdLibs,
}:
let
  version = "0.15.3";
  # Release tarballs and checksums from https://terminal-browser.sh/install.
  sources = {
    aarch64-darwin = {
      target = "darwin-arm64";
      hash = "sha256-Ea+8HAzAuNErte/8LiuvCFB90yRW1uAFKCTBvDDBCPA=";
    };
    x86_64-linux = {
      target = "linux-x64";
      hash = "sha256-JE6ZW1VO2yn2bPB/f4MKdoha5qb6Iz3sU5gL+wpQlUE=";
    };
  };
  source =
    sources.${stdenv.hostPlatform.system}
      or (throw "terminal-browser: no build for ${stdenv.hostPlatform.system}");
in
stdenv.mkDerivation {
  pname = "terminal-browser";
  inherit version;

  src = fetchurl {
    url = "https://terminal-browser.sh/install/dl/stable/v${version}/terminal-browser-${source.target}.tar.gz";
    inherit (source) hash;
  };

  nativeBuildInputs = lib.optionals stdenv.hostPlatform.isLinux [ autoPatchelfHook ];

  # The prebuilt Electron (renamed electron/pixel), its native pixel.node and
  # agent-browser link against the usual Chromium libraries.
  buildInputs = lib.optionals stdenv.hostPlatform.isLinux [
    alsa-lib
    at-spi2-atk
    at-spi2-core
    atk
    cairo
    cups
    dbus
    expat
    glib
    gtk3
    libgbm
    libx11
    libxcb
    libxcomposite
    libxdamage
    libxext
    libxfixes
    libxkbcommon
    libxrandr
    nspr
    nss
    pango
    systemdLibs
  ];

  # Chromium dlopens GL at runtime.
  runtimeDependencies = lib.optionals stdenv.hostPlatform.isLinux [ libGL ];

  # The CLI drops ELECTRON_RUN_AS_NODE at startup, then relaunches itself
  # through process.execPath for `claude-bridge serve`, which so starts as a
  # full Electron app and exits on a machine with no display (praesidium over
  # SSH). Relaunch through bin/terminal-browser, which runs it as plain Node,
  # the way the CLI's own clientLaunchCommand does.
  postPatch = ''
    substituteInPlace cli/dist/main.js --replace-fail \
      'return [process.execPath, process.argv[1]];' \
      'return process.env.TERMINAL_BROWSER_DIST_ROOT ? [process.env.TERMINAL_BROWSER_DIST_ROOT + "/bin/terminal-browser"] : [process.execPath, process.argv[1]];'
  ''
  # `action` starts an agent-browser daemon per browser session
  # (terminal-browser-<key>) and nothing stops it, so one outlived every
  # browser pane and they piled up by the dozen. Stop it with SIGTERM when its
  # session closes; `agent-browser close` would also close the shared browser
  # over CDP. The cmdline check skips a stale pid file whose pid was reused.
  + ''
    substituteInPlace browser/dist/main.js --replace-fail \
      'sessions.delete(sessionKey);' \
      'sessions.delete(sessionKey);
                try {
                  const agentPid = Number(import_node_fs18.default.readFileSync(import_node_path21.default.join(AGENT_SOCKETS_DIR, `terminal-browser-''${sessionKey}.pid`), "utf8"));
                  if (import_node_fs18.default.readFileSync(`/proc/''${agentPid}/cmdline`, "utf8").includes("agent-browser")) process.kill(agentPid, "SIGTERM");
                } catch {
                }'
  '';

  dontBuild = true;
  dontStrip = true;

  # bin/terminal-browser resolves its own symlinks to find the app root, so the
  # wrapper in bin can be a plain link.
  installPhase = ''
    runHook preInstall
    mkdir -p $out/lib/terminal-browser $out/bin
    cp -r ./* $out/lib/terminal-browser/
    ln -s $out/lib/terminal-browser/bin/terminal-browser $out/bin/terminal-browser
    runHook postInstall
  '';

  meta = {
    description = "A real browser inside your terminal, drawn with the kitty graphics protocol";
    homepage = "https://github.com/zenbu-labs/terminal-browser";
    license = lib.licenses.mit;
    platforms = builtins.attrNames sources;
    mainProgram = "terminal-browser";
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
