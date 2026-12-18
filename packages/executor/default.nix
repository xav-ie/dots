{
  pkgs,
  lib,
  stdenvNoCC,
  stdenv,
  autoPatchelfHook,
  makeBinaryWrapper,
  executor-src,
}:
let
  inherit ((lib.importJSON "${executor-src}/apps/cli/package.json")) version;

  # Per-platform downloads and the bun install output (each platform gets its
  # own workerd, esbuild and dugite binaries).
  platform =
    {
      x86_64-linux = {
        bunZip = "bun-linux-x64-baseline";
        bunHash = "sha256-4ERutVmVdy65iUvrrppr42jZhai5Jx7hJEhvmUbu3XY=";
        arch = "x64";
        releaseHash = "sha256-MOCsunrh/XoOvxw8jqfSJ7ZiXCfOctbZie4nfSvIxm0=";
        nodeModulesHash = "sha256-2gK0Ls7qdBQQ3Yi8EZWxENN4yMzmcW2vGU5+XieK0ls=";
      };
      aarch64-linux = {
        bunZip = "bun-linux-aarch64";
        bunHash = "sha256-uqa7NvUdblhWHgK76oJQOKnfRU9nPW13bou/hvjHhQ4=";
        arch = "arm64";
        releaseHash = "sha256-45bWHD8kBfX/Ak+y73cSozzjZYm/OluonIzpElThmwY=";
        nodeModulesHash = "sha256-3+BG9xjD6sjRZicF/RGeCl0GNa7s9IWvAgZnxCbD1xA=";
      };
    }
    .${stdenv.hostPlatform.system};

  # Upstream builds with Bun 1.4.4 (oven/bun:1.4.4 in its images); 1.4.2 from
  # nixpkgs fails to apply the repo's patch to @alchemy.run/cloudflare-runtime.
  bun = pkgs.bun.overrideAttrs (_: {
    version = "1.4.4";
    src = pkgs.fetchurl {
      url = "https://github.com/oven-sh/bun/releases/download/bun-v1.4.4/${platform.bunZip}.zip";
      hash = platform.bunHash;
    };
    sourceRoot = platform.bunZip;
  });

  # The published linux CLI archive. Everything native in it (workerd, the
  # bundled Git, the Rust telemetry collector, pglite, the viewer and web UI)
  # is used as released; only the server bundle compiled into `executor` is
  # rebuilt from patched source below. Upstream's own native builds need a
  # private patched Bun runtime and rustup, neither of which fits a sandbox.
  release = pkgs.fetchurl {
    url = "https://github.com/UsefulSoftwareCo/executor/releases/download/executor%40${version}/executor-${version}-linux-${platform.arch}.tgz";
    hash = platform.releaseHash;
  };

  # Fixed-output derivation for bun install (needs network access).
  # Follows the OpenCode pattern (github:sst/opencode/nix/node_modules.nix).
  # Lifecycle scripts stay on: package.json scopes them to trustedDependencies.
  node_modules = stdenvNoCC.mkDerivation {
    pname = "executor-node-modules";
    inherit version;

    src = executor-src;

    impureEnvVars = lib.fetchers.proxyImpureEnvVars ++ [
      "GIT_PROXY_COMMAND"
      "SOCKS_SERVER"
    ];

    nativeBuildInputs = [ bun ];

    dontConfigure = true;

    buildPhase = ''
      runHook preBuild
      export HOME=$TMPDIR
      export BUN_INSTALL_CACHE_DIR=$(mktemp -d)
      # The root prepare script runs a bin whose shebang is /usr/bin/env,
      # which the sandbox lacks.
      substituteInPlace package.json --replace-fail \
        '"prepare": "effect-tsgo ' '"prepare": "node node_modules/@effect/tsgo/dist/effect-tsgo.cjs '
      bun install \
        --frozen-lockfile \
        --no-progress
      bun --bun ${./scripts/canonicalize-node-modules.ts}
      bun --bun ${./scripts/normalize-bun-binaries.ts}
      runHook postBuild
    '';

    installPhase = ''
      runHook preInstall
      mkdir -p $out
      find . -type d -name node_modules -exec cp -R --parents {} $out \;
      runHook postInstall
    '';

    dontFixup = true;

    outputHashAlgo = "sha256";
    outputHashMode = "recursive";
    outputHash = platform.nodeModulesHash;
  };

  # The server bundle (standalone-bundle.mjs), built by upstream's own release
  # tool exactly as its runtime-js product, from the patched source.
  runtimeJs = stdenvNoCC.mkDerivation {
    pname = "executor-runtime-js";
    inherit version;
    src = executor-src;

    # Local patches, exported from xav-ie/executor branch v2-patches-beta94.
    # None touches bun.lock, so node_modules above stays keyed on the
    # unpatched source.
    patches = [
      # tools.search ranks by embedding vectors kept in side tables when EXECUTOR_EMBED_URL is set.
      ./patches/0001-embedding-search.patch
      # Opt-in JSONL log of searches and tool calls (EXECUTOR_USAGE_LOG).
      ./patches/0002-usage-log.patch
      # Hide the dashboard apps, which re-mount other apps' tools, from unscoped tools.search.
      ./patches/0003-search-exclude-apps.patch
      # Leave unavailableApps out of results when every app loaded.
      ./patches/0004-omit-empty-unavailable-apps.patch
      # A successful call returns its value alone, structured content over its text copy, and
      # successful results leave out toolCalls.
      ./patches/0005-trim-successful-results.patch
      # EXECUTOR_APP_HOSTS serves app pages at configured https hosts, not only app-<uuid>.localhost.
      ./patches/0006-app-hosts.patch
    ];

    nativeBuildInputs = [
      bun
      pkgs.nodejs
      pkgs.git
    ];

    configurePhase = ''
      runHook preConfigure
      chmod -R u+w .
      cp -R --no-clobber ${node_modules}/. . || true
      chmod -R u+w .
      patchShebangs node_modules
      for dir in $(find . -mindepth 2 -maxdepth 4 -type d -name node_modules); do
        patchShebangs "$dir"
      done
      runHook postConfigure
    '';

    # The release tool reads its inputs from Git, so the patched tree is
    # committed into a throwaway repository first.
    buildPhase = ''
      runHook preBuild
      export HOME=$TMPDIR
      unset CI
      git init -q .
      git add -A . >/dev/null
      git -c user.name=nix -c user.email=nix@localhost commit -q -m source
      node ci/src/cli.ts products build \
        --version ${version} \
        --product runtime-js \
        --store $TMPDIR/store \
        --work $TMPDIR/work
      runHook postBuild
    '';

    installPhase = ''
      runHook preInstall
      mkdir -p $out
      cp "$TMPDIR/store/runtime-js/$(cat $TMPDIR/store/runtime-js/latest)/files/standalone-bundle.mjs" $out/
      runHook postInstall
    '';

    dontFixup = true;
  };
