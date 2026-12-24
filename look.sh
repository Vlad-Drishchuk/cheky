#!/bin/zsh
# Показує, як програма читає теку чеків (лише на цьому комп'ютері): ./look.sh <тека> <куди покласти обрізані чеки>
set -e
cd "${0:a:h}"; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
swiftc -swift-version 5 -O -parse-as-library Sources/Core.swift Sources/Learner.swift Sources/Purpose.swift Sources/Share.swift Tools/look.swift -o "$T/look"
"$T/look" "$1" "$2"
