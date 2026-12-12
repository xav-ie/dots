{
  flake.modules.homeManager.common =
    {
      config,
      lib,
      ...
    }:
    let
      # Collect all paths with force = true (from home.file, xdg.configFile, etc.)
      forcedPaths =
        config.home.file
        |> lib.filterAttrs (_name: file: file.force)
        |> lib.mapAttrsToList (_name: file: file.target)
        |> lib.concatStringsSep "\n";

      # One find for every target instead of a subshell + readlink per file.
      readLinks = ''
        function hmReadLinks() {
          local -n _out=$1
          shift
          (( $# )) || return 0
          local p l
          while IFS= read -r -d "" p && IFS= read -r -d "" l; do
            _out[$p]=$l
          done < <(find "$@" -maxdepth 0 -printf '%p\0%l\0' 2>/dev/null)
        }
      '';
    in
    {
      options.programs.linkOptimization.enable =
        lib.mkEnableOption "skip already-correct symlinks during linking"
        // {
          default = true;
        };

      config = lib.mkIf config.programs.linkOptimization.enable {
        home.activation.linkGeneration = lib.mkForce (
          lib.hm.dag.entryAfter [ "writeBoundary" ] # sh
            ''
              ${readLinks}
              function linkNewGen() {
                _i "Creating home file links in %s" "$HOME"
                local newGenFiles rel src tgt
                newGenFiles="$(readlink -e "$newGenPath/home-files")"

                local -a rels=() targets=()
                while IFS= read -r -d "" rel; do
                  rels+=("$rel")
                  targets+=("$HOME/$rel")
                done < <(find "$newGenFiles" \( -type f -or -type l \) -printf '%P\0')

                local -A links=()
                hmReadLinks links "''${targets[@]}"

                for rel in "''${rels[@]}"; do
                  src="$newGenFiles/$rel"
                  tgt="$HOME/$rel"
                  if [[ "''${links[$tgt]-}" != "$src" ]]; then
                    run mkdir -p "$(dirname "$tgt")"
                    run ln -Tsf "$src" "$tgt"
                  fi
                done
              }

              function cleanOldGen() {
                [[ ! -v oldGenPath || ! -e "$oldGenPath/home-files" ]] && return
                _i "Cleaning up orphan links from %s" "$HOME"
                local newGenFiles oldGenFiles rel tgt
                newGenFiles="$(readlink -e "$newGenPath/home-files")"
                oldGenFiles="$(readlink -e "$oldGenPath/home-files")"
                [[ "$newGenFiles" == "$oldGenFiles" ]] && return

                local -a targets=()
                while IFS= read -r -d "" rel; do
                  if [[ ! -e "$newGenFiles/$rel" ]]; then
                    targets+=("$HOME/$rel")
                  fi
                done < <(find "$oldGenFiles" \( -type f -or -type l \) -printf '%P\0')

                local -A links=()
                hmReadLinks links "''${targets[@]}"

                for tgt in "''${targets[@]}"; do
                  if [[ "''${links[$tgt]-}" == /nix/store/* ]]; then
                    run rm "$tgt"
                  fi
                done
              }

              cleanOldGen
              linkNewGen
            ''
        );

        home.activation.checkLinkTargets = lib.mkForce (
          lib.hm.dag.entryBefore [ "writeBoundary" ] # sh
            ''
              ${readLinks}
              function checkNewGenCollision() {
                local newGenFiles rel tgt src e
                newGenFiles="$(readlink -e "$newGenPath/home-files")"
                local homeFilePattern="/nix/store/*-home-manager-files/*"

                declare -A forcedPathsMap
                while IFS= read -r p; do
                  [[ -n "$p" ]] && forcedPathsMap["$p"]=1
                done <<'FORCED_PATHS'
              ${forcedPaths}
              FORCED_PATHS

                local -a targets=()
                while IFS= read -r -d "" rel; do
                  if [[ ! -v "forcedPathsMap[$rel]" ]]; then
                    targets+=("$HOME/$rel")
                  fi
                done < <(find "$newGenFiles" \( -type f -or -type l \) -printf '%P\0')

                local -A links=()
                hmReadLinks links "''${targets[@]}"

                local -a errors=()
                for tgt in "''${targets[@]}"; do
                  [[ "''${links[$tgt]-}" == $homeFilePattern ]] && continue
                  [[ -e "$tgt" ]] || continue
                  src="$newGenFiles/''${tgt#"$HOME"/}"
                  if cmp -s "$src" "$tgt"; then
                    warnEcho "Existing file '$tgt' is in the way of '$src', will be skipped since they are the same"
                  else
                    errors+=("Existing file '$tgt' would be clobbered by '$src'")
                  fi
                done

                if (( ''${#errors[@]} )); then
                  errorEcho "Please set 'force = true' on the related file options to forcefully overwrite"
                  for e in "''${errors[@]}"; do
                    errorEcho "$e"
                  done
                  return 1
                fi
              }

              checkNewGenCollision || exit 1
            ''
        );
      };
    };
}
