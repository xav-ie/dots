# agent-host: move the agent role between hosts (modules/nixos/agent-role).
# Reads R2 and Cloudflare credentials from secrets/main.yaml with sudo, like
# cachectl; each can be preset in the environment instead.

usage() {
  cat >&2 <<'EOF'
usage: agent-host status
       agent-host init <host> [--dry-run]
       agent-host move <host> [--force] [--dry-run]

init   write the first lease, naming <host>, and start the role there
move   stop the role on the lease holder, back up its state, restore it on
       <host> and start the role there; --force moves without the holder's
       final backup when it does not answer
EOF
  exit 2
}

dots=${DOTS:-$HOME/Projects/dots}
hosts_file=${AGENT_HOST_HOSTS:?}
cf_api=${CF_API:-https://api.cloudflare.com/client/v4}
R2_PREFIX=agent-state
dry_run=
force=

die() {
  echo "agent-host: $*" >&2
  exit 1
}
step() { printf '==> %s\n' "$*"; }

secret() {
  sudo SOPS_AGE_KEY_FILE=/etc/age/keys.txt sops -d --extract "$1" "$dots/secrets/main.yaml"
}

load_secrets() {
  : "${AWS_ACCESS_KEY_ID:=$(secret '["affine"]["backup"]["access_key_id"]')}"
  : "${AWS_SECRET_ACCESS_KEY:=$(secret '["affine"]["backup"]["secret_access_key"]')}"
  : "${RESTIC_PASSWORD:=$(secret '["affine"]["backup"]["password"]')}"
  : "${AGENT_STATE_REPOSITORY:=$(secret '["affine"]["backup"]["repository"]')}"
  : "${CLOUDFLARE_API_TOKEN:=$(secret '["cloudflare"]["main"]["lalala_casa"]["api_token"]')}"
  export AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY RESTIC_PASSWORD
  R2_BASE=${AGENT_STATE_REPOSITORY#s3:}
}

host_field() {
  jq -r --arg h "$1" --arg f "$2" '.hosts[$h][$f] // empty' "$hosts_file"
}

known_host() {
  [ -n "$(host_field "$1" ssh)" ] ||
    die "unknown host $1 (known: $(jq -r '.hosts | keys | join(", ")' "$hosts_file"))"
  # A host listed before it joined the tailnet has no address to point DNS at.
  [ -n "$(host_field "$1" tailnetIp)" ] ||
    die "$1 has no tailnetIp in hosts.json yet"
}

on_host() {
  local h=$1
  shift
  ssh -o ConnectTimeout=10 -o BatchMode=yes "$(host_field "$h" ssh)" "$@"
}

read_lease() {
  local rc=0
  lease=$(r2_get lease.json) || rc=$?
  case $rc in
  0)
    holder=$(jq -r '.host' <<<"$lease")
    epoch=$(jq -r '.epoch' <<<"$lease")
    ;;
  3) lease= ;;
  *) die "cannot read the lease from R2" ;;
  esac
}

write_lease() {
  local f
  f=$(mktemp)
  jq -n --arg host "$1" --argjson epoch "$2" --argjson force "$3" \
    --arg since "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    '{host: $host, epoch: $epoch, since: $since} + (if $force then {force: true} else {} end)' >"$f"
  if [ -n "$dry_run" ]; then
    echo "would write the lease: $(jq -c . "$f")"
  else
    r2_put lease.json "$f" || die "could not write the lease"
    echo "lease: $(jq -c . "$f")"
  fi
  rm -f "$f"
}

run_guard() {
  if [ -n "$dry_run" ]; then
    echo "would run agent-role-guard on $1"
    return 0
  fi
  on_host "$1" systemctl start agent-role-guard.service
}

