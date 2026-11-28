#!/bin/sh
set -eu

if [ "$(uname -s)" != Darwin ] || [ "$(id -u)" = 0 ]; then
  printf '%s\n' 'Run from your macOS desktop account.' >&2
  exit 1
fi

label=org.youku-4k-repair.auto
domain="gui/$(id -u)"
agent="$domain/$label"
agents="$HOME/Library/LaunchAgents"
plist="$agents/$label.plist"
data="$HOME/Library/Application Support/youku-4k-repair"
installed="$data/auto"

stop_agent() {
  if /bin/launchctl print "$agent" >/dev/null 2>&1; then
    /bin/launchctl bootout "$agent"
  fi
}

case "${1:-}" in
  status)
    if /bin/launchctl print "$agent" >/dev/null 2>&1; then
      printf '%s\n' 'LaunchAgent: loaded'
    else
      printf '%s\n' 'LaunchAgent: not loaded'
    fi
    if [ -f "$data/auto-status.txt" ]; then cat "$data/auto-status.txt"; fi
    exit
    ;;
  remove)
    stop_agent
    rm -f "$plist"
    printf '%s\n' 'Automatic patching disabled.'
    exit
    ;;
  install) ;;
  *) printf '%s\n' 'Usage: sh auto/macos.sh install|status|remove' >&2; exit 2 ;;
esac

node=$(command -v node) || { printf '%s\n' 'Node.js 18 or later is required.' >&2; exit 1; }
case "$node" in
  /*) ;;
  *) printf '%s\n' 'Use Node.js from an absolute path.' >&2; exit 1 ;;
esac
"$node" -e 'if (parseInt(process.versions.node, 10) < 18) process.exit(1)' || {
  printf '%s\n' 'Node.js 18 or later is required.' >&2
  exit 1
}

repo=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd -P)
worker=auto/watch.cjs
patcher=mac/scripts/youku-patch-mac.cjs
if [ ! -f "$repo/$worker" ] || [ ! -f "$repo/$patcher" ]; then
  printf '%s\n' 'Run the installer from the full repository directory.' >&2
  exit 1
fi

xml_escape() { printf '%s' "$1" | sed -e 's/\&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'; }
mkdir -p "$agents" "$installed/auto" "$installed/mac/scripts"
pending=$(mktemp "$agents/$label.XXXXXXXX")
trap 'rm -f "$pending"' EXIT
cat > "$pending" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$label</string>
  <key>ProgramArguments</key>
  <array>
    <string>$(xml_escape "$node")</string>
    <string>$(xml_escape "$installed/$worker")</string>
  </array>
  <key>KeepAlive</key><true/>
</dict>
</plist>
EOF
/usr/bin/plutil -lint -- "$pending"
stop_agent
cp "$repo/$worker" "$installed/$worker"
cp "$repo/$patcher" "$installed/$patcher"
mv -f "$pending" "$plist"
/bin/launchctl bootstrap "$domain" "$plist"
printf '%s\n' 'Automatic patching enabled for this macOS user.'
