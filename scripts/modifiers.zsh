#!/bin/zsh
set -eu
match='{"VendorID":7247,"ProductID":99,"PrimaryUsagePage":1,"PrimaryUsage":6}'
case "${1:-show}" in
  show) hidutil property --matching "$match" --get UserKeyMapping ;;
  apply) hidutil property --matching "$match" --set "$(cat "${0:A:h}/mapping.json")" ;;
  clear) hidutil property --matching "$match" --set '{"UserKeyMapping":[]}' ;;
  *) echo 'Usage: modifiers.zsh [show|apply|clear]' >&2; exit 2 ;;
esac
