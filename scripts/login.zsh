#!/bin/zsh
# Register the two built applications for the next login. No keyboard settings change here.
set -eu
root=${0:A:h:h}
dir="$HOME/Library/LaunchAgents"
for app in ExternalCtrlTap KeypadMouse; do
    label="io.github.ttingistraveling.$app"
    file="$dir/$label.plist"
    case "${1:-}" in
        enable)
            [[ -x "$root/build/$app.app/Contents/MacOS/$app" ]] || { echo "Build $app first" >&2; exit 1; }
            mkdir -p "$dir"
            [[ ! -e "$file" ]] || { echo "Already exists: $file"; continue; }
            plutil -create xml1 "$file"
            plutil -insert Label -string "$label" "$file"
            plutil -insert ProgramArguments -array "$file"
            plutil -insert ProgramArguments.0 -string /usr/bin/open "$file"
            plutil -insert ProgramArguments.1 -string -g "$file"
            plutil -insert ProgramArguments.2 -string "$root/build/$app.app" "$file"
            plutil -insert RunAtLoad -bool YES "$file"
            plutil -lint "$file" ;;
        disable)
            rm -f "$file" ;;
        *) echo 'Usage: login.zsh enable|disable' >&2; exit 2 ;;
    esac
done
