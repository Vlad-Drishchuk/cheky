#!/bin/zsh
# Датасет для навчання, лише на цьому Mac і поза git:
#   ./dataset.sh add <тека з фото> [тека датасету]   додати нові чеки
#   ./dataset.sh check [тека датасету]               точність на звірених чеках
set -e
cd "${0:a:h}"; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
case "$1" in add) [ -d "$2" ] || { echo "Немає теки: $2"; exit 1; }; set -- add "$2" "${3:-Датасет}";; check) set -- check "${2:-Датасет}";; *) sed -n '3,4p' "${0:a}"; exit 1;; esac
swiftc -swift-version 5 -O -parse-as-library Sources/Core.swift Sources/Learner.swift Sources/Purpose.swift Sources/Share.swift Tools/dataset.swift -o "$T/dataset"
"$T/dataset" "$@"
