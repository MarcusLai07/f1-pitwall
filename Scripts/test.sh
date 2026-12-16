#!/bin/bash
# Builds and runs the logic checks (Tests/) as a command-line tool. Nothing is launched, and macOS
# doesn't see another copy of Pit Wall.
#
#   Scripts/test.sh            # every check
#   Scripts/test.sh merge      # only the checks with "merge" in their name
#
# Exits 0 only when the build works and every check passes.
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/build-tool.sh

build_tool PitWallChecks
"$TOOL" "$@"