in
stdenv.mkDerivation {
  pname = "executor";
  inherit version;
  src = release;

  nativeBuildInputs = [
    bun
    makeBinaryWrapper
  ]
  ++ lib.optionals stdenv.hostPlatform.isLinux [ autoPatchelfHook ];

  buildInputs = [
    stdenv.cc.cc.lib
    pkgs.zlib
    pkgs.curl
    pkgs.expat
    pkgs.fontconfig
  ];

  sourceRoot = "package";

  # Stripping or patching corrupts Bun-compiled binaries; only the release's
  # other native files are patched, in postFixup.
  dontStrip = true;
  dontAutoPatchelf = true;

  # Mirrors upstream's cli-executable recipe (ci/src/implementation/recipes/cli.ts),
  # with stock Bun instead of the private lockdown-patched runtime it signs.
  buildPhase = ''
    runHook preBuild
    export HOME=$TMPDIR
    mkdir -p $TMPDIR/compile
    cp ${runtimeJs}/standalone-bundle.mjs $TMPDIR/compile/
    (cd $TMPDIR/compile && bun build --compile \
      --target=bun-linux-${platform.arch} \
      --compile-executable-path=${bun}/bin/bun \
      --no-compile-autoload-dotenv \
      --no-compile-autoload-bunfig \
      --no-compile-autoload-tsconfig \
      --compile-autoload-package-json \
      standalone-bundle.mjs \
      --outfile executor)
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    mkdir -p $out/bin $out/lib/executor
    cp -R . $out/lib/executor/
    install -m 755 $TMPDIR/compile/executor $out/lib/executor/executor
    makeBinaryWrapper $out/lib/executor/executor $out/bin/executor
    runHook postInstall
  '';

  postFixup = lib.optionalString stdenv.hostPlatform.isLinux ''
    autoPatchelf $out/lib/executor/runtime $out/lib/executor/packages
  '';

  meta = {
    description = "Local AI executor with a CLI, local API server, and web UI";
    homepage = "https://github.com/UsefulSoftwareCo/executor";
    license = lib.licenses.mit;
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    mainProgram = "executor";
  };
}
