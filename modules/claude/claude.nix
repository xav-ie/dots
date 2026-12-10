{
  flake.modules.homeManager.common =
    {
      config,
      inputs,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.programs.claude;

      # Marketplace submodule (no cfg dependency - safe in outer let)
      marketplaceOpts = _: {
        options = {
          repo = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            description = "GitHub repository in owner/repo format; null for a marketplace kept in dots";
            example = "anthropics/claude-plugins-official";
          };

          managedHooks = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = "Declare the marketplace in managed settings so allowManagedHooksOnly runs its plugins' hooks modules (mods), and allowlist each plugin's loopback MCP server. Leave repo null: a managed hooks module loads only in place from a directory marketplace";
          };

          src = lib.mkOption {
            type = lib.types.path;
            description = "Flake input source for the marketplace";
            example = "inputs.claude-marketplace-official";
          };
        };
      };

      # Find input name by matching src path against inputs (pure function, safe)
      findInputName =
        src: lib.attrNames inputs |> lib.findFirst (name: inputs.${name}.outPath or null == "${src}") null;

      # A nushell hook script, deployed as two files:
      #   .claude/<name>.nu  -> live, out-of-store symlink (edit without rebuild)
      #   .claude/<name>     -> store wrapper that execs the *pinned* nushell
      #                         against that live source, passing args through.
      # Hooks must be invoked via the wrapper (~/.claude/<name>), NOT the raw
      # .nu, so the interpreter is always the session nushell rather than
      # whatever `nu` a project's devshell happens to put on PATH first — a
      # mismatched (e.g. older) `nu` otherwise breaks the scripts (this is the
      # same reason statusline was already wrapped this way).
      mkNuHook =
        name:
        let
          src = "${config.dotFilesDir}/modules/claude/${name}.nu";
        in
        {
          ".claude/${name}.nu".source = config.lib.file.mkOutOfStoreSymlink src;
          ".claude/${name}".source = pkgs.writeShellScript "claude-${name}" ''
            exec ${lib.getExe config.programs.nushell.package} --stdin ${src} "$@"
          '';
        };

    in
    {
      options.programs.claude = {
        enable = lib.mkEnableOption "Claude Code CLI";

        nativeInstall = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = ''
            Whether to use the native (Bun-based) installation of Claude Code.

            When true: Uses the pre-compiled native binary (faster startup, but has known issues with editor integration).
            When false: Uses the npm/Node.js version (slower startup, but more reliable editor integration).

            Note: The native version has a known bug where it drops keystrokes in external editors (Ctrl+G).
            Using nativeInstall = false resolves this issue by using the npm installation instead.
          '';
        };

        pluginSyncPackage = lib.mkOption {
          type = lib.types.package;
          description = "The claude-plugin-sync package (default set in config when enabled)";
        };

        marketplaces = lib.mkOption {
          type = lib.types.attrsOf (lib.types.submodule marketplaceOpts);
          # Mergeable: the core set is registered below (config), and each
          # feature module can add its own (e.g. modules/wakatime.nix). Defining
          # it as an option `default` would make any per-key definition drop the
          # whole default, so the base lives in config too.
          default = { };
          description = "Claude Code marketplaces pinned from flake inputs";
          example = lib.literalExpression ''
            {
              "claude-plugins-official" = {
                repo = "anthropics/claude-plugins-official";
                src = inputs.claude-marketplace-official;
              };
            }
          '';
        };
      };

      config = lib.mkIf cfg.enable (
        let
          # Move all expensive computations inside mkIf so they're only evaluated when enabled

          # The update script package (in overlay)
          inherit (pkgs) claude-code-update;

          # Wrapper that cds into the package dir so sources.json resolves
          # regardless of where the command is invoked from.
          claudeCodeUpdateWrapped = pkgs.writeShellScriptBin "claude-code-update" ''
            cd "${config.dotFilesDir}/packages/claude-code"
            exec ${claude-code-update}/bin/claude-code-update "$@"
          '';

          marketplaceInputNames =
            cfg.marketplaces |> lib.mapAttrsToList (_: m: findInputName m.src) |> lib.filter (x: x != null);

          updateMarketplacesPackage = pkgs.writeShellScriptBin "claude-update-marketplaces" ''
            cd "${config.dotFilesDir}"
            exec nix flake lock ${lib.concatMapStringsSep " " (i: "--update-input ${i}") marketplaceInputNames}
          '';

          # Generate known_marketplaces.json from configured marketplaces
          knownMarketplacesJson =
            cfg.marketplaces
            |> lib.mapAttrs (
              name: marketplace:
              {
                source =
                  if marketplace.repo == null then
                    {
                      source = "directory";
                      path = "${config.home.homeDirectory}/.claude/plugins/marketplaces/${name}";
                    }
                  else
                    {
                      source = "github";
                      inherit (marketplace) repo;
                    };
                installLocation = "${config.home.homeDirectory}/.claude/plugins/marketplaces/${name}";
                lastUpdated = "1970-01-01T00:00:00.000Z"; # Managed by Nix, not runtime updates
              }
              # managed-settings declares managedHooks marketplaces under
              # extraKnownMarketplaces (so allowManagedHooksOnly runs their
              # hooks modules). Claude Code marks such an entry, replacing this
              # symlinked file with its own copy unless the mark is already here.
              // lib.optionalAttrs marketplace.managedHooks { declaredByManagedSettings = true; }
            )
            |> builtins.toJSON;

          # osgrep's SessionStart hook launches an `osgrep serve` daemon whose
          # worker pool busy-loops at 100% CPU once indexing finishes, uncapped.
          # The osgrep-index timer already keeps every allowlisted repo indexed,
          # so build a copy of the marketplace with hooks.json neutered and
          # symlink that in. marketplace.src stays the raw input, so
          # findInputName and `claude-update-marketplaces` keep working.
          stripPluginHooks =
            name: src:
            pkgs.runCommand "claude-marketplace-${name}-nohooks" { } ''
              cp -r --no-preserve=mode,ownership ${src} "$out"
              echo '{ "hooks": {} }' > "$out/plugins/${name}/hooks.json"
            '';

          # Apply not-yet-merged fixes (fork branches; upstream has PRs disabled)
          # on top of the pinned context-mode input. Kept off marketplace.src
          # (like stripPluginHooks) so findInputName still resolves the raw
          # input for claude-update-marketplaces.
          patchedContextMode = pkgs.applyPatches {
            name = "context-mode-patched";
            src = inputs.claude-marketplace-context-mode;
            patches =
              map
                (
                  p:
                  pkgs.fetchpatch {
                    name = "context-mode-${p.branch}.patch";
                    url = "https://github.com/xav-ie/context-mode/compare/589d8214d56740a28b5f7bf63167743d586b0b40...${p.head}.diff";
                    inherit (p) hash;
                  }
                )
                [
                  # remove chdir
                  {
                    branch = "no-server-chdir";
                    head = "ed5f1aa856f24ea4c8a9e503ca8dc985add38b1e";
                    hash = "sha256-O+RemxMk02/rzv/BSorzhSsEphkS6TbhaK6Aij5Heec=";
                  }
                  # resolve bun from $PATH
                  {
                    branch = "bun-path-detection";
                    head = "cc86d59d611167a3049e7279e43c33053e6ce875";
                    hash = "sha256-0x5SDMgEXkZk/cjK5utzwi9qJITiHau8dUMGhNT5HuY=";
                  }
                  # bash test portability
                  {
                    branch = "nix-test-bash";
                    head = "48c0ec20d5d77927b22842f7566ddde5f64ec429";
                    hash = "sha256-aHaAdQI9eTw4X59ROFT+ApcrlmkTWLkWP/3bXH5q4lw=";
                  }
                ]
              ++ [
                # Session start text cut to the tool routing (about 0.8k tokens
                # less per session and per subagent prompt).
                ./context-mode-compact-routing-block.patch
                # ctx-* skills are slash commands only; hidden from the model's
                # skill listing.
                ./context-mode-hide-ctx-skills.patch
                # Boot never writes settings.json: managed-settings.json enables
                # the plugin and owns its cache-heal hook.
                ./context-mode-no-settings-writes.patch
              ];
          };

          # prismantis' marketplace installs its plugin from a release archive,
          # a cache copy allowManagedHooksOnly won't run (a managed hooks module
          # loads only in place from its marketplace folder). Unpack the archive
          # its marketplace.json pins into the marketplace and point the entry
          # there. Kept off marketplace.src so findInputName still resolves the
          # raw input.
          prismantisMarketplace =
            let
              src = inputs.claude-marketplace-prismantis;
              plugin = lib.head (lib.importJSON "${src}/.claude-plugin/marketplace.json").plugins;
              archive = pkgs.fetchurl { inherit (plugin.source) url sha256; };
            in
            pkgs.runCommand "claude-marketplace-prismantis-local"
              {
                nativeBuildInputs = [
                  pkgs.jq
                  pkgs.unzip
                ];
              }
              ''
                cp -r --no-preserve=mode,ownership ${src} "$out"
                unzip -q ${archive} -d "$out/release"
                jq '.plugins |= map(.source = "./release")' ${src}/.claude-plugin/marketplace.json \
                  > "$out/.claude-plugin/marketplace.json"
              '';

          # Closing the pane only hid the browser and kept polling the bridge,
          # so neither ever exited; it now stops both. Kept off
          # marketplace.src so findInputName still resolves the raw input.
          patchedTerminalBrowser = pkgs.applyPatches {
            name = "terminal-browser-patched";
            src = inputs.claude-marketplace-terminal-browser;
            patches = [ ./terminal-browser-close-stops-bridge.patch ];
          };

          # Generate home.file entries for marketplace directories
          marketplaceFiles = lib.mapAttrs' (name: marketplace: {
            name = ".claude/plugins/marketplaces/${name}";
            value = {
              source =
                if name == "osgrep" then
                  stripPluginHooks name marketplace.src
                else if name == "context-mode" then
                  patchedContextMode
                else if name == "prismantis" then
                  prismantisMarketplace
                else if name == "terminal-browser" then
                  patchedTerminalBrowser
                # Linked to the working tree, not copied, so a mod edit loads
                # with /reload-plugins and no switch.
                else if name == "mods" then
                  config.lib.file.mkOutOfStoreSymlink "${config.dotFilesDir}/modules/claude/mods"
                else
                  marketplace.src;
            };
          }) cfg.marketplaces;

          # Same ~/.claude/projects/<name> for a repo on every machine and in
          # every worktree; see project-name.sh.
          claude-project-name = pkgs.writeShellApplication {
            name = "claude-project-name";
            runtimeInputs = [ pkgs.git ];
            text = builtins.readFile ./project-name.sh;
          };

          # The wrapper uses this output, so a naming regression fails the build.
          claude-project-name-tested =
            pkgs.runCommand "claude-project-name-tested"
              {
                nativeBuildInputs = [
                  pkgs.git
                  claude-project-name
                ];
              }
              # sh
              ''
                export HOME=$(mktemp -d)
                cd "$HOME"
                check() {
                  got=$(claude-project-name "$1")
                  [ "$got" = "$2" ] || { echo "FAIL $1: got '$got', want '$2'"; exit 1; }
                }
                git init -q Work/foo.bar
                git -C Work/foo.bar -c user.email=t@t -c user.name=t commit -q --allow-empty -m init
                git -C Work/foo.bar worktree add -q --detach "$HOME/Work/foo.bar/wt"
                git -C Work/foo.bar worktree add -q --detach "$HOME/stray-wt"
                git init -q Work/lib
                git -C Work/lib -c user.email=t@t -c user.name=t commit -q --allow-empty -m init
                git -C Work/foo.bar -c protocol.file.allow=always submodule add -q "$HOME/Work/lib" vendor/lib
                mkdir -p Work/foo.bar/sub/dir plain_dir .cfg/r con "$(printf 'a%.0s' $(seq 70))"
                check Work/foo.bar Work-foo-bar
                check Work/foo.bar/sub/dir Work-foo-bar
                check Work/foo.bar/wt Work-foo-bar
                check stray-wt Work-foo-bar
                check Work/foo.bar/vendor/lib Work-foo-bar-vendor-lib
                check plain_dir plain_dir
                check .cfg/r _cfg-r
                check con ""
                check . home
                check / ""
                check "$(printf 'a%.0s' $(seq 70))" ""
                ln -s ${claude-project-name} $out
              '';

          claude-project-migrate = pkgs.writeShellApplication {
            name = "claude-project-migrate";
            runtimeInputs = [
              pkgs.jq
              pkgs.findutils
              claude-project-name-tested
            ];
            text = builtins.readFile ./project-migrate.sh;
          };

          shared_exports = # sh
            ''
              export CLAUDE_CODE_DISABLE_FAST_MODE=1
              export CLAUDE_CONFIG_DIR="$HOME/.claude"
              # Always recompute: a claude started from inside a session (cd elsewhere
              # && claude -p ...) must not inherit its parent's project name.
              unset CLAUDE_CODE_PROJECT_DIR_NAME
              if name=$(${claude-project-name-tested}/bin/claude-project-name) && [ -n "$name" ]; then
                export CLAUDE_CODE_PROJECT_DIR_NAME="$name"
              fi
            '';

          # Native binary wrapper
          claude-native = pkgs.writeShellScriptBin "claude-native" ''
            ${shared_exports}
            export PATH="${config.home.homeDirectory}/.local/bin:$PATH"
            exec ${pkgs.claude-code}/bin/claude "$@"
          '';

          # NPM-based binary wrapper (provides the claude-npm command name)
          claude-npm = pkgs.writeShellScriptBin "claude-npm" ''
            ${shared_exports}
            exec ${pkgs.claude-code-npm}/bin/claude "$@"
          '';

          # Main 'claude' command pointing to the selected version
          selectedClaude =
            if cfg.nativeInstall then
              {
                pkg = claude-native;
                bin = "claude-native";
              }
            else
              {
                pkg = claude-npm;
                bin = "claude-npm";
              };

          # Only user settings (managed policy always loads): a repo's own
          # .claude/settings{,.local}.json and .mcp.json never apply, so it
          # can't set env, apiKeyHelper, hooks or permission rules. That leaves
          # workspace trust guarding nothing but our own status line, so skip it.
          # Dayflow on nox runs its calls through this wrapper (found on its
          # login shell's PATH) from its chatcli folder. WakaTime gets an empty
          # home there, so with no API key it sends none of them as coding
          # time. The timeline calls, picked by name, go through the proxy that
          # stops the model re-typing stored detail lines.
          claude-package = pkgs.writeShellScriptBin "claude" ''
            export CLAUDE_CODE_SANDBOXED=1
            ${lib.optionalString pkgs.stdenv.hostPlatform.isDarwin ''
              if [ "$PWD" = "$HOME/Library/Application Support/Dayflow/chatcli" ]; then
                export WAKATIME_HOME="''${TMPDIR:-/tmp}/dayflow-wakatime"
                mkdir -p "$WAKATIME_HOME"
              fi
              case " $* " in
                *" --name dayflow-timeline "*)
                  exec ${lib.getExe pkgs.pkgs-mine.dayflow-timeline-proxy} \
                    ${selectedClaude.pkg}/bin/${selectedClaude.bin} --setting-sources user "$@"
                  ;;
              esac
            ''}
            exec ${selectedClaude.pkg}/bin/${selectedClaude.bin} --setting-sources user "$@"
          '';

          claudeCarapaceSpec =
            pkgs.runCommand "claude-carapace-spec.yaml"
              {
                nativeBuildInputs = [ pkgs.nushell ];
                # claude-code is now a Bun-compiled Mach-O binary; its JIT
                # (MAP_JIT executable mappings) is SIGKILLed by the macOS
                # sandbox-exec profile. Run outside the chroot to scrape
                # `--help`. Linux's sandbox permits JIT, so keep it sandboxed
                # there (requires sandbox = "relaxed", set in modules/common.nix).
                __noChroot = pkgs.stdenv.hostPlatform.isDarwin;
              }
              ''
                export HOME=$(mktemp -d)
                ${pkgs.claude-code}/bin/claude --help > help.txt
                nu ${./gen-carapace-spec.nu} help.txt > $out
              '';

          # Default plugin sync package (set via mkDefault below)
          defaultPluginSyncPackage = pkgs.writeNuApplication {
            name = "claude-plugin-sync";
            runtimeInputs = [ claude-package ];
            runtimeEnv = {
              CLAUDE_PLUGINS_CONFIG = "${config.dotFilesDir}/modules/claude/marketplaces.json";
            };
            text = builtins.readFile ./setup-plugins.nu;
          };

          pluginSyncExe = "${cfg.pluginSyncPackage}/bin/claude-plugin-sync";
        in
        {
          # Set the default for pluginSyncPackage (can be overridden by user)
          programs.claude.pluginSyncPackage = lib.mkDefault defaultPluginSyncPackage;

          # Core marketplaces. Registered here (not as an option `default`) so
          # feature modules can merge in their own — see modules/wakatime.nix.
          programs.claude.marketplaces = {
            "context-mode" = {
              repo = "mksglu/context-mode";
              src = inputs.claude-marketplace-context-mode;
            };
            "claude-plugins-official" = {
              repo = "anthropics/claude-plugins-official";
              src = inputs.claude-marketplace-official;
            };
            "egm" = {
              repo = "google/elephant-goldfish-model";
              src = inputs.claude-marketplace-egm;
            };
            "outsmartly-plugins" = {
              repo = "outsmartly/claude-plugins";
              src = inputs.claude-marketplace-outsmartly;
            };
            "claude-code-lsps" = {
              repo = "Piebald-AI/claude-code-lsps";
              src = inputs.claude-marketplace-lsps;
            };
            "osgrep" = {
              repo = "Ryandonofrio3/osgrep";
              src = inputs.claude-marketplace-osgrep;
            };
            "ponytail" = {
              repo = "DietrichGebert/ponytail";
              src = inputs.claude-marketplace-ponytail;
            };
            # Points sessions at project CLAUDE.md/AGENTS.md files, which the
            # wrapper's --setting-sources user keeps the engine from loading.
            # Its hooks call the script through this marketplace symlink, not
            # the plugin cache, which stays at version 1.0.0 across edits.
            "project-instructions".src = ./project-instructions;
            # Mods (hooks module plugins) kept in dots; see marketplaceFiles.
            "mods" = {
              managedHooks = true;
              src = ./mods;
            };
            # Mod: themed markdown, Mermaid and tool rows in replies.
            "prismantis" = {
              managedHooks = true;
              src = inputs.claude-marketplace-prismantis;
            };
            "runpod" = {
              repo = "runpod/runpod-plugins-official";
              src = inputs.claude-marketplace-runpod;
            };
            # Mod: a Chromium pane beside the chat; needs the terminal-browser
            # package on PATH.
            "terminal-browser" = {
              managedHooks = true;
              src = inputs.claude-marketplace-terminal-browser;
            };
          };

          # MCP SSE client for connecting to the containerized proxy
          programs.mcp.enableProxy = true;

          # Single-hop out-of-store symlink for settings.json — see the note in
          # home.file. Runs after linkGeneration so it survives that phase
          # pruning the previously-managed symlink.
          home.activation.claudeSettingsSymlink = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
            ln -sfn "${config.dotFilesDir}/modules/claude/settings.json" \
              "${config.home.homeDirectory}/.claude/settings.json"
          '';

          # After claudeSettingsSymlink: `claude plugin install` writes
          # enabledPlugins to settings.json, which only succeeds once the
          # single-hop symlink is in place (see claudeSettingsSymlink).
          home.activation.claudePluginSync = lib.hm.dag.entryAfter [ "claudeSettingsSymlink" ] ''
            echo "Syncing claude plugins (background)..."
            ${pluginSyncExe} &>/dev/null &
            disown
          '';

          # Override plugin MCP configs to use the persistent proxy for instant startup.
          # This runs after plugin sync and rewrites .mcp.json in cached plugins to use
          # mcp-sse-client → proxy instead of slow direct remote connections.
          home.activation.claudePluginMcpOverride =
            lib.hm.dag.entryAfter [ "claudePluginSync" ] # sh
              ''
                _override_plugin_mcp() {
                  local cache_dir="${config.home.homeDirectory}/.claude/plugins/cache"
                  local proxy_url="${config.programs.mcp.proxyUrl}"

                  for dir in "$cache_dir"/outsmartly-plugins/dts/*/  "$cache_dir"/outsmartly-plugins/pts/*/ ; do
                    [ -d "$dir" ] || continue
                    local mcp_file="$dir/.mcp.json"
                    local plugin_name=$(basename "$(dirname "$(dirname "$dir")")")
                    local server_name=$(basename "$(dirname "$dir")")

                    # Map plugin directory name to proxy server name
                    local proxy_name=""
                    case "$server_name" in
                      dts) proxy_name="jira-d" ;;
                      pts) proxy_name="jira-p" ;;
                      *) continue ;;
                    esac

                    chmod u+w "$mcp_file" 2>/dev/null || true
                    cat > "$mcp_file" <<MCPEOF
                {
                  "mcpServers": {
                    "$proxy_name": {
                      "command": "mcp-sse-client",
                      "args": ["$proxy_url/servers/$proxy_name/sse", "--strip-capabilities", "resources"]
                    }
                  }
                }
                MCPEOF
                  done
                }
                _override_plugin_mcp
              '';

          # setup-plugins won't reinstall an already-present version, and
          # /ctx-upgrade re-fetches unpatched upstream — so the installed cache
          # drifts back to unpatched. Re-sync the patched runtime files into the
          # matching-version cache dir on every activation (version-guarded so a
          # newer upstream version is left untouched, not clobbered).
          home.activation.claudeContextModeSync =
            lib.hm.dag.entryAfter [ "claudePluginSync" ] # sh
              ''
                mp="${patchedContextMode}"
                ver="$(${pkgs.jq}/bin/jq -r '.plugins[0].version' "$mp/.claude-plugin/marketplace.json")"
                cdir="${config.home.homeDirectory}/.claude/plugins/cache/context-mode/context-mode/$ver"
                if [ -d "$cdir" ]; then
                  install -m644 "$mp/start.mjs" "$cdir/start.mjs"
                  install -m644 "$mp/hooks/find-bun.mjs" "$cdir/hooks/find-bun.mjs"
                  install -m644 "$mp/hooks/routing-block.mjs" "$cdir/hooks/routing-block.mjs"
                  for s in "$mp"/skills/ctx-*; do
                    install -m644 "$s/SKILL.md" "$cdir/skills/$(basename "$s")/SKILL.md"
                  done
                fi
              '';

          home.packages = [
            claude-package
            claude-native
            claude-npm
            claude-project-name-tested
            claude-project-migrate
            claudeCodeUpdateWrapped
            cfg.pluginSyncPackage
            updateMarketplacesPackage
          ]
          ++ lib.optionals pkgs.stdenv.hostPlatform.isLinux [
            pkgs.pkgs-mine.claude-yolo
            pkgs.pkgs-mine.claude-overlay
          ];

          # Carapace flag/subcommand completions, generated from `claude --help`.
          # (--resume values are served natively in nushell; see nushell config.)
          xdg.configFile."carapace/specs/claude.yaml" = lib.mkIf config.programs.carapace.enable {
            source = claudeCarapaceSpec;
          };

          home.file = {
            ".local/bin/claude".source = "${claude-package}/bin/claude";
            # settings.json is symlinked via an activation script below, not
            # here: `claude plugin install` atomically rewrites enabledPlugins
            # (tmp + rename beside the target), and mkOutOfStoreSymlink routes
            # through the read-only home-files store aggregate — a second hop
            # that lands the tmp in /nix/store → EROFS. A direct single-hop
            # symlink keeps the tmp in modules/claude/ (writable), so installs
            # succeed and write enablement back into the tracked repo file.
            ".claude/keybindings.json".source =
              config.lib.file.mkOutOfStoreSymlink "${config.dotFilesDir}/modules/claude/keybindings.json";
            # Library modules — sourced via `use ~/.claude/lib-*.nu` from the
            # hook wrappers, so they run under the same pinned nushell and need
            # no wrapper of their own. Kept live-editable.
            ".claude/lib-transcript.nu".source =
              config.lib.file.mkOutOfStoreSymlink "${config.dotFilesDir}/modules/claude/lib-transcript.nu";
            ".claude/schemas/edit-hooks.schema.json".source =
              config.lib.file.mkOutOfStoreSymlink "${config.dotFilesDir}/modules/claude/edit-hooks.schema.json";
            ".claude/marketplaces.json".source =
              config.lib.file.mkOutOfStoreSymlink "${config.dotFilesDir}/modules/claude/marketplaces.json";
            ".claude/setup-plugins.nu".source =
              config.lib.file.mkOutOfStoreSymlink "${config.dotFilesDir}/modules/claude/setup-plugins.nu";
            ".mcp.json".text = builtins.toJSON {
              mcpServers = {
                executor = {
                  type = "http";
                  url = "https://executor.lalala.casa/mcp";
                  headers = {
                    Authorization = "Bearer \${EXECUTOR_AUTH_TOKEN}";
                    # Cloudflare Access service token (Service Auth policy on /mcp).
                    CF-Access-Client-Id = "\${CF_ACCESS_CLIENT_ID}";
                    CF-Access-Client-Secret = "\${CF_ACCESS_CLIENT_SECRET}";
                  };
                };
              };
            };
            ".claude/agents".source =
              config.lib.file.mkOutOfStoreSymlink "${config.dotFilesDir}/modules/claude/agents";
            ".claude/commands".source =
              config.lib.file.mkOutOfStoreSymlink "${config.dotFilesDir}/modules/claude/commands";
            ".claude/CLAUDE.md".source =
              config.lib.file.mkOutOfStoreSymlink "${config.dotFilesDir}/modules/claude/CLAUDE.md";
            ".claude/plugins/known_marketplaces.json".text = knownMarketplacesJson;
            ".claude/hooks/context-mode-cache-heal.mjs".source =
              "${inputs.claude-marketplace-context-mode}/hooks/cache-heal.mjs";
          }
          # Nushell hook scripts: each gets a live-editable .nu plus a store
          # wrapper (~/.claude/<name>) that pins the interpreter. settings.json
          # invokes the wrapper, never the raw .nu.
          // (mkNuHook "notify")
          // (mkNuHook "notify-if-question")
          // (mkNuHook "record-pending-tool")
          // (mkNuHook "format-and-lint")
          // (mkNuHook "statusline")
          // marketplaceFiles;

          # Daily check: always reports the changelog for pending releases,
          # but only rewrites sources.json at most once per 30 days (gated
          # inside the script). --cooldown-days 14 quarantines fresh releases.
          services.scheduled.claude-code-update = {
            description = "Check for claude-code updates";
            command = "${claude-code-update}/bin/claude-code-update --cooldown-days 14";
            workingDirectory = "${config.dotFilesDir}/packages/claude-code";
            calendar = "daily";
            hour = 9;
            minute = 0;
          };

          # Daily plugin sync - ensures marketplaces and plugins are installed
          services.scheduled.claude-plugin-sync = {
            description = "Sync Claude Code marketplaces and plugins";
            command = pluginSyncExe;
            calendar = "daily";
            hour = 9;
            minute = 0;
          };
        }
      );
    };
}
