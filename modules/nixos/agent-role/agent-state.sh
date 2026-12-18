# agent-state: back up and restore the agent role's state tiers (core, bulk)
# as restic repos under the role's R2 prefix. Root only: it snapshots btrfs
# subvolumes and reads the services' state.
#
#   agent-state backup <tier>           back up if anything changed since the last one
#   agent-state restore <tier> <id>     replace the tier's paths with a snapshot
#   agent-state latest <tier>           "<id> <time>" of the newest snapshot
#   agent-state prune <tier>            apply the tier's retention

paths_of() {
  paths=()
  while IFS= read -r p; do paths+=("$p"); done < <(cfg ".tiers.$tier.paths[]")
  excludes=()
  while IFS= read -r p; do excludes+=("$p"); done < <(cfg ".tiers.$tier.excludes[]")
}

# changed_since <stamp> <path>...: whether anything under the paths, excludes
# skipped, is newer than the stamp. Stops at the first hit, so an unchanged
# tier costs one stat walk.
changed_since() {
  local stamp=$1 expr=() e
  shift
  for e in "${excludes[@]}"; do
    [ ${#expr[@]} -eq 0 ] || expr+=(-o)
    expr+=(-path "${e//\*\*/*}")
  done
  if [ ${#expr[@]} -gt 0 ]; then
    expr=(\( "${expr[@]}" \) -prune -o)
  fi
  [ -n "$(find "$@" "${expr[@]}" -newer "$stamp" -print -quit 2>/dev/null)" ]
}

ensure_repo() {
  local rc=0
  restic cat config >/dev/null 2>&1 || rc=$?
  case $rc in
  0) ;;
  10) restic init >/dev/null ;;
  *)
    echo "$tier: cannot open $RESTIC_REPOSITORY (restic exit $rc)" >&2
    return 1
    ;;
  esac
}

snaps=()
binds=
out=
drop_snapshots() {
  local s
  for s in "${snaps[@]}"; do
    if [ -e "$s" ]; then btrfs subvolume delete "$s" >/dev/null || true; fi
  done
}

backup() {
  use_tier "$1"
  paths_of
  mkdir -p "$state_dir"
  local stamp=$state_dir/$tier.stamp marker=$state_dir/$tier.snapshot
  local existing=() p
  for p in "${paths[@]}"; do
    if [ -e "$p" ]; then existing+=("$p"); fi
  done
  if [ ${#existing[@]} -eq 0 ]; then
    echo "$tier: none of its paths exist"
    return 0
  fi
  if [ -e "$stamp" ] && ! changed_since "$stamp" "${existing[@]}"; then
    echo "$tier: unchanged since the last backup"
    return 0
  fi

  load_secrets
  ensure_repo
  # Taken before the snapshot, so writes during the backup count next time.
  touch "$stamp.next"

  # One read-only snapshot per subvolume, so each database is captured at a
  # single instant; restic then reads them bind-mounted over the live paths
  # in a private mount namespace, so the snapshots record the live paths.
  binds=$(mktemp)
  out=$(mktemp)
  trap 'drop_snapshots; rm -f "$binds" "$out"' EXIT
  local -A snap_of=()
  local mnt s rel
  for p in "${existing[@]}"; do
    mnt=$(findmnt -no TARGET -T "$p" 2>/dev/null | head -n1) || mnt=
    [ -n "$mnt" ] || continue
    if [ -z "${snap_of[$mnt]+set}" ]; then
      s=${mnt#/}
      s=${s//\//-}
      s=$(cfg .snapshotDir)/agent-state-$tier-${s:-root}
      if [ -e "$s" ]; then btrfs subvolume delete "$s" >/dev/null 2>&1 || true; fi
      if btrfs subvolume snapshot -r "$mnt" "$s" >/dev/null 2>&1; then
        snap_of[$mnt]=$s
        snaps+=("$s")
      else
        snap_of[$mnt]=
        echo "warning: no btrfs snapshot of $mnt; backing up its paths live" >&2
      fi
    fi
    s=${snap_of[$mnt]}
    [ -n "$s" ] || continue
    rel=${p#"$mnt"}
    printf '%s\t%s\n' "$s/${rel#/}" "$p" >>"$binds"
  done

  local args=(backup --json --quiet --host "$host" --tag "$tier" --retry-lock 5m)
  for p in "${excludes[@]}"; do args+=(--exclude "$p"); done
  # Compared against the snapshot this state came from; an unchanged tree
  # makes no new snapshot.
  if [ -s "$marker" ]; then args+=(--skip-if-unchanged --parent "$(cat "$marker")"); fi

  local rc=0
  if [ -s "$binds" ]; then
    unshare --mount --propagation private "$0" _bind-run "$binds" restic "${args[@]}" "${existing[@]}" >"$out" || rc=$?
  else
    restic "${args[@]}" "${existing[@]}" >"$out" || rc=$?
  fi
  # 3: some files could not be read; the snapshot exists without them.
  case $rc in
  0) ;;
  3) echo "warning: $tier: restic could not read some files" >&2 ;;
  *)
    echo "$tier: restic backup failed (exit $rc)" >&2
    return 1
    ;;
  esac
  local id
  id=$(jq -r 'select(.message_type == "summary") | .snapshot_id // empty' "$out")
  if [ -n "$id" ]; then
    echo "$id" >"$marker"
    echo "$tier: snapshot $id"
  else
    echo "$tier: unchanged from snapshot $(cat "$marker")"
  fi
  mv -f "$stamp.next" "$stamp"
}

bind_run() {
  local binds=$1 src dst
  shift
  while IFS=$'\t' read -r src dst; do
    mount --bind "$src" "$dst"
  done <"$binds"
  exec "$@"
}

latest() {
  use_tier "$1"
  load_secrets
  local rc=0 json
  json=$(restic snapshots --json --tag "$tier" --latest 1 2>/dev/null) || rc=$?
  case $rc in
  0) jq -r 'sort_by(.time) | last // empty | "\(.id) \(.time)"' <<<"$json" ;;
  10) ;;
  *)
    echo "$tier: cannot list snapshots (restic exit $rc)" >&2
    return 1
    ;;
  esac
}