# "<id> <age>" of a tier's newest snapshot, from any host.
snapshot_age() {
  local json
  json=$(RESTIC_REPOSITORY=${AGENT_STATE_RESTIC_BASE:-$AGENT_STATE_REPOSITORY}/$R2_PREFIX/$1 \
    restic snapshots --json --tag "$1" --latest 1 2>/dev/null) || {
    echo "none"
    return 0
  }
  local id from time
  read -r id from time < <(jq -r 'sort_by(.time) | last // empty | "\(.short_id) \(.hostname) \(.time)"' <<<"$json") || true
  if [ -z "${id:-}" ]; then
    echo "none"
    return 0
  fi
  echo "$id from $from, $((($(date +%s) - $(date -d "$time" +%s)) / 60)) min old"
}

cf() {
  local path=$1
  shift
  printf 'header = "Authorization: Bearer %s"\n' "$CLOUDFLARE_API_TOKEN" |
    curl -sS --fail-with-body --max-time 30 -K - -H 'Content-Type: application/json' "$@" "$cf_api$path"
}

# Point the public names at the host's tunnel and the tailnet names at its
# tailnet IP.
update_dns() {
  local h=$1 zone zone_id r
  zone=$(jq -r .zone "$hosts_file")
  zone_id=$(cf "/zones?name=$zone" | jq -r '.result[0].id // empty')
  [ -n "$zone_id" ] || die "Cloudflare zone $zone not found"
  for r in $(jq -r '.tunnelRecords[]' "$hosts_file"); do
    set_record "$zone_id" "$r.$zone" CNAME "$(host_field "$h" tunnel).cfargotunnel.com" true
  done
  for r in $(jq -r '.tailnetRecords[]' "$hosts_file"); do
    set_record "$zone_id" "$r.$zone" A "$(host_field "$h" tailnetIp)" false
  done
}

set_record() {
  local zone_id=$1 name=$2 type=$3 content=$4 proxied=$5 rec
  rec=$(cf "/zones/$zone_id/dns_records?type=$type&name=$name" | jq -c '.result[0] // empty')
  [ -n "$rec" ] || die "no $type record for $name"
  if [ "$(jq -r .content <<<"$rec")" = "$content" ] && [ "$(jq -r .proxied <<<"$rec")" = "$proxied" ]; then
    echo "dns: $name $type $content (unchanged)"
    return 0
  fi
  if [ -n "$dry_run" ]; then
    echo "dns: would set $name $type $(jq -r .content <<<"$rec") -> $content"
    return 0
  fi
  cf "/zones/$zone_id/dns_records/$(jq -r .id <<<"$rec")" -X PATCH \
    --data "$(jq -nc --arg c "$content" --argjson p "$proxied" '{content: $c, proxied: $p}')" >/dev/null
  echo "dns: $name $type -> $content"
}

# What should answer once the role runs on the host; each gets a minute.
check_host() {
  [ -z "$dry_run" ] || return 0
  on_host "$1" bash -s <<'EOF'
rc=0
check() {
  local name=$1 i
  shift
  for i in $(seq 1 12); do
    if "$@" >/dev/null 2>&1; then
      echo "ok    $name"
      return 0
    fi
    sleep 5
  done
  echo "FAIL  $name"
  rc=1
}
check agent-role.target systemctl is-active --quiet agent-role.target
check executor curl -fsS -m 5 -o /dev/null http://127.0.0.1:38972/
check tunnel curl -fsS -m 5 http://127.0.0.1:20241/ready
check affine systemctl is-active --quiet affine.service
check rcsd systemctl is-active --quiet podman-rcsd.service
check rcsd-web systemctl is-active --quiet podman-rcsd-web.service
exit $rc
EOF
}

