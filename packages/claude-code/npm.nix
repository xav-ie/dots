{
  pkgs,
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  makeBinaryWrapper,
  nodejs_25,
  nushell,
  rcodesign,
  bun-demincer-src,
}:
let
  common = import ./common.nix { inherit pkgs; };

  sourcesData = ./sources.json |> builtins.readFile |> builtins.fromJSON;
  inherit (sourcesData.npm) version sources;

  sourceInfo =
    sources.${stdenv.hostPlatform.system}
      or (throw "Unsupported system: ${stdenv.hostPlatform.system}");

  # npm publishes one tarball per platform; the native binary is at `package/claude`.
  src = fetchurl {
    url = "https://registry.npmjs.org/@anthropic-ai/claude-code-${sourceInfo.platform}/-/claude-code-${sourceInfo.platform}-${version}.tgz";
    inherit (sourceInfo) hash;
  };

  splicer = ./splice.nu;

  # Patches are sed scripts against minified JS. `ident` matches one minified
  # identifier; `capture` also records it as the next \N group.
  ident = "[A-Za-z_$][A-Za-z0-9_$]*";
  capture = "\\(${ident}\\)";
  sed = script: "-e '${script}'";

  # Add `{ name = "…"; args = sed ''s|…|…|g''; }` entries to modify the CLI. Empty
  # means the tarball binary is installed as-is, skipping extract + splice.
  patches = [
    # Markdown text runs through a no-op hook right before the `owner/repo#123`
    # issue linker:
    #   function Yt(e,t,n=uw(),r){return e}function Jt(e,t,n=uw()){…c+dw(`https://…
    # Fill it in to link scheme-less `host.tld/path` text as https. Unlinked,
    # the terminal sees a relative file path, and Ghostty refuses to `open` it.
    # A path segment is required so filenames like `npm.nix` stay plain, and
    # text naming an existing path under the cwd is left alone. The link helper
    # (`dw`) is minified, so it is captured from the issue linker.
    {
      name = "bare-domain-links";
      args = sed ''s#function ${capture}(${capture},${capture},${capture}=${capture}(),${ident}){return \2}\(function ${ident}([^{]*{[^`]*+\)${capture}(`https:#function \1(\2,\3,\4=\5()){if(!\4)return \2;return \2.replace(/(^|[\\s(\\[<"\\x27])((?:[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?\\.)+[A-Za-z]{2,}\\/[^\\s<>"\\x27`)\\]]*[^\\s<>"\\x27`)\\].,;:!?])/g,(m,p,h)=>process.getBuiltinModule("fs").existsSync(h)?m:p+\7("https://"+h,h,{themeName:\3,supportsHyperlinks:\4}))}\6\7(`https:#g'';
    }
    # A fenced code block holding only a URL renders as plain code, so the
    # terminal gets no OSC 8 target, and Claude's own hard wrap splits a long
    # URL into rows nothing can rejoin. Inline code already links a lone URL;
    # do the same for fenced blocks, keeping the code color. The link helper
    # and link capability are minified, so they are captured from the codespan
    # case that follows.
    {
      name = "code-block-links";
      args = sed ''s@\(case"code":{let ${ident}=${capture}\.lang??"";\)\(if(!${ident}&&\2\.codeBlockStyle!=="indented")return \2\.text\.replace(/\\S(?:\.\*\\S)?/g,${capture}("permission",${capture}))+${capture}\)\([^@]*case"codespan":[^@]*if(${capture}&&![^@]*URL\.canParse([^)]*))return ${capture}(\)@\1if(\8\&\&/^https?:\\/\\/\\S+$/.test(\2.text.trim())\&\&URL.canParse(\2.text.trim()))return \9(\2.text.trim(),\4("permission",\5)(\2.text.trim()),{themeName:\5,supportsHyperlinks:!0})+\6;\3\7@g'';
    }
    # A mouse selection starting left of a blockquote copies its `▎ ` gutter.
    # Strip it from each copied line before the rows are joined:
    #   …n.scrolledOffBelowSW[T]);return v.join(`\n`)
    {
      name = "copy-without-quote-gutter";
      args = sed ''s#\(scrolledOffBelowSW\[${ident}\]);return ${ident}\)\.join(`$#\1.map((l)=>l.replace(/^ *(\\u258E ?)+/,"")).join(`#'';
    }
    # OSC 8 hyperlinks are only emitted for an allowlist of TERM_PROGRAMs, and
    # herdr sets its own. herdr re-emits OSC 8 to the outer terminal, so allow
    # it: a long URL wrapped onto several lines then stays one clickable link.
    # Patched rather than FORCE_HYPERLINK, which Bash tool children would inherit.
    {
      name = "herdr-hyperlinks";
      args = sed ''s#=\["ghostty","Hyper","kitty"#=["herdr","ghostty","Hyper","kitty"#g'';
    }
    # Prompts render through a markdown lexer with the link, autolink and url
    # tokenizers stubbed out:
    #   …lheading(){return},link(){return},autolink(){return},url(){return},escape(){return}…
    # so a URL the user pasted stays plain text that Claude hard-wraps into rows
    # nothing can rejoin. Restore the url tokenizer alone: bare URLs become
    # OSC 8 links, while `[text](url)` and `<url>` still show as typed.
    {
      name = "prompt-url-links";
      args = sed ''s#\(,link(){return},autolink(){return}\),url(){return}\(,escape(){return}\)#\1\2#g'';
    }
    # The vim mode indicator renders as a dim ink Text node:
    #   Vsc=mao?rs.jsxs(_,{dimColor:!0,children:["-- ",E_t," --"]},"vim-indicator"):null
    # Swap dimColor for a per-mode color. Done here rather than in the statusline
    # (via statusLine.hideVimModeIndicator) because the statusline only re-runs on
    # events, so a mode switch there visibly lags; this node re-renders instantly.
    # The mode variable is minified, so it is captured rather than named. Colors
    # are theme names, not ANSI names — this Text component resolves them through
    # the theme (success/error/warning/suggestion/autoAccept/claude/...), and an
    # unknown name like "green" silently falls back to default white.
    {
      name = "vim-mode-colors";
      args = sed ''s#{dimColor:!0,children:\["-- ",${capture}," --"\]}#{color:(\1==="INSERT"?"success":\1==="VISUAL"||\1==="VISUAL LINE"?"autoAccept":\1==="REPLACE"?"error":"suggestion"),children:["-- ",\1," --"]}#g'';
    }
  ];

  # sed against minified upstream silently no-ops once the code shape moves, so
  # every patch is checked: no JS module changed fails the build.
  applyPatches =
    patches
    |> lib.concatMapStringsSep "\n" (
      p: # sh
      ''
        cp -a extracted extracted.pre
        (cd extracted && sed -i ${p.args} $targets)
        if diff -rq extracted extracted.pre > /dev/null; then
          echo "claude-code patch '${p.name}' matched nothing — upstream shape changed"
          exit 1
        fi
        rm -rf extracted.pre
      ''
    );

  splicePatched = # sh
    ''
      # 1. Extract every JS module from the Bun-compiled binary. Upstream
      #    code-splits, so a patch target can live in any chunk, not just
      #    the entry module.
      mkdir extracted
      node ${bun-demincer-src}/src/extract.mjs claude-original extracted
      cp -a extracted extracted.orig
      targets=$(cd extracted && { ls *.js; node -p 'require("./manifest.json").entryPoint.split("/").pop()'; } | sort -u)

      # 2. Apply patches in-place across all JS modules.
      ${applyPatches}

      # 3. Splice the modules that actually changed back into the Bun binary.
      #    Only those modules lose their JSC bytecode cache and get re-parsed
      #    at launch; the rest of the CLI still starts from cache.
      changed=$(cd extracted && for f in $targets; do cmp -s "$f" "../extracted.orig/$f" || echo "$f"; done)
      nu ${splicer} claude-original extracted "$out/bin/.claude-wrapped" $changed
    '';

  installBinary =
    if patches == [ ] then ''cp claude-original "$out/bin/.claude-wrapped"'' else splicePatched;
in
stdenv.mkDerivation {
  pname = "claude-code";
  inherit version src;

  # The npm tarball unpacks to ./package/claude — let stdenv handle unpacking.
  dontBuild = true;
  dontStrip = true;

  nativeBuildInputs = [
    makeBinaryWrapper
    nodejs_25
    nushell
  ]
  ++ lib.optionals stdenv.hostPlatform.isLinux [ autoPatchelfHook ]
  ++ lib.optionals stdenv.hostPlatform.isDarwin [ rcodesign ];

  installPhase = ''
    runHook preInstall

    # Stdenv unpacked the tarball to ./package/. Copy out the native binary.
    cp claude claude-original
    chmod +w claude-original

    mkdir -p "$out/bin"
    ${installBinary}
    chmod +x "$out/bin/.claude-wrapped"

    # splice.nu edits bytes inside the __BUN segment, so segment offsets stay
    # valid but the original adhoc signature now covers stale bytes. macOS
    # arm64 SIGKILLs binaries with broken signatures, so re-sign with rcodesign.
    ${lib.optionalString (stdenv.hostPlatform.isDarwin && patches != [ ]) ''
      rcodesign sign "$out/bin/.claude-wrapped"
    ''}

    # 4. Wrap with env vars and PATH (shared with the native package).
    wrapProgram "$out/bin/.claude-wrapped" \
      ${common.wrapperArgs} \
      --argv0 claude
    mv "$out/bin/.claude-wrapped" "$out/bin/claude"

    runHook postInstall
  '';

  meta = common.meta "Claude Code - npm tarball binary, patchable via the `patches` list" // {
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
      "x86_64-darwin"
      "aarch64-darwin"
    ];
  };
}
