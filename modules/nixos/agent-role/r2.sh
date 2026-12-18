# R2 objects under the role's prefix, signed with curl's SigV4. Callers set
# R2_BASE (the restic repository URL without "s3:"), R2_PREFIX and the AWS_*
# key pair. Credentials go to curl on stdin, never on its command line.

r2_curl() {
  printf 'user = "%s:%s"\n' "$AWS_ACCESS_KEY_ID" "$AWS_SECRET_ACCESS_KEY" |
    curl -sS --max-time 30 --aws-sigv4 "aws:amz:auto:s3" -K - "$@"
}

r2_url() {
  printf '%s/%s/%s' "$R2_BASE" "$R2_PREFIX" "$1"
}

# r2_get <key>: the object on stdout. Exit 3 when it does not exist, 2 when R2
# could not be asked.
r2_get() {
  local body code
  body=$(mktemp)
  code=$(r2_curl -o "$body" -w '%{http_code}' "$(r2_url "$1")") || code=000
  case $code in
  200)
    cat "$body"
    rm -f "$body"
    ;;
  404)
    rm -f "$body"
    return 3
    ;;
  *)
    echo "R2 GET $1: HTTP $code $(head -c 300 "$body")" >&2
    rm -f "$body"
    return 2
    ;;
  esac
}

# r2_put <key> <file>
r2_put() {
  local body code
  body=$(mktemp)
  code=$(r2_curl -X PUT -H 'Content-Type: application/json' --data-binary "@$2" \
    -o "$body" -w '%{http_code}' "$(r2_url "$1")") || code=000
  if [ "${code:0:1}" != 2 ]; then
    echo "R2 PUT $1: HTTP $code $(head -c 300 "$body")" >&2
    rm -f "$body"
    return 2
  fi
  rm -f "$body"
}
