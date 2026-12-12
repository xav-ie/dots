{
  flake.modules.darwin.macos =
    { config, lib, ... }:
    let
      cfg = config.users;
      known = lib.filter (u: lib.elem u.name cfg.knownUsers) (lib.attrValues cfg.users);
      deleted = lib.filter (n: !(lib.any (u: u.name == n) (lib.attrValues cfg.users))) cfg.knownUsers;
      shellPath = v: if lib.types.shellPackage.check v then "/run/current-system/sw${v.shellPath}" else v;
      expected = lib.concatMapStrings (
        u:
        "UniqueID ${u.name} ${toString u.uid}\n"
        + "PrimaryGroupID ${u.name} ${toString u.gid}\n"
        + lib.optionalString (u.description != null) "RealName ${u.name} ${u.description}\n"
        + lib.optionalString (u.shell != null) "UserShell ${u.name} ${shellPath u.shell}\n"
      ) known;
      dsclKeys = [
        "UniqueID"
        "PrimaryGroupID"
      ]
      ++ lib.optional (lib.any (u: u.description != null) known) "RealName"
      ++ lib.optional (lib.any (u: u.shell != null) known) "UserShell";
    in
    {
      options.users.activationOptimization.enable =
        lib.mkEnableOption "skip per-user dscl work when known users already match"
        // {
          default = true;
        };

      config = lib.mkIf (cfg.activationOptimization.enable && cfg.knownUsers != [ ]) {
        system.checks.text = lib.mkMerge [
          (lib.mkOrder 1499 ''
            declare -A _localUids=() _managedUsers=()
            while read -r _n _v; do _localUids[$_n]=$_v; done < <(dscl . -list /Users UniqueID 2>/dev/null || true)
            for _n in ${lib.escapeShellArgs cfg.knownUsers}; do _managedUsers[$_n]=1; done
            if [[ -n ''${_localUids[root]-} ]]; then
              id() {
                if [[ $# -eq 2 && $1 == -u ]]; then
                  if [[ -n ''${_localUids[$2]-} ]]; then
                    echo "''${_localUids[$2]}"
                    return 0
                  elif [[ -v _managedUsers[$2] ]]; then
                    return 1
                  fi
                fi
                command id "$@"
              }
            fi
          '')
          (lib.mkOrder 1501 ''
            unset -f id
            unset _localUids _managedUsers _n _v
          '')
        ];

        system.activationScripts.users.text = lib.mkMerge [
          (lib.mkBefore ''
            _usersActual=$'\n'
            for _k in ${lib.concatStringsSep " " dsclKeys}; do
              while read -r _n _v; do
                _usersActual+="$_k $_n $_v"$'\n'
              done < <(dscl . -list /Users "$_k" 2>/dev/null || true)
            done
            _usersInSync=1
            while IFS= read -r _l; do
              [[ -z $_l || $_usersActual == *$'\n'"$_l"$'\n'* ]] || _usersInSync=0
            done <<'EXPECTED_USERS'
            ${expected}
            EXPECTED_USERS
            for _n in ${lib.escapeShellArgs deleted}; do
              [[ $_usersActual == *$'\n'"UniqueID $_n "* ]] && _usersInSync=0
            done
            if [[ $_usersInSync == 1 ]]; then
              echo "users unchanged, skipping..." >&2
            else
          '')
          (lib.mkAfter ''
            fi
            unset _usersActual _usersInSync _k _n _v _l
          '')
        ];
      };
    };
}
