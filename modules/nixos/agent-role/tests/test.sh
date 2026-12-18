#!/usr/bin/env bash
# End-to-end test of agent-state, agent-role-guard and agent-host against a
# fake R2/Cloudflare (fake-api.py), a local restic repo and two fake hosts,
# alpha and beta. Both hosts keep their state at the same paths, as real ones
# do: $T/live is a symlink the fake ssh points at the host being run.
#
#   test.sh <modules/nixos/agent-role dir> <packages/agent-host dir>
set -euo pipefail

role=$(cd "$1" && pwd)
pkg=$(cd "$2" && pwd)
T=$(mktemp -d)
trap 'kill "$api" 2>/dev/null || true; rm -rf "$T"' EXIT
bin=$T/bin
mkdir -p "$bin"

fail() {
  echo "FAIL: $*" >&2
  exit 1
}
expect() { # expect <description> <command...>
  local what=$1
  shift
  "$@" || fail "$what"
  echo "ok: $what"
}

records='[
  ["executor.example.test", "CNAME", "old.cfargotunnel.com", true],
  ["affine.example.test", "CNAME", "old.cfargotunnel.com", true],
  ["mcp.example.test", "A", "100.64.0.9", false]
]'
python3 "$role/tests/fake-api.py" "$T/port" "$records" &
api=$!
for _ in $(seq 50); do [ -s "$T/port" ] && break || sleep 0.1; done
port=$(cat "$T/port")

export AGENT_STATE_RESTIC_BASE=$T/restic
export RESTIC_PASSWORD=test-password
export AWS_ACCESS_KEY_ID=test-key AWS_SECRET_ACCESS_KEY=test-secret
export AGENT_STATE_REPOSITORY=s3:http://127.0.0.1:$port/bucket
export CLOUDFLARE_API_TOKEN=test-token
export CF_API=http://127.0.0.1:$port/client/v4

cat >"$T/hosts.json" <<EOF
{
  "zone": "example.test",
  "tunnelRecords": ["executor", "affine"],
  "tailnetRecords": ["mcp"],
  "hosts": {
    "alpha": {"ssh": "alpha", "tunnel": "tunnel-alpha", "tailnetIp": "100.64.0.1"},
    "beta": {"ssh": "beta", "tunnel": "tunnel-beta", "tailnetIp": "100.64.0.2"},
    "delta": {"ssh": "delta", "tunnel": "tunnel-delta", "tailnetIp": ""}
  }
}
EOF
export AGENT_HOST_HOSTS=$T/hosts.json

for h in alpha beta; do
  mkdir -p "$T/$h/core/diagnostics" "$T/$h/bulk/Default/Cache" "$T/$h/active"
  printf 'AWS_ACCESS_KEY_ID=test-key\nAWS_SECRET_ACCESS_KEY=test-secret\n' >"$T/$h/env"
  echo "$AGENT_STATE_REPOSITORY" >"$T/$h/repository"
  echo "$RESTIC_PASSWORD" >"$T/$h/password"
  jq -n --arg h "$h" --arg T "$T" '{
    host: $h, target: "agent-role.target", units: ["svc.service"],
    stateDir: "\($T)/live/state", prevDir: "\($T)/live/prev", snapshotDir: "\($T)/live",
    prefix: "agent-state",
    repositoryFile: "\($T)/\($h)/repository", passwordFile: "\($T)/\($h)/password",
    envFile: "\($T)/\($h)/env",
    tiers: {
      core: {paths: ["\($T)/live/core"], excludes: ["\($T)/live/core/diagnostics"],
             keep: ["--keep-within", "2h"]},
      bulk: {paths: ["\($T)/live/bulk"], excludes: ["\($T)/live/bulk/**/Cache"],
             keep: ["--keep-within-hourly", "2d"]}
    }}' >"$T/$h/config.json"
done
echo "alpha v1" >"$T/alpha/core/data"
echo "alpha bulk" >"$T/alpha/bulk/Default/profile"
echo "beta junk" >"$T/beta/core/data"

# The scripts as the Nix wrappers assemble them.
cat "$role/host.sh" "$role/agent-state.sh" >"$T/agent-state.sh"
cat "$role/host.sh" "$role/r2.sh" "$role/agent-role-guard.sh" >"$T/guard.sh"
# No /usr/bin/env in the Nix sandbox.
shebang="#!$(command -v bash)"
printf '%s\nset -euo pipefail\n. %s\n' "$shebang" "$T/agent-state.sh" >"$bin/agent-state"
cat "$role/r2.sh" "$pkg/agent-host.sh" >"$T/agent-host.sh"
chmod +x "$bin/agent-state"