cmd_status() {
  load_secrets
  read_lease
  if [ -z "$lease" ]; then
    echo "lease:    none (run agent-host init <host>)"
  else
    echo "lease:    $(jq -c . <<<"$lease")"
  fi
  local released rc=0
  released=$(r2_get released.json 2>/dev/null) || rc=$?
  [ $rc -ne 0 ] || echo "released: $(jq -c . <<<"$released")"
  local h state
  for h in $(jq -r '.hosts | keys[]' "$hosts_file"); do
    state=$(
      on_host "$h" bash -s 2>/dev/null <<'EOF'
units=$(systemctl show -p ConsistsOf --value agent-role.target)
n=0 a=0 failed=
for u in $units; do
  n=$((n + 1))
  if systemctl is-active --quiet "$u"; then a=$((a + 1)); fi
  if systemctl is-failed --quiet "$u"; then failed="$failed $u"; fi
done
echo "agent-role.target $(systemctl is-active agent-role.target), $a of $n role units active${failed:+, failed:$failed}"
EOF
    ) || state="unreachable"
    echo "$h: $state"
  done
  echo "core:     $(snapshot_age core)"
  echo "bulk:     $(snapshot_age bulk)"
}

cmd_init() {
  local h=$1
  known_host "$h"
  load_secrets
  read_lease
  [ -z "$lease" ] || die "a lease exists already ($(jq -c . <<<"$lease")); use agent-host move"
  step "first lease, naming $h"
  write_lease "$h" 1 true
  step "starting the role on $h"
  run_guard "$h"
  step "DNS"
  update_dns "$h"
  step "checks on $h"
  check_host "$h"
}

cmd_move() {
  local to=$1 lease_force=false released rc
  known_host "$to"
  load_secrets
  read_lease
  [ -n "$lease" ] || die "no lease yet; run agent-host init <host>"
  if [ "$holder" = "$to" ]; then
    echo "$to holds the lease already (epoch $epoch)"
    step "DNS"
    update_dns "$to"
    step "checks on $to"
    check_host "$to"
    return 0
  fi

  if [ "$holder" != none ] && on_host "$holder" true 2>/dev/null; then
    step "lease to none, so $holder stops"
    write_lease none $((epoch + 1)) false
    epoch=$((epoch + 1))
    step "stopping the role on $holder and backing up its state"
    run_guard "$holder"
    if [ -z "$dry_run" ]; then
      rc=0
      released=$(r2_get released.json) || rc=$?
      if [ $rc -ne 0 ] || [ "$(jq -r .epoch <<<"$released")" != "$epoch" ]; then
        die "$holder did not release epoch $epoch; see: ssh $holder journalctl -u agent-role-guard"
      fi
      echo "released: $(jq -c . <<<"$released")"
    fi
  else
    if [ "$holder" = none ]; then
      rc=0
      released=$(r2_get released.json) || rc=$?
      if [ $rc -eq 0 ] && [ "$(jq -r .epoch <<<"$released")" = "$epoch" ]; then
        echo "resuming: $(jq -r .host <<<"$released") released epoch $epoch"
      elif [ -z "$force" ]; then
        die "the lease names no host and nothing released epoch $epoch; --force moves anyway"
      else
        lease_force=true
      fi
    else
      echo "$holder does not answer over ssh. Its newest snapshots:"
      echo "  core: $(snapshot_age core)"
      echo "  bulk: $(snapshot_age bulk)"
      [ -n "$force" ] || die "refusing to move without its final backup; --force moves anyway, losing what changed since"
      step "lease to none"
      write_lease none $((epoch + 1)) false
      epoch=$((epoch + 1))
      lease_force=true
    fi
  fi

  step "lease to $to"
  write_lease "$to" $((epoch + 1)) "$lease_force"
  step "restoring state and starting the role on $to"
  run_guard "$to" || die "the guard on $to failed; see: ssh $to journalctl -u agent-role-guard"
  step "DNS"
  update_dns "$to"
  step "checks on $to"
  check_host "$to"
}

args=()
for a in "$@"; do
  case $a in
  --dry-run) dry_run=1 ;;
  --force) force=1 ;;
  -h | --help) usage ;;
  -*) usage ;;
  *) args+=("$a") ;;
  esac
done
set -- "${args[@]}"

case ${1:-} in
status)
  [ $# -eq 1 ] || usage
  cmd_status
  ;;
init)
  [ $# -eq 2 ] || usage
  cmd_init "$2"
  ;;
move)
  [ $# -eq 2 ] || usage
  cmd_move "$2"
  ;;
*) usage ;;
esac
