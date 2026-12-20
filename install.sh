#!/usr/bin/env bash
# immurok-touchsheet installer. Per-user; never touches /usr or /etc.
#   ./install.sh               fingerprint sheet + polkit agent
#   ./install.sh --no-polkit   fingerprint sheet only (keep your polkit agent)
set -euo pipefail

SRC="$(cd "$(dirname "$0")" && pwd)"
DEST="$HOME/.local/lib/immurok-touchsheet"
UNITS="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
STATE="$DEST/.replaced-agents"
POLKIT=1
[[ "${1:-}" == "--no-polkit" ]] && POLKIT=0

say()  { printf '\033[1m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[33mwarning:\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[31merror:\033[0m %s\n' "$*" >&2; exit 1; }

# --- checks -----------------------------------------------------------------
[[ -x /usr/bin/immurok-session-agent ]] || die "immurok is not installed (no /usr/bin/immurok-session-agent)."
python3 - <<'PY' || die "missing Python GTK 4 bindings (python-gobject + gtk4)."
import gi; gi.require_version("Gtk", "4.0"); from gi.repository import Gtk
PY
if (( POLKIT )); then
  python3 - <<'PY' || die "missing polkit GObject bindings (Polkit-1.0 / PolkitAgent-1.0 typelibs)."
import gi; gi.require_version("Polkit", "1.0"); gi.require_version("PolkitAgent", "1.0")
from gi.repository import Polkit, PolkitAgent
PY
fi
python3 -c 'import gi; gi.require_version("Gtk4LayerShell", "1.0")' 2>/dev/null \
  || warn "gtk4-layer-shell not found: sheets will open as normal windows."
python3 -c 'import PIL' 2>/dev/null || warn "Pillow not found: no blurred backdrop (solid background instead)."
command -v grim >/dev/null || warn "grim not found: no blurred backdrop (solid background instead)."
command -v hyprctl >/dev/null || warn "hyprctl not found: app names/icons and backdrop need Hyprland."

# --- files --------------------------------------------------------------------
say "Installing to $DEST"
mkdir -p "$DEST" "$UNITS/immurok-session-agent.service.d"
install -m 755 "$SRC/immurok-auth-dialog" "$SRC/touchsheet-polkit-agent" "$DEST/"
install -m 644 "$SRC/touchsheet_common.py" "$DEST/"
install -m 644 "$SRC/systemd/immurok-session-agent-touchsheet.conf" \
  "$UNITS/immurok-session-agent.service.d/touchsheet.conf"

systemctl --user daemon-reload
say "Restarting immurok-session-agent"
systemctl --user restart immurok-session-agent.service

# --- polkit agent ---------------------------------------------------------------
if (( POLKIT )); then
  install -m 644 "$SRC/systemd/touchsheet-polkit-agent.service" "$UNITS/"
  systemctl --user daemon-reload
  : > "$STATE"
  for unit in hyprpolkitagent.service polkit-gnome-authentication-agent-1.service \
              polkit-kde-authentication-agent-1.service lxqt-policykit-agent.service \
              mate-polkit.service; do
    if systemctl --user is-active --quiet "$unit" || systemctl --user is-enabled --quiet "$unit" 2>/dev/null; then
      say "Stopping and disabling $unit (only one polkit agent can run)"
      echo "$unit" >> "$STATE"
      systemctl --user disable --now "$unit" 2>/dev/null || systemctl --user stop "$unit" || true
    fi
  done
  systemctl --user enable --now touchsheet-polkit-agent.service
  sleep 1
  systemctl --user is-active --quiet touchsheet-polkit-agent.service \
    || warn "touchsheet-polkit-agent failed to start; see: journalctl --user -u touchsheet-polkit-agent"

  # Agents started from compositor config would come back at next login.
  for cfg in "${XDG_CONFIG_HOME:-$HOME/.config}"/hypr/*.conf "${XDG_CONFIG_HOME:-$HOME/.config}"/hypr/*.lua \
             "${XDG_CONFIG_HOME:-$HOME/.config}"/sway/config "${XDG_CONFIG_HOME:-$HOME/.config}"/niri/config.kdl; do
    [[ -f "$cfg" ]] || continue
    if grep -nE 'polkit(agent|-gnome|-kde|-agent)|hyprpolkitagent' "$cfg" | grep -vE '^[0-9]+:[[:space:]]*(#|--)' >/dev/null; then
      warn "$cfg still starts another polkit agent at login:"
      grep -nE 'polkit(agent|-gnome|-kde|-agent)|hyprpolkitagent' "$cfg" >&2
      warn "remove that line, or it will race touchsheet-polkit-agent."
    fi
  done
fi

say "Done. Try it:  pkexec true"
