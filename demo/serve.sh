#!/bin/sh
# Serves the demo apps to this Mac only. Open http://localhost:4141
cd "$(dirname "$0")" && exec python3 -m http.server "${1:-4141}" --bind 127.0.0.1
