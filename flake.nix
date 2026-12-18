{
  description = "Xavier's NixOS";
  inputs = {
    affine.url = "github:xav-ie/AFFiNE?ref=dots/v0.27.4";
    affine.inputs.nixpkgs.follows = "nixpkgs";
    ags-bundle.url = "github:xav-ie/ags-bundle";
    ags-bundle.inputs.ags.follows = "ags";
    ags-bundle.inputs.nixpkgs.follows = "nixpkgs";
    ags.url = "github:aylur/ags";
    ags.inputs.astal.follows = "astal";
    ags.inputs.nixpkgs.follows = "nixpkgs";
    alacritty-theme.url = "github:alexghr/alacritty-theme.nix";
    astal.url = "github:aylur/astal";
    astal.inputs.nixpkgs.follows = "nixpkgs";
    atuin.url = "github:atuinsh/atuin";
    atuin.inputs.crane.follows = "crane";
    atuin.inputs.fenix.follows = "fenix";
    atuin.inputs.flake-compat.follows = "flake-compat";
    atuin.inputs.flake-parts.follows = "flake-parts";
    atuin.inputs.nixpkgs.follows = "nixpkgs";
    # BarPanels, the drop-down panel library screenshare-ui and virtual-headset link.
    bar-panels.url = "github:xav-ie/bar-panels";
    beads.url = "github:steveyegge/beads";
    browser-session-mcp.url = "github:xav-ie/browser-session-mcp";
    browser-session-mcp.inputs.nixpkgs.follows = "nixpkgs";
    browser-session-mcp.inputs.crane.follows = "crane";
    browser-session-mcp.inputs.flake-parts.follows = "flake-parts";
    browser-session-mcp.inputs.rust-overlay.follows = "rust-overlay";
    browser-session-mcp.inputs.treefmt-nix.follows = "treefmt-nix";
    collie.url = "github:AltanS/collie";
    collie.inputs.nixpkgs.follows = "nixpkgs";
    ctpv.url = "github:xav-ie/ctpv-nix";
    flake-parts.url = "github:hercules-ci/flake-parts";
    generate-kaomoji.url = "github:xav-ie/generate-kaomoji";
    hardware.url = "github:nixos/nixos-hardware";
    hardware.inputs.nixpkgs.follows = "nixpkgs";
    herdr.url = "github:xav-ie/herdr/nushell-completions";
    herdr.inputs.nixpkgs.follows = "nixpkgs-bleeding";
    herdr.inputs.rust-overlay.follows = "rust-overlay";
    herdr-oil.url = "github:xav-ie/herdr-oil";
    herdr-park.url = "github:xav-ie/herdr-park";
    home-manager.url = "github:nix-community/home-manager";
    hyprland.url = "git+https://github.com/hyprwm/Hyprland?submodules=1";
    # xdph pulls its own hyprgraphics, which duplicates the one hyprland already
    # pins. Both come from hyprwm and release in lockstep, so point xdph at
    # hyprland's copy. A follows target need not be a root input.
    hyprland.inputs.xdph.inputs.hyprgraphics.follows = "hyprland/hyprgraphics";
    import-tree.url = "github:vic/import-tree";
    mcp-nixos.url = "github:utensils/mcp-nixos";
    morlana.url = "github:ryanccn/morlana";
    morrow.url = "git+ssh://git@github.com/xav-ie/morrow";
    morrow.inputs.nixpkgs.follows = "nixpkgs";
    morrow.inputs.ags-bundle.follows = "ags-bundle";
    morrow.inputs.ags.follows = "ags";
    morrow.inputs.treefmt-nix.follows = "treefmt-nix";
    neverest.url = "github:pimalaya/neverest";
    neverest.inputs.fenix.follows = "fenix";
    neverest.inputs.nixpkgs.follows = "nixpkgs";
    nix-auto-follow.url = "github:xav-ie/nix-auto-follow/feat-consolidation";
    nix-darwin.url = "github:LnL7/nix-darwin";
    nix-darwin-tcc.url = "github:xav-ie/nix-darwin-tcc";
    nix-homebrew.url = "github:zhaofengli-wip/nix-homebrew";
    nix-homebrew.inputs.brew-src.follows = "brew-src";
    # Parallel derivationStrict (DeterminateSystems/nix-src#572): system eval
    # 37s → 20s with eval-cores = 0. Back to stock nix once it ships.
    nix-src.url = "github:DeterminateSystems/nix-src/auto-parallelize";
    nixpkgs-bleeding.url = "github:nixos/nixpkgs/nixos-unstable";
    # Home Assistant 2026.12.2 (orjson security fix) ahead of nixos-unstable.
    # Drop once nixos-unstable carries it.
    nixpkgs-hass.url = "github:nixos/nixpkgs/c794b77c26cc";
    nixpkgs-stable.url = "github:nixos/nixpkgs/nixos-26.05";
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    nuenv.url = "github:xav-ie/nuenv";
    nufmt.url = "github:nushell/nufmt";
    # Deliberately no `nufmt.inputs.nixpkgs.follows`: nufmt's flake pins
    # rustPackages_1_97 by name, which this nixpkgs does not carry. Also listed
    # in flake-edit.toml's ignore list so `just dedupe` stops re-adding it.
    openspec.url = "github:Fission-AI/OpenSpec";
    openspec.inputs.nixpkgs.follows = "nixpkgs";
    # uv2nix trio: pure builds of PyPI apps from a uv.lock (ga4-mcp)
    pyproject-nix.url = "github:pyproject-nix/pyproject.nix";
    pyproject-build-systems.url = "github:pyproject-nix/build-system-pkgs";
    uv2nix.url = "github:pyproject-nix/uv2nix";
    quadlet-nix.url = "github:SEIAROTg/quadlet-nix";
    # Rex's own flake: the rex CLI, its terminfo entry and ssh guard, and a
    # home-manager module. Preview channel, matching the Rex.app build.
    rex.url = "https://pkgs.superlogical.com/rex/nix/preview.tar.gz";
    rex.inputs.nixpkgs.follows = "nixpkgs";
    scribe.url = "github:xav-ie/scribe";
    scribe.inputs.nixpkgs.follows = "nixpkgs";
    scribe-desktop.url = "git+ssh://git@github.com/xav-ie/scribe-desktop";
    scribe-desktop.inputs.nixpkgs.follows = "nixpkgs";
    scribe-desktop.inputs.ags-bundle.follows = "ags-bundle";
    scribe-desktop.inputs.ags.follows = "ags";
    # Main flake has no inputs; dev/ holds its pinned nixpkgs.
    screenshare-ui.url = "git+ssh://git@github.com/xav-ie/screenshare-ui";
    search-browser-src.url = "github:driceroland/Search";
    search-browser-src.flake = false;
    sketchybar-icons.url = "github:xav-ie/sketchybar-icons";
    sketchybar-icons.inputs.nixpkgs.follows = "nixpkgs";
    sketchybar-icons.inputs.flake-parts.follows = "flake-parts";
    sketchybar-icons.inputs.treefmt-nix.follows = "treefmt-nix";
    sketchybar-src.url = "github:FelixKratz/SketchyBar/v2.24.1";
    sketchybar-src.flake = false;
    sops-nix.url = "github:Mic92/sops-nix";
    tetherbug.url = "github:xav-ie/Tetherbug";
    tetherbug.inputs.nixpkgs.follows = "nixpkgs";
    virtual-headset.url = "github:xav-ie/virtual-headset";
    wyoming-kitten.url = "github:xav-ie/wyoming-kitten";
    wyoming-kitten.inputs.nixpkgs.follows = "nixpkgs";
    nix-vscode-extensions.url = "github:nix-community/nix-vscode-extensions";
    nix-vscode-extensions.inputs.nixpkgs.follows = "nixpkgs";
    xdusk.url = "github:xav-ie/xdusk";
    xdusk.inputs.nixpkgs.follows = "nixpkgs";
    xdusk.inputs.treefmt-nix.follows = "treefmt-nix";
    xdusk.inputs.flake-parts.follows = "flake-parts";
    xdusk.inputs.import-tree.follows = "import-tree";
    systems.url = "github:xav-ie/dots-systems";
    treefmt-nix.url = "github:numtide/treefmt-nix";
    zjstatus.url = "github:dj95/zjstatus";
    # TODO: figure out how to use from misterio and vimjoyer
    # impermanence.url = "github:nix-community/impermanence";
    # nix-colors.url = "github:misterio77/nix-colors";

    # transitive deps that are used by multiple inputs
    crane.url = "github:ipetkov/crane";
    disko.url = "github:nix-community/disko";
    disko.inputs.nixpkgs.follows = "nixpkgs";
    terranix.url = "github:terranix/terranix";
    terranix.inputs.nixpkgs.follows = "nixpkgs";
    terranix.inputs.flake-parts.follows = "flake-parts";
    terranix.inputs.import-tree.follows = "import-tree";
    terranix.inputs.systems.follows = "systems";
    fenix.url = "github:nix-community/fenix";
    fenix.inputs.nixpkgs.follows = "nixpkgs";
    fenix.inputs.rust-analyzer-src.follows = "rust-analyzer-src";
    flake-compat.url = "github:edolstra/flake-compat";
    flake-utils.url = "github:numtide/flake-utils";
    gitignore.url = "github:hercules-ci/gitignore.nix";
    nixpkgs-lib.url = "github:nix-community/nixpkgs.lib";
    rust-analyzer-src.url = "github:rust-lang/rust-analyzer/nightly";
    rust-analyzer-src.flake = false;
    rust-overlay.url = "github:oxalica/rust-overlay";

    # overrides
    alacritty-theme-themes.flake = false;
    alacritty-theme-themes.url = "github:alacritty/alacritty-theme";
    alacritty-theme.inputs.alacritty-theme.follows = "alacritty-theme-themes";
    flake-parts.inputs.nixpkgs-lib.follows = "nixpkgs-lib-v1-merge";
    # before v2 merge check
    nixpkgs-lib-v1-merge.url = "github:nix-community/nixpkgs.lib/a73b9c743612e4244d865a2fdee11865283c04e6";

    # vendored
    # Claude Code marketplaces (pinned for reproducibility)
    claude-marketplace-context-mode.flake = false;
    claude-marketplace-context-mode.url = "github:mksglu/context-mode/v2.2.20";
    claude-marketplace-egm.flake = false;
    claude-marketplace-egm.url = "github:google/elephant-goldfish-model";
    claude-marketplace-official.flake = false;
    claude-marketplace-official.url = "github:anthropics/claude-plugins-official";
    claude-marketplace-outsmartly.flake = false;
    claude-marketplace-outsmartly.url = "git+ssh://git@github.com/outsmartly/claude-plugins";
    claude-marketplace-lsps.flake = false;
    claude-marketplace-lsps.url = "github:Piebald-AI/claude-code-lsps";
    claude-marketplace-osgrep.flake = false;
    claude-marketplace-osgrep.url = "github:Ryandonofrio3/osgrep";
    claude-marketplace-ponytail.flake = false;
    claude-marketplace-ponytail.url = "github:DietrichGebert/ponytail";
    claude-marketplace-prismantis.flake = false;
    claude-marketplace-prismantis.url = "github:NahumLitvin/prismantis";
    claude-marketplace-runpod.flake = false;
    claude-marketplace-runpod.url = "github:runpod/runpod-plugins-official";
    claude-marketplace-terminal-browser.flake = false;
    claude-marketplace-terminal-browser.url = "github:zenbu-labs/terminal-browser";
    claude-marketplace-wakatime.flake = false;
    claude-marketplace-wakatime.url = "github:wakatime/claude-code-wakatime";

    glsl_analyzer.flake = false;
    glsl_analyzer.url = "github:xav-ie/glsl_analyzer/format";
    brew-src.flake = false;
    brew-src.url = "github:Homebrew/brew/7.0.9";
    homebrew-bundle.flake = false;
    homebrew-bundle.url = "github:homebrew/homebrew-bundle";
    homebrew-cask.flake = false;
    homebrew-cask.url = "github:homebrew/homebrew-cask";
    homebrew-core.flake = false;
    homebrew-core.url = "github:homebrew/homebrew-core";
    obs-backgroundremoval.flake = false;
    obs-backgroundremoval.url = "github:royshil/obs-backgroundremoval";
    simulstreaming-src.url = "github:ufal/SimulStreaming";
    simulstreaming-src.flake = false;
    mcp-atlassian-src.url = "github:sooperset/mcp-atlassian/v0.23.1";
    mcp-atlassian-src.flake = false;
    slack-mcp-server.url = "github:korotovsky/slack-mcp-server/v1.3.0";
    slack-mcp-server.flake = false;
    protonmail-mcp-src.url = "github:barhatch/protonmail-mcp-server";
    protonmail-mcp-src.flake = false;
    gtm-mcp-src.url = "github:stape-io/google-tag-manager-mcp-server/994b962e00bd935f79f331c431f6f67e60354835";
    gtm-mcp-src.flake = false;
    # v2: 2.0.0-beta.23, tag executor@2.0.0-beta.23. Pinned by commit; the tag
    # name's "@" is awkward to encode in a flake ref.
    executor-src.url = "github:UsefulSoftwareCo/executor/d624b7dbd5f4b45d4ffe6d6b5eda7ba8aeafdbe8";
    executor-src.flake = false;
    bun-demincer-src.url = "github:xav-ie/bun-demincer/fix/linux-dataStart-byte-count";
    bun-demincer-src.flake = false;
    macos-corner-fix-src.url = "github:m4rkw/macos-corner-fix/147f2708cb468475567139acbad7d714859a4b67";
    macos-corner-fix-src.flake = false;
    workspace-mcp-src.url = "github:gemini-cli-extensions/workspace/preview-2026-08-03";
    workspace-mcp-src.flake = false;
    zerobrew-src.url = "github:lucasgelfond/zerobrew";
    zerobrew-src.flake = false;
    # Private fork of maxghenis/openmessage, stripped to Google Messages
    # (SMS/RCS). Fetched over ssh with the invoking user's key.
    rcsd-src.url = "git+ssh://git@github.com/xav-ie/rcsd.git";
    rcsd-src.flake = false;
    # Private edit-broker: the local edit-prediction service cursortab (nvim)
    # talks to. Fetched over ssh with the invoking user's key.
    edit-broker-src.url = "git+ssh://git@github.com/xav-ie/edit-broker.git";
    edit-broker-src.flake = false;
    # rcsd's web client.
    rcsd-web-src.url = "git+ssh://git@github.com/xav-ie/rcsd-web.git";
    rcsd-web-src.flake = false;
    # refguard, the reference leak checker (modules/home/refguard.nix and the
    # mcp-proxy's refguard-proxy). Private; fetched over ssh.
    refguard-src.url = "git+ssh://git@github.com/xav-ie/refguard.git";
    refguard-src.flake = false;

    # no way around this :/
    alacritty-theme.inputs.flake-parts.follows = "flake-parts";
    alacritty-theme.inputs.nixpkgs.follows = "nixpkgs";
    beads.inputs.nixpkgs.follows = "nixpkgs";
    ctpv.inputs.flake-utils.follows = "flake-utils";
    ctpv.inputs.nixpkgs.follows = "nixpkgs";
    flake-utils.inputs.systems.follows = "systems";
    generate-kaomoji.inputs.flake-utils.follows = "flake-utils";
    generate-kaomoji.inputs.nixpkgs.follows = "nixpkgs";
    gitignore.inputs.nixpkgs.follows = "nixpkgs";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";
    hyprland.inputs.nixpkgs.follows = "nixpkgs";
    hyprland.inputs.systems.follows = "systems";
    hyprland.inputs.pre-commit-hooks.inputs.flake-compat.follows = "flake-compat";
    mcp-nixos.inputs.flake-parts.follows = "flake-parts";
    mcp-nixos.inputs.nixpkgs.follows = "nixpkgs";
    morlana.inputs.nixpkgs.follows = "nixpkgs";
    # neverest takes no `follows`: it builds against the rust toolchain its own
    # `fenix` input pins, and the vendored `io-imap` only compiles on rustc
    # newer than 1.91.

    nix-auto-follow.inputs.nixpkgs.follows = "nixpkgs";
    nix-darwin.inputs.nixpkgs.follows = "nixpkgs";
    nuenv.inputs.nixpkgs.follows = "nixpkgs";
    nuenv.inputs.systems.follows = "systems";
    rust-overlay.inputs.nixpkgs.follows = "nixpkgs";
    sops-nix.inputs.nixpkgs.follows = "nixpkgs";
    treefmt-nix.inputs.nixpkgs.follows = "nixpkgs";
    virtual-headset.inputs.crane.follows = "crane";
    virtual-headset.inputs.flake-parts.follows = "flake-parts";
    virtual-headset.inputs.home-manager.follows = "home-manager";
    virtual-headset.inputs.nixpkgs.follows = "nixpkgs";
    virtual-headset.inputs.nuenv.follows = "nuenv";
    virtual-headset.inputs.systems.follows = "systems";
    virtual-headset.inputs.treefmt-nix.follows = "treefmt-nix";
    virtual-headset.inputs.ags-bundle.follows = "ags-bundle";
    virtual-headset.inputs.ags.follows = "ags";
    virtual-headset.inputs.bar-panels.follows = "bar-panels";
    virtual-headset.inputs.nix-darwin.follows = "nix-darwin";
    zjstatus.inputs.crane.follows = "crane";
    zjstatus.inputs.flake-utils.follows = "flake-utils";
    zjstatus.inputs.nixpkgs.follows = "nixpkgs";
    zjstatus.inputs.rust-overlay.follows = "rust-overlay";
  };

  # Dendritic: every *.nix under ./modules is a flake-parts module, auto-imported
  # by import-tree. Flake-level machinery lives in ./modules/flake, nixos/darwin/
  # home config in concern files, and the hosts in ./modules/hosts assemble them.
  outputs =
    inputs@{ flake-parts, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      imports = [
        (inputs.import-tree ./modules)
      ];
    };
}
