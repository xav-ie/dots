# Shared by agent-state and agent-role-guard: the role's settings come from the
# JSON file in AGENT_STATE_CONFIG (agent-role.nix writes it).

conf=${AGENT_STATE_CONFIG:?AGENT_STATE_CONFIG is not set}
cfg() { jq -r "$1" "$conf"; }

host=$(cfg .host)
state_dir=$(cfg .stateDir)
units=()
while IFS= read -r u; do units+=("$u"); done < <(cfg '.units[]')

# The R2 key pair from the sops env file (KEY=value lines, read, not sourced),
# and the repository base every tier and the lease live under.
load_secrets() {
  local k v
  while IFS='=' read -r k v; do
    case $k in
    AWS_ACCESS_KEY_ID | AWS_SECRET_ACCESS_KEY) export "$k=$v" ;;
    esac
  done <"$(cfg .envFile)"
  R2_BASE=$(tr -d '[:space:]' <"$(cfg .repositoryFile)")
  R2_BASE=${R2_BASE#s3:}
  R2_PREFIX=$(cfg .prefix)
  export RESTIC_PASSWORD_FILE
  RESTIC_PASSWORD_FILE=$(cfg .passwordFile)
  export RESTIC_CACHE_DIR=$state_dir/cache
  # AGENT_STATE_RESTIC_BASE points the tiers at a local repo in tests.
  export RESTIC_REPOSITORY
  RESTIC_REPOSITORY=${AGENT_STATE_RESTIC_BASE:-$(tr -d '[:space:]' <"$(cfg .repositoryFile)")}/$R2_PREFIX/${tier:-}
}

# Every restic call follows use_tier then load_secrets.
use_tier() {
  case $1 in
  core | bulk) ;;
  *)
    echo "unknown tier: $1 (core or bulk)" >&2
    exit 2
    ;;
  esac
  tier=$1
}

any_unit_active() {
  local u
  for u in "${units[@]}"; do
    if systemctl is-active --quiet "$u"; then return 0; fi
  done
  return 1
}
