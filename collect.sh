#!/bin/zsh
# Спільна база: що надіслали користувачі і що вже перевірено. Доступ має лише власник проєкту Firebase.
#   ./collect.sh                       показати записи
#   ./collect.sh --publish [код …]     додати в базу назви з 3+ комп'ютерів і названі коди, підписати, викласти на GitHub
set -e
cd "${0:a:h}"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
U="https://firestore.googleapis.com/v1/projects/cheky-receipts/databases/(default)/documents/names?pageSize=300"
print -r -- "header = \"Authorization: Bearer $(gcloud auth print-access-token)\"" > "$T/auth"; chmod 600 "$T/auth"
N=0; P=""
while :; do
  curl -fsS -g -K "$T/auth" "$U${P:+&pageToken=$P}" -o "$T/page$N.json"
  P=$(python3 -I -c 'import json,sys,urllib.parse; print(urllib.parse.quote(json.load(open(sys.argv[1])).get("nextPageToken",""),safe=""))' "$T/page$N.json")
  N=$((N+1)); [ -n "$P" ] || break
done
python3 -I - "$T" "$@" <<'PY'
import base64, collections, glob, json, os, sys
t, args = sys.argv[1], sys.argv[2:]
publish, chosen = "--publish" in args, {a for a in args if a.isdigit()}
base = {}
if os.path.exists("Shared/base.json"):
    base = {e["code"]: e for e in json.loads(base64.b64decode(json.load(open("Shared/base.json"))["payload"]))}
votes = collections.defaultdict(collections.Counter)
uses = collections.defaultdict(collections.Counter)
for p in glob.glob(t + "/page*.json"):
    for d in json.load(open(p)).get("documents", []):
        f = d["fields"]; votes[f["code"]["stringValue"]][f["name"]["stringValue"]] += 1
        if "purpose" in f: uses[f["code"]["stringValue"]][f["purpose"]["stringValue"]] += 1
for code, names in sorted(votes.items()):
    (name, n), rest = names.most_common(1)[0], names.most_common()[1:]
    clear = not rest or rest[0][1] < n
    p = uses[code].most_common()
    purpose = p[0][0] if p and (len(p) == 1 or p[1][1] < p[0][1]) else None
    # Призначення, як і назва, має збігтися в 3+ комп'ютерів (або власник сам назвав код). Інакше лишається те, що вже в базі.
    if purpose and p[0][1] < 3 and code not in chosen: purpose = None
    purpose = purpose or base.get(code, {}).get("purpose")
    new = {"code": code, "name": name, **({"purpose": purpose} if purpose else {})}
    state = "у базі" if base.get(code) == new else "готова" if n >= 3 and clear else "чекає на перевірку"
    print(f"{code}  {name}  голосів: {n}  призначення: {", ".join(f"{a} ({b})" for a, b in p) or "-"}  {state}" + "".join(f"\n          інша назва: {a} ({b})" for a, b in rest))
    if publish and clear and (n >= 3 or code in chosen): base[code] = new
if not votes: print("Записів ще немає")
print("Компаній у спільній базі:", len(base))
if publish: open(t + "/payload", "w").write(json.dumps([e for _, e in sorted(base.items())], ensure_ascii=False))
PY
[ -f "$T/payload" ] || exit 0
swiftc Tools/sign.swift -o "$T/sign"
[ "$("$T/sign" key)" = "$(cat UPDATE_KEY.pub)" ] || { echo "Ключ підпису не той, що в програмі"; exit 1; }
mkdir -p Shared
echo "{\"payload\":\"$(base64 -i "$T/payload")\",\"sig\":\"$("$T/sign" file "$T/payload")\"}" > Shared/base.json
git add Shared/base.json
git diff --cached --quiet -- Shared/base.json && { echo "Нового немає"; exit 0; }
[ -n "$NO_PUSH" ] && exit 0
git -c user.name="$(git log -1 --format=%an)" -c user.email="$(git log -1 --format=%ae)" commit -q -m "Спільна база компаній" -- Shared/base.json
git push -q origin HEAD; echo "Викладено на GitHub"
