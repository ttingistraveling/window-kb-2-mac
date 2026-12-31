#!/bin/zsh
# Install a private copy so that login does not depend on the checkout path.
set -eu
root=${0:A:h:h}
dir="$HOME/Library/Application Support/WindowKBFunctionKeys"
label=local.tting.WindowKBFunctionKeys
file="$HOME/Library/LaunchAgents/$label.plist"
case "${1:-}" in
    enable)
        [[ ! -e "$file" ]] || { echo "Already configured: $file"; exit 0; }
        [[ -x "$root/build/function_watch" ]] || { echo "Run make function-watch first" >&2; exit 1; }
        mkdir -p "$dir" "${file:h}"
        cp "$root"/scripts/{function_keys.py,modifiers.py,mapping.json} "$dir/"
        install -m 755 "$root/build/function_watch" "$dir/function_watch"
        tmp=$(mktemp "$dir/agent.XXXXXX")
        trap 'rm -f "$tmp"' EXIT
        plutil -create xml1 "$tmp"
        plutil -insert Label -string "$label" "$tmp"
        plutil -insert ProgramArguments -array "$tmp"
        plutil -insert ProgramArguments.0 -string "$dir/function_watch" "$tmp"
        plutil -insert RunAtLoad -bool YES "$tmp"
        plutil -insert StandardOutPath -string "$dir/result.log" "$tmp"
        plutil -insert StandardErrorPath -string "$dir/error.log" "$tmp"
        plutil -lint "$tmp"
        mv "$tmp" "$file"
        echo "Enabled for next login."
        ;;
    disable)
        rm -f "$file"
        echo "Disabled for next login."
        ;;
    *) echo "Usage: scripts/function_login.zsh enable|disable" >&2; exit 2 ;;
esac
