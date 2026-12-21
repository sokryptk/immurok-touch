#!/usr/bin/env bash
# Remove immurok-touch and put the stock immurok dialog back.
set -euo pipefail
DEST="$HOME/.local/lib/immurok-touch"
UNITS="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"

if systemctl --user list-unit-files immurok-touch-agent.service >/dev/null 2>&1; then
  systemctl --user disable --now immurok-touch-agent.service 2>/dev/null || true
fi
systemctl --user disable --now immurok-touch-sudo.service 2>/dev/null || true
rm -f "$UNITS/immurok-touch-agent.service" "$UNITS/immurok-touch-sudo.service" "$UNITS/immurok-session-agent.service.d/immurok-touch.conf"
rmdir "$UNITS/immurok-session-agent.service.d" 2>/dev/null || true
systemctl --user daemon-reload
systemctl --user restart immurok-session-agent.service || true

if [[ -f "$DEST/.replaced-agents" ]]; then
  while read -r unit; do
    [[ -n "$unit" ]] || continue
    echo "Re-enabling $unit"
    systemctl --user enable --now "$unit" 2>/dev/null || systemctl --user start "$unit" || true
  done < "$DEST/.replaced-agents"
fi
rm -rf "$DEST"
echo "immurok-touch removed. If you edited your compositor config to stop another polkit agent, restore that line."
