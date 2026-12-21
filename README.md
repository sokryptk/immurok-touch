# immurok-touch

Touch ID–style fingerprint sheet and a fingerprint-first polkit agent for the [immurok](https://immurok.com) key on Linux. Unofficial.

<p align="center">
  <img src="docs/sheet.png" width="260" alt="fingerprint sheet">
  <img src="docs/password.png" width="290" alt="password fallback">
  <img src="docs/sheet-agent.png" width="310" alt="imk agent approval">
</p>

- **`immurok-auth-dialog`**: drop-in replacement for immurok's dialog. It shows the requesting app, what's being authorized, an animated glyph and a blurred backdrop. If it fails to load, it execs the stock dialog.
- **`immurok-touch-sudo`**: immurok only shows a dialog for polkit; sudo just prints "Please verify your fingerprint..." in the terminal. This follows pam_immurok's journal lines and opens the same sheet for sudo, naming the command. Cancel = Ctrl+C (sudo falls back to its password prompt).
- **`immurok-touch-agent`**: polkit agent that shows nothing until PAM asks for a password, so the fingerprint goes first and the password sheet is only the fallback. Replaces hyprpolkitagent, polkit-gnome and the like.

## Install

```sh
# Arch deps (layer-shell, grim and pillow are optional: without them you get plain windows, no blur)
sudo pacman -S --needed python-gobject gtk4 gtk4-layer-shell polkit python-pillow grim

git clone https://github.com/sokryptk/immurok-touch && cd immurok-touch
./install.sh               # sheet + polkit agent
./install.sh --no-polkit   # sheet only
./uninstall.sh             # revert; re-enables the polkit agent it replaced
```

Per-user only. Files go to `~/.local/lib/immurok-touch/`; the installer adds a drop-in for `immurok-session-agent.service` and the unit `immurok-touch-agent.service`. If your compositor config starts another polkit agent (`exec-once`, `hl.exec_cmd`), remove that line.

Needs immurok paired with its sudo/polkit PAM hooks installed (`immurok-cli settings`). App names and blur need Hyprland.

## Test

```sh
systemctl --user is-active immurok-touch-agent immurok-session-agent   # both: active

pkexec true && echo ok          # sheet only, no password window → touch → tick → ok
pkexec true && echo ok          # wrong finger → red buzz "Try again" → right finger → tick
pkexec true && echo ok          # Cancel the sheet → password sheet → wrong pw shakes, right pw → ok
pkexec true; echo $?            # Cancel both sheets → non-zero, nothing left on screen
sudo -k && sudo pacman -Syu     # sheet: "Run pacman -Syu as administrator." → touch → tick
imk run --agent -- sudo true    # agent mode: command + countdown ring
```

Debug:

```sh
journalctl --user -u immurok-touch-agent -e
journalctl --user -u immurok-touch-sudo -e
cat $XDG_RUNTIME_DIR/immurok-touch.log      # why the sheet fell back to stock
systemctl --user stop immurok-touch-agent
IMMUROK_TOUCH_DEBUG=1 ~/.local/lib/immurok-touch/immurok-touch-agent   # then pkexec true elsewhere
```

## How it works

- `immurok-session-agent` launches the dialog that sits **next to its own executable**, not the one on `$PATH`. The drop-in runs a fresh copy of the agent from `~/.local/lib/immurok-touch/` (re-copied on every start, so immurok upgrades are picked up).
- Dialog contract is unchanged: no args = PAM prompt; `--agent --command --timeout` = imk; SIGTERM = done; exit 1 = reject.
- Hyprland won't blur these layer surfaces, so the sheet grabs the monitor with `grim` and blurs it with Pillow. The temp file lives in `$XDG_RUNTIME_DIR` and is deleted on close.
- For sudo the daemon sends no dialog request, but pam_immurok logs `Auth request: … service=sudo` (with sudo's PID) to the journal. `immurok-touch-sudo` opens the sheet on that and closes it on `Approved`, Ctrl+C, the PAM timeout or sudo exiting. Lock-screen services are skipped.
- The agent implements polkit's `AuthenticationAgent` D-Bus interface directly. `PolkitAgent.Listener` segfaults under PyGObject, which drops its callback's user_data. PAM runs through `PolkitAgent.Session`. The polkit message is passed to the sheet via `$XDG_RUNTIME_DIR/immurok-touch-context.json`.

MIT