# Create the missing parents of a restored path with the owner and mode the
# snapshot recorded for them.
make_parents() {
  local d missing=()
  d=$(dirname "$1")
  while [ ! -e "$d" ]; do
    missing=("$d" "${missing[@]}")
    d=$(dirname "$d")
  done
  for d in "${missing[@]}"; do
    mkdir "$d"
    if [ -e "$2$d" ]; then
      chown --reference="$2$d" "$d"
      chmod --reference="$2$d" "$d"
    fi
  done
}

restore() {
  use_tier "$1"
  local id=${2:-}
  if [ -z "$id" ]; then
    echo "usage: agent-state restore <tier> <snapshot id|latest>" >&2
    exit 2
  fi
  if any_unit_active; then
    echo "the agent role is running here; stop it first (systemctl stop agent-role.target)" >&2
    exit 1
  fi
  paths_of
  if [ "$id" = latest ]; then
    id=$(latest "$tier" | cut -d' ' -f1)
    if [ -z "$id" ]; then
      echo "$tier: no snapshots" >&2
      exit 1
    fi
  fi
  load_secrets
  mkdir -p "$state_dir"
  local staging=$state_dir/restore-$tier
  rm -rf "$staging"
  mkdir -p "$staging"
  restic restore "$id" --target "$staging" --retry-lock 5m

  local prev_root prev p moved=
  prev_root=$(cfg .prevDir)
  prev=$prev_root/$(date -u +%Y%m%dT%H%M%SZ)-$tier
  for p in "${paths[@]}"; do
    [ -e "$staging$p" ] || continue
    if [ -e "$p" ] || [ -L "$p" ]; then
      mkdir -p "$prev$(dirname "$p")"
      mv "$p" "$prev$p"
      moved=1
    fi
    make_parents "$p" "$staging"
    mv "$staging$p" "$p"
  done
  rm -rf "$staging"
  echo "$id" >"$state_dir/$tier.snapshot"
  touch "$state_dir/$tier.stamp"
  echo "$tier: restored snapshot $id${moved:+, the previous copy is in $prev}"
}

prune() {
  use_tier "$1"
  load_secrets
  local keep=()
  while IFS= read -r k; do keep+=("$k"); done < <(cfg ".tiers.$tier.keep[]")
  restic forget --prune --retry-lock 10m --tag "$tier" --group-by tags "${keep[@]}"
}

case ${1:-} in
backup | latest | prune)
  [ $# -eq 2 ] || {
    echo "usage: agent-state $1 <core|bulk>" >&2
    exit 2
  }
  "$1" "$2"
  ;;
restore)
  shift
  restore "$@"
  ;;
_bind-run)
  shift
  bind_run "$@"
  ;;
*)
  echo "usage: agent-state backup|restore|latest|prune <core|bulk> [snapshot id]" >&2
  exit 2
  ;;
esac
