# Based on:
# https://github.com/Misterio77/nix-config/blob/e360a9ecf6de7158bea813fc075f3f6228fc8fc0/pkgs/default.nix
{
  pkgs ? import <nixpkgs>,
  pkgs-unfree ? pkgs, # For packages needing allowUnfree (claude-code)
  pkgs-bleeding ? pkgs, # For packages needing newer Python deps (mcp-atlassian)
  # Platform flags passed from caller to avoid pkgs.stdenv access here
  isDarwin ? pkgs.stdenv.hostPlatform.isDarwin,
  isLinux ? pkgs.stdenv.hostPlatform.isLinux,
  # Bundler the AGS apps build with (inputs.ags-bundle); null on darwin.
  ags-bundle ? null,
  # ags package set (inputs.ags.packages.<system>); null on darwin, unused there.
  agsPackages ? null,
  # virtual-headset mute control CLI (inputs.virtual-headset); linux-only, used
  # by the ags bar. null on darwin.
  virtual-headset-ctl ? null,
  # virtual-headset AGS panel (inputs.virtual-headset); opened from the bar's
  # right-click. linux-only, null on darwin.
  virtual-headset-panel ? null,
  # The morrow calendar app (inputs.morrow.packages.<system>.default); built
  # with default fonts, re-overridden below to track lib/fonts.nix. null on
  # darwin, where morrow has no output and morrow.nix is not imported.
  morrow-pkg ? null,
  # browser-session-mcp, extracted to its own repo
  # (inputs.browser-session-mcp.packages.<system>.default); linux-only.
  browser-session-mcp-pkg ? null,
  # scribe-desktop, from the scribe repo
  # (inputs.scribe.packages.<system>.scribe-desktop);
  # linux-only.
  scribe-desktop-pkg ? null,
  # sketchybar-icons, extracted to its own repo
  # (inputs.sketchybar-icons.packages.<system>.default); darwin-only.
  sketchybar-icons-pkg ? null,
  # virtual-headset's macOS agent (inputs.virtual-headset); darwin-only.
  virtual-headset-pkg ? null,
  # cloudflared bumped in overlays/default.nix, threaded in from packages.nix
  # for ssh-praesidium-route.
  cloudflared,
  # uair patched with PR#31 (overlays/default.nix), threaded in from packages.nix:
  # `uairctl listen` must be newline-delimited and flushed so the AGS bar can
  # stream it. Forwarded to the bar below.
  uair,
  bun-demincer-src,
  edit-broker-src,
  executor-src,
  generate-kaomoji,
  mcp-atlassian-src,
  protonmail-mcp-src,
  rcsd-src,
  rcsd-web-src,
  # screenshare-ui (its main flake has no packages output; callPackage its
  # derivations) and the BarPanels library its app links; darwin-only.
  bar-panels-src,
  screenshare-ui-src,
  simulstreaming-src,
  slack-mcp-server-src,
  workspace-mcp-src,
  writeNuApplication,
  zerobrew-src,
  nix-output-monitor-base ? pkgs.nix-output-monitor,
}:
let
  optionalAttrs = bool: attrSet: if bool then attrSet else { };

  at-computer = pkgs.callPackage ./at-computer { inherit writeNuApplication; };
  firefox-router = pkgs.callPackage ./firefox-router { };
  is-sshed = pkgs.callPackage ./is-sshed { inherit writeNuApplication; };
  notifier = pkgs.callPackage ./notifier { };
  notify = pkgs.callPackage ./notify {
    inherit
      generate-kaomoji
      notify-icons
      ssh-client-host
      writeNuApplication
      ;
    at-computer = if isLinux then at-computer else null;
    notifier = if isDarwin then notifier else null;
  };
  notify-icons = pkgs.callPackage ./notify-icons { };
  rcsd = pkgs.callPackage ./rcsd { src = rcsd-src; };
  ssh-client-host = pkgs.callPackage ./ssh-client-host { inherit writeNuApplication; };
  uair-toggle-and-notify = pkgs.callPackage ./uair-toggle-and-notify { inherit notify; };
