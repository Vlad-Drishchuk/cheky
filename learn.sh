#!/bin/zsh
# Спільна модель: вчиться на числових прикладах тих, хто погодився. Доступ має лише власник проєкту Firebase.
#   ./learn.sh             скільки прикладів і чи стало краще
#   ./learn.sh --prepare   записати й підписати Shared/model.json на цьому Mac (далі ./dataset.sh check)
#   ./learn.sh --publish   викласти підготовлену модель на GitHub
set -e
cd "${0:a:h}"
case "$1" in ""|--prepare|--publish) ;; *) sed -n '3,5p' "${0:a}"; exit 1;; esac
if [ "$1" = "--publish" ]; then
  [ -f Shared/model.json ] || { echo "Спершу ./learn.sh --prepare"; exit 1; }
  git add Shared/model.json
  git diff --cached --quiet -- Shared/model.json && { echo "Нового немає"; exit 0; }
  git -c user.name="$(git log -1 --format=%an)" -c user.email="$(git log -1 --format=%ae)" commit -q -m "Спільна модель" -- Shared/model.json
  git push -q origin HEAD; echo "Викладено на GitHub"; exit 0
fi
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
U="https://firestore.googleapis.com/v1/projects/cheky-receipts/databases/(default)/documents/lessons?pageSize=300"
print -r -- "header = \"Authorization: Bearer $(gcloud auth print-access-token)\"" > "$T/auth"; chmod 600 "$T/auth"
N=0; P=""
while :; do
  curl -fsS -g -K "$T/auth" "$U${P:+&pageToken=$P}" -o "$T/page$N.json"
  P=$(python3 -I -c 'import json,sys,urllib.parse; print(urllib.parse.quote(json.load(open(sys.argv[1])).get("nextPageToken",""),safe=""))' "$T/page$N.json")
  N=$((N+1)); [ -n "$P" ] || break
done
swiftc -swift-version 5 -O -parse-as-library Sources/Core.swift Sources/Learner.swift Sources/Purpose.swift Sources/Share.swift Tools/teach.swift -o "$T/teach"
"$T/teach" Sources/seed.json "$T/payload" "$T"/page*.json
[ "$1" = "--prepare" ] && [ -f "$T/payload" ] || exit 0
swiftc Tools/sign.swift -o "$T/sign"
[ "$("$T/sign" key)" = "$(cat UPDATE_KEY.pub)" ] || { echo "Ключ підпису не той, що в програмі"; exit 1; }
echo "{\"payload\":\"$(base64 -i "$T/payload")\",\"sig\":\"$("$T/sign" file "$T/payload")\"}" > Shared/model.json
echo "Готово: Shared/model.json. Тепер перевірте: ./dataset.sh check"
