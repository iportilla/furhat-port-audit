#!/usr/bin/env bash
# Show Furhat-related network sockets on macOS.
# Usage: ./scripts/check-ports.sh          (one snapshot)
#        ./scripts/check-ports.sh --watch  (refresh every 2 seconds)
# Note: macOS netstat cannot show process names; lsof can. Needs sudo to see everything.

snapshot() {
  echo "== Listening ports (Furhat / java) =="
  sudo lsof -iTCP -sTCP:LISTEN -n -P | awk 'NR==1 || /java|Furhat|furhat/'
  echo
  echo "== Established connections (Furhat / java) =="
  sudo lsof -iTCP -sTCP:ESTABLISHED -n -P | awk 'NR==1 || /java|Furhat|furhat/'
}

if [[ "$1" == "--watch" ]]; then
  while true; do clear; date; snapshot; sleep 2; done
else
  snapshot
fi
