# Deletes Apple's bundled apps from the sealed system volume. They live in
# /System/Applications on the read-only snapshot macOS boots from, so removal
# means mounting the system volume read-write, deleting the bundles, and
# blessing a new boot snapshot; the apps are gone after the next reboot.
#
# Requires SIP and Authenticated Root disabled (see
# ./_dyld-inject/square-corners). Every macOS update restores the apps, and the
# next activation removes them again. Idempotent: nothing is mounted or blessed
# while the booted system already lacks every listed app.
{
  flake.modules.darwin.macos =
    { config, lib, ... }:
    let
      cfg = config.system.removedApps;
    in
    {
      options.system.removedApps = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        example = [
          "Chess"
          "News"
        ];
        description = "Names of apps in /System/Applications to delete from the system volume.";
      };

      config = lib.mkIf (cfg != [ ]) {
        # Runs after square-corners (mkAfter), which leaves the system volume
        # mounted read-write; reusing that mount avoids a second mount of the
        # same volume failing.
        system.activationScripts.postActivation.text =
          lib.mkOrder 1600 # sh
            ''
              _removeSystemApps() {
                echo "==> remove-system-apps:"

                local present=()
                for app in ${lib.escapeShellArgs cfg}; do
                  if [ -e "/System/Applications/$app.app" ]; then
                    present+=("$app")
                  fi
                done
                if [ "''${#present[@]}" -eq 0 ]; then
                  echo "    all configured apps already removed"
                  return 0
                fi

                if ! csrutil status 2>&1 | grep -qi disabled; then
                  echo "    skip: SIP enabled (boot Recovery, run: csrutil disable)"
                  return 0
                fi
                if ! csrutil authenticated-root status 2>&1 | grep -qi disabled; then
                  echo "    skip: Authenticated Root enabled (boot Recovery, run: csrutil authenticated-root disable)"
                  return 0
                fi

                local ROOT_DEVICE BASE_DISK MOUNT OWN_MOUNT=0
                ROOT_DEVICE=$(df / | tail -1 | awk '{print $1}')
                BASE_DISK=''${ROOT_DEVICE%s[0-9]*}
                MOUNT=$(mount | awk -v d="$BASE_DISK" '$1 == d {print $3; exit}')
                if [ -z "$MOUNT" ]; then
                  MOUNT=/var/remove-system-apps/mnt
                  mkdir -p "$MOUNT"
                  echo "    mounting $BASE_DISK at $MOUNT (RW)"
                  mount -o nobrowse -t apfs "$BASE_DISK" "$MOUNT"
                  OWN_MOUNT=1
                fi

                for app in "''${present[@]}"; do
                  rm -rf "$MOUNT/System/Applications/$app.app"
                  echo "    removed: $app.app"
                done

                echo "    blessing modified snapshot"
                bless --mount "$MOUNT" --bootefi --create-snapshot
                if [ "$OWN_MOUNT" -eq 1 ]; then
                  umount "$MOUNT" 2>/dev/null || true
                fi
                echo "    remove-system-apps: REBOOT to apply"
              }
              _removeSystemApps
            '';
      };
    };
}