in
rec {
  inherit
    firefox-router
    is-sshed
    notify
    notify-icons
    rcsd
    ssh-client-host
    uair-toggle-and-notify
    ;
  default = pkgs.callPackage ./cache-command { };
  affine-mcp = pkgs.callPackage ./affine-mcp { };
  agent-host = pkgs.callPackage ./agent-host { };
  apple-emoji-linux = pkgs.callPackage ./apple-emoji-linux { };
  base-ref = pkgs.callPackage ./base-ref { inherit writeNuApplication; };
  browse = pkgs.callPackage ./browse { inherit ssh-client-host writeNuApplication; };
  cache-command = pkgs.callPackage ./cache-command { };
  dayflow-timeline-proxy = pkgs.callPackage ./dayflow-timeline-proxy { };
  diagram = pkgs.callPackage ./diagram { };
  discord-mcp = pkgs.callPackage ./discord-mcp { };
  # claude-code packages need allowUnfree, passed via pkgs-unfree
  claude-code = pkgs-unfree.callPackage ./claude-code { };
  claude-code-extract = pkgs-unfree.callPackage ./claude-code/extract.nix {
    inherit bun-demincer-src nodejs_25;
  };
  claude-code-npm = pkgs-unfree.callPackage ./claude-code/npm.nix {
    inherit bun-demincer-src nodejs_25;
  };
  claude-code-update = pkgs-unfree.callPackage ./claude-code/update.nix {
    inherit writeNuApplication;
  };
  claude-resume = pkgs.callPackage ./claude-resume { inherit writeNuApplication; };
  ff = pkgs.callPackage ./ff { };
  flint = pkgs.callPackage ./flint { inherit format-staged lint-staged writeNuApplication; };
  format-staged = pkgs.callPackage ./format-staged { inherit writeNuApplication; };
  gh-stack = pkgs-bleeding.callPackage ./gh-stack { };
  git-amend = pkgs.callPackage ./git-amend { inherit writeNuApplication; };
  git-bb = pkgs.callPackage ./git-bb { inherit writeNuApplication; };
  git-log-pr = pkgs.callPackage ./git-log-pr { inherit writeNuApplication; };
  git-prs = pkgs.callPackage ./git-prs { inherit writeNuApplication; };
  git-review = pkgs.callPackage ./git-review { inherit writeNuApplication; };
  git-update-package-lock = pkgs.callPackage ./git-update-package-lock {
    inherit writeNuApplication;
  };
  gp = pkgs.callPackage ./gp { inherit update-pr writeNuApplication; };
  gpw = pkgs.callPackage ./gpw { inherit browse writeNuApplication; };
  grw = pkgs.callPackage ./grw { inherit browse writeNuApplication; };
  herdr-edit = pkgs.callPackage ./herdr-edit { inherit writeNuApplication; };
  herdr-fingers = pkgs.callPackage ./herdr-fingers { };
  herdr-space-headers = pkgs.callPackage ./herdr-space-headers { inherit writeNuApplication; };
  lint-staged = pkgs.callPackage ./lint-staged { inherit writeNuApplication; };
  linux-voice-assistant = pkgs.callPackage ./linux-voice-assistant { };
  localip = pkgs.callPackage ./localip { inherit writeNuApplication; };
  mcp-atlassian = pkgs.callPackage ./mcp-atlassian { inherit mcp-atlassian-src; };
  mcp-sse-client = pkgs.callPackage ./mcp-sse-client { };
  nix-flamegraph = pkgs.callPackage ./nix-flamegraph { inherit writeNuApplication; };
  nodejs_25 = pkgs.callPackage ./nodejs_25 { };
  nix-output-monitor = pkgs.callPackage ./nix-output-monitor {
    nix-output-monitor = nix-output-monitor-base;
  };
  nix-repl = pkgs.callPackage ./nix-repl { inherit writeNuApplication; };
  nom-run = pkgs.callPackage ./nom-run { inherit nix-output-monitor writeNuApplication; };
  nvim = pkgs.callPackage ./nvim { };
  osgrep-indexed = pkgs.callPackage ./osgrep-indexed { };
  pgpod = pkgs.callPackage ./pgpod { inherit writeNuApplication; };
  pr-summary = pkgs.callPackage ./pr-summary { inherit base-ref writeNuApplication; };
  prettier-plugin-toml = pkgs.callPackage ./prettier-plugin-toml { };
  prettier-with-toml = pkgs.callPackage ./prettier-with-toml { inherit prettier-plugin-toml; };
  proton-drive-cli = pkgs.callPackage ./proton-drive-cli { };
  protonmail-mcp = pkgs.callPackage ./protonmail-mcp { src = protonmail-mcp-src; };
  rcsd-web = pkgs.callPackage ./rcsd-web { src = rcsd-web-src; };
  nu_plugin_prompt = pkgs.callPackage ./nu_plugin_prompt { inherit pkgs-bleeding; };
  searcher = pkgs.callPackage ./searcher { inherit writeNuApplication; };
  secrets-diff = pkgs.callPackage ./secrets-diff { };
  slack-mcp-server = pkgs.callPackage ./slack-mcp-server { src = slack-mcp-server-src; };
  ssh-praesidium-route = pkgs.callPackage ./ssh-praesidium-route {
    inherit cloudflared writeNuApplication;
  };
  terminal-browser = pkgs.callPackage ./terminal-browser { };
  toggle-theme = pkgs.callPackage ./toggle-theme { inherit writeNuApplication; };
  toml-merge = pkgs.callPackage ./toml-merge { };
  tsc-filter = pkgs.callPackage ./tsc-filter { inherit writeNuApplication; };
  update-pr = pkgs.callPackage ./update-pr { inherit pr-summary writeNuApplication; };
  wakafetch = pkgs.callPackage ./wakafetch { };
  wakatime-cli = pkgs.callPackage ./wakatime-cli { };
  whisper-transcribe = pkgs.callPackage ./whisper-transcribe {
    inherit writeNuApplication;
  };
  workspace-mcp = pkgs.callPackage ./workspace-mcp { src = workspace-mcp-src; };
  pi-executor = pkgs.callPackage ./pi-executor { };
  pi-readcache = pkgs.callPackage ./pi-readcache { };
  pi-show-diffs = pkgs.callPackage ./pi-show-diffs { };
  # Run as a service by modules/nixos/edit-broker.nix and modules/darwin/edit-broker.nix.
  edit-broker = pkgs.callPackage ./edit-broker { src = edit-broker-src; };

}
// (optionalAttrs isDarwin rec {
  airpods-mode = pkgs.callPackage ./airpods-mode { };
  audio-autoswitch = pkgs.callPackage ./audio-autoswitch { };
  confirm-open = pkgs.callPackage ./confirm-open { };
  fix-yabai = pkgs.callPackage ./fix-yabai { inherit writeNuApplication; };
  focus-daemon = pkgs.callPackage ./focus-daemon { };
  firefox-pip-mover = pkgs.callPackage ./firefox-pip-mover { };
  firefox-router-app = pkgs.callPackage ./firefox-router-app { inherit firefox-router; };
  jitfix = pkgs.callPackage ./jitfix { };
  menubar-reveal = pkgs.callPackage ./menubar-reveal { };
  move-pip = pkgs.callPackage ./move-pip { };
  polish-recording = pkgs.callPackage ./polish-recording { };
  screenshare-ui = pkgs.callPackage "${screenshare-ui-src}/default.nix" {
    bar-panels = pkgs.callPackage "${bar-panels-src}/default.nix" { };
  };
  screenshare-ui-dock-hooks = pkgs.callPackage "${screenshare-ui-src}/dock-hooks.nix" { };
  screenshare-ui-hide-windows = pkgs.callPackage "${screenshare-ui-src}/hide-windows.nix" { };
  sketchybar-battery = pkgs.callPackage ./sketchybar-battery { inherit writeNuApplication; };
  sketchybar-hover = pkgs.callPackage ./sketchybar-hover { };
  sketchybar-icons = sketchybar-icons-pkg;
  zerobrew = pkgs.callPackage ./zerobrew { src = zerobrew-src; };
  virtual-headset = virtual-headset-pkg;
  inherit notifier;
  yubikey-touch-prompt = pkgs.callPackage ./yubikey-touch-prompt { };
})
// (optionalAttrs isLinux rec {
  inherit at-computer;
  askpass = pkgs.callPackage ./askpass {
    inherit ags-bundle agsPackages at-computer;
    fontName = (import ../modules/_lib/fonts.nix { inherit pkgs; }).fonts.name "sans";
  };
  yubikey-touch-popup = pkgs.callPackage ./yubikey-touch-popup {
    inherit ags-bundle agsPackages;
    fontName = (import ../modules/_lib/fonts.nix { inherit pkgs; }).fonts.name "sans";
  };
  bar = pkgs.callPackage ./bar {
    inherit
      ags-bundle
      agsPackages
      notification-center
      pickers
      uair
      uair-toggle-and-notify
      virtual-headset-ctl
      virtual-headset-panel
      ;
    # Plain (non-CUDA) build: the bar only needs the `record toggle` IPC client,
    # which never loads whisper, so it stays out of the heavy GPU closure.
    inherit (pkgs-bleeding) hyprwhspr-rs;
    fontName = (import ../modules/_lib/fonts.nix { inherit pkgs; }).fonts.name "sans";
  };
  browser-session-mcp = browser-session-mcp-pkg;
  cachectl = pkgs.callPackage ./cachectl { inherit writeNuApplication; };
  chrome-headless-shell = pkgs.callPackage ./chrome-headless-shell { };
  claude-overlay = pkgs.callPackage ./claude-overlay { };
  claude-yolo = pkgs.callPackage ./claude-yolo { };
  dayflow-linux = pkgs.callPackage ./dayflow-linux { };
  executor = pkgs.callPackage ./executor { inherit executor-src; };
  move-active = pkgs.callPackage ./move-active { inherit writeNuApplication; };
  # Built upstream in the morrow flake; override only the fonts so it tracks the
  # same lib/fonts.nix `sans`/`mono` families as the rest of the GTK config.
  morrow = morrow-pkg.override {
    fontName = (import ../modules/_lib/fonts.nix { inherit pkgs; }).fonts.name "sans";
    monoFont = (import ../modules/_lib/fonts.nix { inherit pkgs; }).fonts.name "mono";
  };
  notification-center = pkgs.callPackage ./notification-center {
    inherit ags-bundle agsPackages;
    fontName = (import ../modules/_lib/fonts.nix { inherit pkgs; }).fonts.name "sans";
  };
  openrgb-appimage = pkgs.callPackage ./openrgb-appimage { };
  pickers = pkgs.callPackage ./pickers {
    inherit ags-bundle agsPackages;
    fontName = (import ../modules/_lib/fonts.nix { inherit pkgs; }).fonts.name "sans";
  };
  pinentry-auto = pkgs.callPackage ./pinentry-auto { };
  power-arbiter = pkgs.callPackage ./power-arbiter { };
  simulstreaming = pkgs.callPackage ./simulstreaming { src = simulstreaming-src; };
  record = pkgs.callPackage ./record { };
  record-section = pkgs.callPackage ./record-section { };
  screencast-border = pkgs.callPackage ./screencast-border {
    inherit ags-bundle agsPackages;
    fontName = (import ../modules/_lib/fonts.nix { inherit pkgs; }).fonts.name "sans";
  };
  # Built upstream in the scribe flake; override only the font.
  scribe-desktop = scribe-desktop-pkg.override {
    fontName = (import ../modules/_lib/fonts.nix { inherit pkgs; }).fonts.name "sans";
  };
  snippet-mcp = pkgs.callPackage ./snippet-mcp { };
  vibe-kanban = pkgs.callPackage ./vibe-kanban { };
})
