#!/bin/bash
# Starts a throwaway local Supabase with this repo's schema and three test players,
# and prints the anon key. Needs Docker. Never touches the live project.
# Usage: ios/Tests/backend.sh start|reset|stop
set -euo pipefail
repo=$(cd "$(dirname "$0")/../.." && pwd)
work=${TMPDIR:-/tmp}/answer-key-backend
supabase() { npx --yes supabase@3.8.0 "$@" --workdir "$work"; }

if [ "${1:-start}" = stop ]; then supabase stop --no-backup; exit; fi

mkdir -p "$work/supabase/migrations" "$work/supabase/templates"
[ -f "$work/supabase/config.jsonc" ] || supabase init --yes >&2 </dev/null
cp "$repo/supabase/schema.sql" "$work/supabase/migrations/20260101000001_schema.sql"
cp "$repo/supabase/addons.sql" "$work/supabase/migrations/20260101000002_addons.sql"
cp "$repo/supabase/stocks.sql" "$work/supabase/migrations/20260101000003_stocks.sql"
# The same email the live project sends, including to confirm new players. See SETUP.md.
cp "$repo/supabase/sign-in-email.html" "$work/supabase/templates/code.html"
node - "$work/supabase/config.jsonc" <<'JS'
const fs = require('fs'), file = process.argv[2]
let text = fs.readFileSync(file, 'utf8')
if (!text.includes('templates/code.html')) {
  text = text.replace('"otp_length": 6', '"template": {"magic_link": {"subject": "Your code", "content_path": "./supabase/templates/code.html"}, "confirmation": {"subject": "Your code", "content_path": "./supabase/templates/code.html"}},\n      "otp_length": 6')
    .replace('"enable_confirmations": false', '"enable_confirmations": true')
    .replace('"email_sent": 2', '"email_sent": 200')
  fs.writeFileSync(file, text)
}
JS

if [ "${1:-start}" = reset ]; then supabase db reset >&2; else
  supabase start -x realtime,storage-api,imgproxy,studio,edge-runtime,logflare,vector,postgres-meta,supavisor >/dev/null
fi

status=$(supabase status -o json 2>/dev/null)
key() { node -pe 'const t=process.argv[1]; JSON.parse(t.slice(t.indexOf("{"), t.lastIndexOf("}")+1))[process.argv[2]]' "$status" "$1"; }
service=$(key SERVICE_ROLE_KEY)
call() { curl -fsS "http://127.0.0.1:54321$1" -H "apikey: $service" -H "Authorization: Bearer $service" -H 'Content-Type: application/json' -H 'Prefer: return=minimal' -d "$2"; }

for player in alice carol bob; do
  id=$(call /auth/v1/admin/users "{\"email\":\"$player@example.com\",\"password\":\"password\",\"email_confirm\":true}" | node -pe 'JSON.parse(require("fs").readFileSync(0)).id')
  call /rest/v1/profiles "{\"id\":\"$id\",\"username\":\"$player\"}"
done
market() { call /rest/v1/markets "{\"question\":\"$1\",\"creator_id\":\"$id\",\"options\":[\"Yes\",\"No\"],\"q_values\":[50,50],\"closes_at\":\"$(date -u -v+"$2" +%FT%TZ)\"}"; }
market "Will Bob finish the marathon?" 3d
market "Will it snow in May?" 5d
key ANON_KEY
