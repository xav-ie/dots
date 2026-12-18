# agent-role-guard: make this host match the lease in R2.
#
#   lease names this host, role stopped -> wait for the previous holder's
#     release (or a forced lease), restore the tiers whose local state is not
#     from the release's snapshots, start agent-role.target
#   lease names another host or none, role running -> stop it, back up both
#     tiers a last time, record the release
#   no lease, or R2 unreachable -> change nothing
#
# Only agent-host writes the lease; the guard writes only the release.

target=$(cfg .target)
pending=$state_dir/pending-release
held=$state_dir/held-epoch

load_secrets
mkdir -p "$state_dir"

rc=0
lease=$(r2_get lease.json) || rc=$?
case $rc in
0) ;;
3)
  echo "no lease yet; changing nothing"
  exit 0
  ;;
*)
  echo "R2 unreachable; changing nothing"
  exit 0
  ;;
esac
holder=$(jq -r '.host // "none"' <<<"$lease")
epoch=$(jq -r '.epoch' <<<"$lease")
force=$(jq -r '.force // false' <<<"$lease")

marker() { cat "$state_dir/$1.snapshot" 2>/dev/null || true; }

if [ "$holder" = "$host" ]; then
  rm -f "$pending"
  if systemctl is-active --quiet "$target"; then
    exit 0
  fi
  # Already started under this lease (a reboot): the local state is the newest.
  if [ "$(cat "$held" 2>/dev/null || true)" = "$epoch" ]; then
    echo "lease epoch $epoch is ours; starting $target"
    systemctl start "$target"
    exit 0
  fi

  declare -A want=()
  if [ "$force" = true ]; then
    for t in core bulk; do
      want[$t]=$(agent-state latest "$t" | cut -d' ' -f1) || {
        echo "cannot list $t snapshots; changing nothing"
        exit 0
      }
    done
  else
    rc=0
    released=$(r2_get released.json) || rc=$?
    if [ $rc -ne 0 ] || [ "$(jq -r '.epoch' <<<"$released")" != $((epoch - 1)) ]; then
      echo "lease epoch $epoch names this host; waiting for the release of epoch $((epoch - 1))"
      exit 0
    fi
    for t in core bulk; do
      want[$t]=$(jq -r --arg t "$t" '.[$t] // empty' <<<"$released")
    done
  fi

  stopped=
  for t in core bulk; do
    if [ -n "${want[$t]}" ] && [ "${want[$t]}" != "$(marker "$t")" ]; then
      if [ -z "$stopped" ]; then
        systemctl stop "$target" "${units[@]}"
        stopped=1
      fi
      agent-state restore "$t" "${want[$t]}"
    fi
  done
  echo "$epoch" >"$held"
  echo "lease epoch $epoch is ours; starting $target"
  systemctl start "$target"
  exit 0
fi

if ! any_unit_active && [ ! -e "$pending" ]; then
  exit 0
fi

echo "lease epoch $epoch names $holder; stopping $target"
touch "$pending"
systemctl stop "$target" "${units[@]}"
# The second start backs up anything a run already in flight missed.
for t in core bulk; do
  systemctl start "agent-state-backup-$t.service"
  systemctl start "agent-state-backup-$t.service"
done

release=$(mktemp)
trap 'rm -f "$release"' EXIT
jq -n --arg host "$host" --argjson epoch "$epoch" \
  --arg core "$(marker core)" --arg bulk "$(marker bulk)" \
  --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  '{host: $host, epoch: $epoch, core: $core, bulk: $bulk, at: $at}' >"$release"
r2_put released.json "$release"
rm -f "$pending"
echo "released epoch $epoch (core $(marker core), bulk $(marker bulk))"
