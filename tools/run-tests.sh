#!/usr/bin/env bash
# Thin wrapper: ./tools/run-tests.sh [same options as run-tests.ps1, e.g. -Fast -Quick -Group sim -Jobs 4]
exec pwsh -NoProfile -File "$(dirname "$0")/run-tests.ps1" "$@"
