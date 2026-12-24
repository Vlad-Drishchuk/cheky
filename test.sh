#!/bin/zsh
# Тести: ./test.sh <папка для результатів> [папка зі справжніми чеками]
set -e
cd "${0:a:h}"; mkdir -p "$1"
swiftc -swift-version 5 -O Sources/Core.swift Sources/Learner.swift Sources/Purpose.swift Sources/Share.swift Sources/Months.swift Tests/main.swift -o "$1/tests"
"$1/tests" "$@"
