#!/bin/bash
# Starts an app and fails if it is not running ten seconds later.
#
#   scripts/check-launch.sh <Korobka.app>
set -euo pipefail

"$1/Contents/MacOS/Korobka" -updatesAutomatically NO &
pid=$!
sleep 10
kill -0 "$pid"
kill "$pid"
