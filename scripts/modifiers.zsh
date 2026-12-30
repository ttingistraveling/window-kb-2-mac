#!/bin/zsh
set -eu
match='{"VendorID":7247,"ProductID":99,"PrimaryUsagePage":1,"PrimaryUsage":6,"Transport":"USB"}'
exec python3 -B "${0:A:h}/modifiers.py" "$match" "$@"