# systemctl: active units are files in $T/live/active.
echo "$shebang" >"$bin/systemctl"
cat >>"$bin/systemctl" <<'EOF'
a=$T/live/active
case $1 in
is-active)
  shift
  [ "$1" = --quiet ] && { shift; q=1; }
  if [ -e "$a/$1" ]; then [ -n "${q:-}" ] || echo active; exit 0; fi
  [ -n "${q:-}" ] || echo inactive
  exit 3
  ;;
start)
  case $2 in
  agent-role.target) touch "$a/agent-role.target" "$a/svc.service" ;;
  agent-state-backup-*.service) u=${2#agent-state-backup-}; exec agent-state backup "${u%.service}" ;;
  agent-role-guard.service) exec bash -c "set -euo pipefail; . $T/guard.sh" ;;
  *) touch "$a/$2" ;;
  esac
  ;;
stop)
  shift
  for u in "$@"; do rm -f "$a/$u"; done
  ;;
esac
EOF
# ssh: runs the command as the named host; a host with a "down" file does
# not answer. The remote check and status scripts read stdin.
echo "$shebang" >"$bin/ssh"
cat >>"$bin/ssh" <<'EOF'
while [ "${1#-}" != "$1" ]; do shift 2; done
h=$1
shift
[ ! -e "$T/$h/down" ] || exit 255
ln -sfn "$T/$h" "$T/live"
export AGENT_STATE_CONFIG=$T/$h/config.json
if [ "$*" = "bash -s" ]; then
  cat >/dev/null
  echo "ok    (fake checks on $h)"
  exit 0
fi
exec "$@"
EOF
chmod +x "$bin/systemctl" "$bin/ssh"
export T PATH=$bin:$PATH

on() { "$bin/ssh" "$@"; }
agent_host() { bash -c "set -euo pipefail; . $T/agent-host.sh" agent-host "$@"; }
lease() { curl -s --aws-sigv4 aws:amz:auto:s3 --user k:s "http://127.0.0.1:$port/bucket/agent-state/$1"; }
dns() { curl -s "$CF_API/dump" | jq -r --arg n "$1" '.[] | select(.name == $n) | .content'; }
active() { [ -e "$T/$1/active/$2" ]; }

echo "--- no lease: the guard changes nothing"
touch "$T/alpha/active/svc.service"
out=$(on alpha systemctl start agent-role-guard.service)
expect "guard reports no lease" grep -q "no lease yet" <<<"$out"
expect "alpha's unit keeps running" active alpha svc.service
expect "alpha's target untouched" test ! -e "$T/alpha/active/agent-role.target"

echo "--- argument handling"
refused() { ! agent_host "$@" >/dev/null 2>&1; }
expect "move without a host is usage" refused move
expect "an unknown flag is usage" refused status --bogus
expect "an unknown host is refused" refused move gamma
out=$(agent_host init delta 2>&1) && fail "init of a host without a tailnet IP succeeded"
expect "a host without a tailnet IP is refused" grep -q "no tailnetIp" <<<"$out"
expect "move before init is refused" refused move beta

echo "--- init alpha (dry run, then for real)"
out=$(agent_host init alpha --dry-run)
expect "dry run writes no lease" test -z "$(lease lease.json | grep -v NoSuchKey || true)"
expect "dry run names the DNS change" grep -q "would set executor.example.test CNAME old.cfargotunnel.com -> tunnel-alpha.cfargotunnel.com" <<<"$out"
agent_host init alpha
expect "lease names alpha, epoch 1, forced" test "$(lease lease.json | jq -c '[.host, .epoch, .force]')" = '["alpha",1,true]'
expect "alpha's target started" active alpha agent-role.target
expect "DNS CNAME points at alpha's tunnel" test "$(dns executor.example.test)" = tunnel-alpha.cfargotunnel.com
expect "DNS A points at alpha's tailnet IP" test "$(dns mcp.example.test)" = 100.64.0.1
expect "init twice is refused" refused init beta

