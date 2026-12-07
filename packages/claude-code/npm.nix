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

  # Startup mascot palettes, one picked at random per session (see the
  # mascot-palettes patch). Each is a `paint(column, row)` returning an
  # `rgb(…)` string; preview candidates by drawing them over the mascot's
  # glyphs in a truecolor terminal. A `split` palette also paints the lower
  # half of the body row in its row 2 (feet) color.
  split = paint: "Object.assign(${paint},{split:1})";

  # The pixel mascot for Kitty graphics terminals (see the mascot-pixels
  # patch): the variants module with its exports stripped, then the runtime,
  # as one function body.
  mascotKitty = pkgs.writeText "claude-mascot-kitty.js" (
    lib.replaceStrings [ "\nexport " ] [ "\n" ] (builtins.readFile ./mascot/variants.mjs)
    + builtins.readFile ./mascot/runtime.js
  );
  mascotPalettes = [
    # aurora
    ''(x,y)=>{let s=[[80,255,160],[60,200,220],[170,110,255]],t=Math.max(0,Math.min(1,(x+y*0.6)/10))*(s.length-1),i=Math.min(s.length-2,Math.floor(t)),f=t-i,c=s[i].map((v,j)=>Math.round(v+(s[i+1][j]-v)*f));return"rgb("+c+")"}''
    # bi flag
    (split ''(x,y)=>"rgb("+["214,2,112","155,79,150","0,56,168"][y]+")"'')
    # candy
    ''(x,y)=>"rgb("+((x+y)%2?"255,255,255":"255,90,120")+")"''
    # cotton candy
    ''(x,y)=>{let s=[[255,160,220],[200,170,255],[140,210,255]],t=Math.max(0,Math.min(1,(x+y*0.6)/10))*(s.length-1),i=Math.min(s.length-2,Math.floor(t)),f=t-i,c=s[i].map((v,j)=>Math.round(v+(s[i+1][j]-v)*f));return"rgb("+c+")"}''
    # fire
    (split ''(x,y)=>{let s=[[255,230,90],[255,140,40],[220,40,40]],t=Math.max(0,Math.min(1,y/2))*(s.length-1),i=Math.min(s.length-2,Math.floor(t)),f=t-i,c=s[i].map((v,j)=>Math.round(v+(s[i+1][j]-v)*f));return"rgb("+c+")"}'')
    # gold
    ''(x,y)=>{let s=[[255,240,170],[230,180,60],[180,120,30]],t=Math.max(0,Math.min(1,(x+y*1.5)/12))*(s.length-1),i=Math.min(s.length-2,Math.floor(t)),f=t-i,c=s[i].map((v,j)=>Math.round(v+(s[i+1][j]-v)*f));return"rgb("+c+")"}''
    # lava lamp
    ''(x,y)=>{let s=[[255,80,120],[255,170,60],[255,80,120]],t=Math.max(0,Math.min(1,(x*0.7+y)/9))*(s.length-1),i=Math.min(s.length-2,Math.floor(t)),f=t-i,c=s[i].map((v,j)=>Math.round(v+(s[i+1][j]-v)*f));return"rgb("+c+")"}''
    # matrix
    (split ''(x,y)=>{let s=[[180,255,180],[40,220,90],[0,120,50]],t=Math.max(0,Math.min(1,y/2))*(s.length-1),i=Math.min(s.length-2,Math.floor(t)),f=t-i,c=s[i].map((v,j)=>Math.round(v+(s[i+1][j]-v)*f));return"rgb("+c+")"}'')
    # ocean
    ''(x,y)=>{let s=[[60,220,200],[60,140,255],[150,90,255]],t=Math.max(0,Math.min(1,(x+y*0.6)/10))*(s.length-1),i=Math.min(s.length-2,Math.floor(t)),f=t-i,c=s[i].map((v,j)=>Math.round(v+(s[i+1][j]-v)*f));return"rgb("+c+")"}''
    # rainbow soft
    ''(x,y)=>{let h=(x*26+y*12)%360/60,k=1-Math.abs(h%2-1),c=(h<1?[1,k,0]:h<2?[k,1,0]:h<3?[0,1,k]:h<4?[0,k,1]:h<5?[k,0,1]:[1,0,k]).map(v=>Math.round(100+155*v));return"rgb("+c+")"}''
    # sunset
    ''(x,y)=>{let s=[[255,94,98],[255,153,102],[255,214,120]],t=Math.max(0,Math.min(1,(x+y*0.6)/10))*(s.length-1),i=Math.min(s.length-2,Math.floor(t)),f=t-i,c=s[i].map((v,j)=>Math.round(v+(s[i+1][j]-v)*f));return"rgb("+c+")"}''
    # sunset deep
    ''(x,y)=>{let s=[[120,60,200],[230,70,130],[255,150,80]],t=Math.max(0,Math.min(1,(x+y*0.6)/10))*(s.length-1),i=Math.min(s.length-2,Math.floor(t)),f=t-i,c=s[i].map((v,j)=>Math.round(v+(s[i+1][j]-v)*f));return"rgb("+c+")"}''
    # trans flag
    (split ''(x,y)=>"rgb("+["91,206,250","245,169,184","255,255,255"][y]+")"'')
    # vaporwave
    ''(x,y)=>{let s=[[255,113,206],[185,103,255],[1,205,254]],t=Math.max(0,Math.min(1,(x+y*0.6)/10))*(s.length-1),i=Math.min(s.length-2,Math.floor(t)),f=t-i,c=s[i].map((v,j)=>Math.round(v+(s[i+1][j]-v)*f));return"rgb("+c+")"}''
  ];

  # Add `{ name = "…"; args = sed ''s|…|…|g''; }` entries to modify the CLI. Empty
  # means the tarball binary is installed as-is, skipping extract + splice.
  patches = [
    # Markdown text runs through the `owner/repo#123` issue linker:
    #   …promptMode:o,windowed:l}){if(o)return e;let a=Ft(e,n,s);…
    #   function Ft(e,t,n=NR()){…f+OE(`https://…
    # Wrap its result to link scheme-less `host.tld/path` text as https. Unlinked,
    # the terminal sees a relative file path, and Ghostty refuses to `open` it.
    # A path segment is required so filenames like `npm.nix` stay plain, and
    # text naming an existing path under the cwd is left alone. The link helper
    # (`OE`) is minified, so it is captured from the issue linker.
    {
      name = "bare-domain-links";
      args = sed ''s#\(promptMode:${ident},windowed:${ident}}){if(${ident})return ${capture};let ${ident}=\)${capture}(\2,${capture},${capture})\([^`]*\)${capture}(`https:#\1((__s,__t,__h)=>__h?__s.replace(/(^|[\\s(\\[<"\\x27])((?:[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?\\.)+[A-Za-z]{2,}\\/[^\\s<>"\\x27`)\\]]*[^\\s<>"\\x27`)\\].,;:!?])/g,(__m,__p,__d)=>process.getBuiltinModule("fs").existsSync(__d)?__m:__p+\7("https://"+__d,__d,{themeName:__t,supportsHyperlinks:__h})):__s)(\3(\2,\4,\5),\4,\5)\6\7(`https:#g'';
    }
    # A fenced code block holding only a URL renders as plain code, so the
    # terminal gets no OSC 8 target, and Claude's own hard wrap splits a long
    # URL into rows nothing can rejoin. Inline code already links a lone URL;
    # do the same for fenced blocks, keeping the code color. The link helper
    # and link capability are minified, so they are captured from the codespan
    # case that follows.
    {
      name = "code-block-links";
      args = sed ''s@\(case"code":{let ${ident}=${capture}\.lang??"";\)\(if(!${ident}&&\2\.codeBlockStyle!=="indented")return \2\.text\.replace(/\\S(?:\.\*\\S)?/g,${capture}("permission",${capture}))+${capture}\)\([^@]*case"codespan":[^@]*URL\.canParse([^)]*)&&(${capture}||[^)]*)))return ${capture}(\)@\1if(\8\&\&/^https?:\\/\\/\\S+$/.test(\2.text.trim())\&\&URL.canParse(\2.text.trim()))return \9(\2.text.trim(),\4("permission",\5)(\2.text.trim()),{themeName:\5,supportsHyperlinks:!0})+\6;\3\7@g'';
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
    # The mascot in the startup logo asks a `paint(column, row)` callback for
    # each cell's color, defaulting to the body color when no caller passes one:
    #   if(a[11]!==f)C=f??(()=>l)
    # Default to one of mascotPalettes instead, picked once per process so
    # every mascot in a session matches. `rgb(…)` strings skip the theme
    # lookup, so any color works here.
    #
    # Each cell is then drawn by a span renderer that groups glyphs by color:
    #   let b=f.at(-1),u=l===" "&&b?b.color:y(a+t,o);if(b?.color===u)…
    #   …backgroundColor:d==="lid"?t.color:d&&"clawd_background"…
    # For a `split` palette, body row full blocks (█, ▜) become ▀ with the
    # row 2 color as background, so the feet color reaches half a row higher.
    {
      name = "mascot-palettes";
      args = lib.concatStringsSep " " [
        (sed "s#!==${capture})${capture}=\\1??(()=>${ident})#!==\\1)\\2=\\1??[${lib.concatStringsSep "," mascotPalettes}][globalThis.clawdPalette??=Math.floor(Math.random()*${toString (builtins.length mascotPalettes)})]#")
        (sed ''s#let ${capture}=${capture}\.at(-1),${capture}=${capture}===" "&&\1?\1\.color:${capture}(${capture}+${capture},${capture});if(\1?\.color===\3)#let \1=\2.at(-1),\3=\4===" "\&\&\1?\1.color:\5(\6+\7,\8);if(\5.split\&\&\8===1\&\&(\4.charCodeAt(0)===9608||\4.charCodeAt(0)===9628)){\2.push({glyphs:String.fromCharCode(9600),color:\3,bg:\5(\6+\7,2)});continue}if(!\1?.bg\&\&\1?.color===\3)#'')
        (sed ''s#backgroundColor:${capture}==="lid"?${capture}\.color:\1&&"clawd_background"#backgroundColor:\2.bg??(\1==="lid"?\2.color:\1\&\&"clawd_background")#'')
      ];
    }
    # Runs after mascot-palettes, whose span renderer it extends. Where the
    # terminal shows Kitty graphics, the span renderer prints each mascot cell
    # as an image placeholder instead of its block glyph, and mascotKitty
    # uploads and animates the image (see mascot/runtime.js). It runs once, on
    # the first draw, and answers false elsewhere, leaving the block palettes.
    # Lid (blink) spans keep the image's color so the image stays shown, and
    # eye spans keep their dark background behind the image's eye holes. The
    # runtime is embedded base64 so its source needs no sed escaping.
    {
      name = "mascot-pixels";
      args = lib.concatStringsSep " " [
        (sed ''s#function ${capture}({glyphs:${capture},column:${capture},row:${capture},paint:${capture},on:${capture}}){let ${capture}=\[\];for(let\[${capture},${capture}\]of Array\.from(\2)\.entries()){#function \1({glyphs:\2,column:\3,row:\4,paint:\5,on:\6}){let \7=[],K=globalThis.clawdKitty??=(()=>{try{return Function(Buffer.from("__CLAWD_KITTY__","base64").toString())()}catch{return!1}})();for(let[\8,\9]of Array.from(\2).entries()){if(K\&\&\9!==" "){let z=\7.at(-1),q=K.cell(\3+\8,\4);if(z?.kitty)z.glyphs+=q;else \7.push({glyphs:q,color:K.color,kitty:1});continue}#'')
        (sed ''s#color:${capture}==="lid"?"clawd_background":${capture}\.color,backgroundColor:\2\.bg??(#color:\1==="lid"\&\&!\2.kitty?"clawd_background":\2.color,backgroundColor:\2.kitty?\1==="eyes"\&\&"clawd_background":\2.bg??(#'')
        "-e 's#__CLAWD_KITTY__#'\"$(base64 -w0 ${mascotKitty})\"'#'"
      ];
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
