#!/bin/zsh
# Скільки людей користується програмою. Бачить лише власник проєкту Firebase: ./stats.sh
set -e
cd "${0:a:h}"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
U="https://firestore.googleapis.com/v1/projects/cheky-receipts/databases/(default)/documents/seen?pageSize=300"
print -r -- "header = \"Authorization: Bearer $(gcloud auth print-access-token)\"" > "$T/auth"; chmod 600 "$T/auth"
N=0; P=""
while :; do
  curl -fsS -g -K "$T/auth" "$U${P:+&pageToken=$P}" -o "$T/page$N.json"
  P=$(python3 -I -c 'import json,sys,urllib.parse; print(urllib.parse.quote(json.load(open(sys.argv[1])).get("nextPageToken",""),safe=""))' "$T/page$N.json")
  N=$((N+1)); [ -n "$P" ] || break
done
gh api "repos/$(cat REPO)/releases" > "$T/releases.json" 2>/dev/null || echo '[]' > "$T/releases.json"
python3 -I - "$T" <<'PY'
import collections, datetime, glob, json, sys
t = sys.argv[1]; now = datetime.datetime.now(datetime.timezone.utc)
seen = []
for p in glob.glob(t + "/page*.json"):
    for d in json.load(open(p)).get("documents", []):
        f = d["fields"]
        seen.append((f["month"]["stringValue"], f["version"]["stringValue"], datetime.datetime.fromisoformat(f["at"]["timestampValue"][:19] + "+00:00")))
months = collections.Counter(m for m, _, _ in seen)
print("Користувачів за останню добу:", sum((now - a).days < 1 for _, _, a in seen))
print("За місяцями:" if months else "За місяцями: ще нікого")
for m, n in sorted(months.items()): print(f"  {m}  {n}")
if months:
    top = max(months)
    print("Версії цього місяця:", ", ".join(f"{v}: {n}" for v, n in sorted(collections.Counter(v for m, v, _ in seen if m == top).items(), reverse=True)))
print("Завантажень із GitHub (разом із перевірками після випуску):")
for r in json.load(open(t + "/releases.json")):
    c = {a["name"]: a["download_count"] for a in r["assets"]}
    print(f"  {r['tag_name']}  установник {c.get('Cheky.dmg', 0)}, оновлення {c.get('Cheky.zip', 0)}")
PY
