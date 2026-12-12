#!/usr/bin/env bash
# Signs this machine's rclone in to Google Drive through your own OAuth
# client, asking only for the drive.file scope (it sees just the files it
# makes), and writes the client and its token to
# /var/lib/state-backups/rclone.conf, readable by root only. Nothing goes in
# the repo: another machine signs in for itself.
set -euo pipefail

conf=/var/lib/state-backups/rclone.conf
sudo -v

read -rp "OAuth client ID: " client_id
read -rsp "OAuth client secret: " client_secret
echo

# rclone takes its options as unpadded base64 JSON.
options=$(jq -cn --arg id "$client_id" --arg secret "$client_secret" \
  '{client_id: $id, client_secret: $secret, scope: "drive.file"}' |
  base64 -w0 | tr -d '=')

echo "A Google sign-in opens in your browser. Pick the account Home Assistant backs up to."
out=$(nix run nixpkgs#rclone -- authorize drive "$options")

# rclone prints the result between "--->" and "<---End paste": the token
# JSON itself (older rclone), or base64 of {"token": "<token JSON>"}.
blob=$(printf '%s\n' "$out" | sed -n '/--->/,/<---/{//!p;}' | tr -d '[:space:]')
token=""
if printf '%s' "$blob" | jq -e '.refresh_token' >/dev/null 2>&1; then
  token=$blob
else
  padded=$blob
  while [ $((${#padded} % 4)) -ne 0 ]; do padded="$padded="; done
  decoded=$(printf '%s' "$padded" | tr '_-' '/+' | base64 -d 2>/dev/null || true)
  token=$(printf '%s' "$decoded" | jq -r 'if type == "object" and has("token") then .token else tojson end' 2>/dev/null || true)
fi

if ! printf '%s' "$token" | jq -e '.refresh_token' >/dev/null 2>&1; then
  echo "rclone's answer had no token in a form this script knows; nothing was saved." >&2
  echo "Its answer was ${#blob} characters long, between the paste markers." >&2
  exit 1
fi

sudo install -d -m 700 -o root -g root "$(dirname "$conf")"
printf '[gdrive]\ntype = drive\nscope = drive.file\nclient_id = %s\nclient_secret = %s\ntoken = %s\n' \
  "$client_id" "$client_secret" "$token" |
  sudo sh -c "umask 077 && cat > '$conf'"
echo "Saved to $conf."