echo "--- backups only when something changed"
on alpha systemctl start agent-state-backup-core.service
on alpha systemctl start agent-state-backup-bulk.service
first=$(cat "$T/alpha/state/core.snapshot")
out=$(on alpha systemctl start agent-state-backup-core.service)
expect "nothing changed: no backup" grep -q "unchanged since the last backup" <<<"$out"
sleep 0.05
echo noise >"$T/alpha/core/diagnostics/log"
echo noise >"$T/alpha/bulk/Default/Cache/blob"
out=$(on alpha systemctl start agent-state-backup-core.service)
expect "an excluded path does not count as a change" grep -q "unchanged since the last backup" <<<"$out"
out=$(on alpha systemctl start agent-state-backup-bulk.service)
expect "an excluded cache does not count as a change" grep -q "unchanged since the last backup" <<<"$out"
echo "alpha v2" >"$T/alpha/core/data"
on alpha systemctl start agent-state-backup-core.service
expect "a change makes a new snapshot" test "$(cat "$T/alpha/state/core.snapshot")" != "$first"
expect "excluded files are not in the snapshot" bash -c "! restic -r $AGENT_STATE_RESTIC_BASE/agent-state/core ls latest | grep -q diagnostics/log"

echo "--- status"
out=$(agent_host status)
expect "status shows the lease" grep -q '"host":"alpha"' <<<"$out"
expect "status shows the core snapshot age" grep -q "core: .* from alpha, 0 min old" <<<"$out"

echo "--- move to beta"
echo "alpha v3" >"$T/alpha/core/data"
agent_host move beta --dry-run >/dev/null
expect "dry run leaves the lease" test "$(lease lease.json | jq .epoch)" = 1
agent_host move beta
expect "alpha stopped" test ! -e "$T/alpha/active/svc.service"
expect "alpha released epoch 2" test "$(lease released.json | jq -c '[.host, .epoch]')" = '["alpha",2]'
expect "lease names beta, epoch 3, not forced" test "$(lease lease.json | jq -c '[.host, .epoch, .force]')" = '["beta",3,null]'
expect "beta has alpha's last write" test "$(cat "$T/beta/core/data")" = "alpha v3"
expect "beta has the bulk tier" test "$(cat "$T/beta/bulk/Default/profile")" = "alpha bulk"
expect "beta's own copy was moved aside" grep -rqx "beta junk" "$T/beta/prev"
expect "beta started" active beta agent-role.target
expect "DNS follows to beta" test "$(dns affine.example.test)" = tunnel-beta.cfargotunnel.com
on alpha systemctl start agent-role-guard.service >/dev/null
expect "alpha stays stopped" test ! -e "$T/alpha/active/svc.service"

echo "--- a reboot of the holder keeps its newer state"
echo "beta v4" >"$T/beta/core/data"
rm -f "$T/beta/active/"*
on beta systemctl start agent-role-guard.service >/dev/null
expect "beta restarted" active beta agent-role.target
expect "no restore over newer local state" test "$(cat "$T/beta/core/data")" = "beta v4"
on beta systemctl start agent-state-backup-core.service >/dev/null

echo "--- the holder does not answer"
touch "$T/beta/down"
if agent_host move alpha >"$T/out" 2>&1; then fail "move without --force succeeded"; fi
expect "refusal prints the snapshot age" grep -q "core: .* from beta" "$T/out"
expect "refusal leaves the lease" test "$(lease lease.json | jq .epoch)" = 3
agent_host move alpha --force
expect "forced lease names alpha, epoch 5" test "$(lease lease.json | jq -c '[.host, .epoch, .force]')" = '["alpha",5,true]'
expect "alpha restored beta's last snapshot" test "$(cat "$T/alpha/core/data")" = "beta v4"
expect "alpha started" active alpha agent-role.target
rm "$T/beta/down"
on beta systemctl start agent-role-guard.service >/dev/null
expect "beta, back, sees the lease and stops" test ! -e "$T/beta/active/svc.service"

echo "--- restore refuses while the role runs"
expect "restore refused" bash -c "! '$bin/ssh' alpha agent-state restore core latest 2>/dev/null"

echo "--- prune"
on alpha agent-state prune core >/dev/null
expect "prune keeps the latest snapshot" test -n "$(on alpha agent-state latest core)"

echo "--- R2 unreachable: the guard changes nothing"
kill "$api"
wait "$api" 2>/dev/null || true
out=$(on alpha systemctl start agent-role-guard.service)
expect "guard reports R2 unreachable" grep -q "R2 unreachable" <<<"$out"
expect "alpha keeps running" active alpha agent-role.target

echo "all agent-role tests passed"
