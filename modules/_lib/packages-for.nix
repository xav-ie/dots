# Calls ./../../packages with the flake-input arguments for `system`, plus the
# caller's package sets. Shared by flake/packages.nix (`#packages.<system>`)
# and the overlay's `pkgs-mine`, which passes the host's own pkgs.
inputs: system: args:
let
  inherit (inputs.nixpkgs) lib;
in
import (inputs.self + "/packages") (
  {
    # ags only builds on linux; null on darwin, where it is unused.
    agsPackages = inputs.ags.packages.${system} or null;
    # ags bundler that keeps each app's JavaScript in its own package; linux-only.
    ags-bundle = inputs.ags-bundle.packages.${system}.default or null;
    # virtual-headset mute CLI for the ags bar; linux-only.
    virtual-headset-ctl = inputs.virtual-headset.packages.${system}.virtual-headset-ctl or null;
    # virtual-headset AGS panel, opened from the bar's right-click; linux-only.
    virtual-headset-panel = inputs.virtual-headset.packages.${system}.virtual-headset-panel or null;
    # morrow calendar app; linux-only, null on darwin (no output there).
    morrow-pkg = inputs.morrow.packages.${system}.default or null;
    # browser-session-mcp (extracted to its own repo); linux-only.
    browser-session-mcp-pkg = inputs.browser-session-mcp.packages.${system}.default or null;
    # scribe dictation client (extracted to its own repo); linux-only.
    scribe-desktop-pkg = inputs.scribe-desktop.packages.${system}.default or null;
    sketchybar-icons-pkg = inputs.sketchybar-icons.packages.${system}.default or null;
    # virtual-headset's macOS agent (for sketchybar and skhd); used on darwin only.
    virtual-headset-pkg = inputs.virtual-headset.packages.${system}.virtual-headset or null;
    generate-kaomoji = inputs.generate-kaomoji.packages.${system}.default;
    # Compute platform from system string - avoids forcing pkgs.stdenv evaluation
    isDarwin = lib.hasSuffix "-darwin" system;
    isLinux = lib.hasSuffix "-linux" system;
    inherit (inputs)
      bun-demincer-src
      edit-broker-src
      executor-src
      mcp-atlassian-src
      protonmail-mcp-src
      rcsd-src
      rcsd-web-src
      simulstreaming-src
      workspace-mcp-src
      zerobrew-src
      ;
    bar-panels-src = inputs.bar-panels;
    screenshare-ui-src = inputs.screenshare-ui;
    slack-mcp-server-src = inputs.slack-mcp-server;
  }
  // args
)
