# immurok-touchsheet

A macOS Touch ID–style fingerprint prompt for the [immurok](https://immurok.com) fingerprint key on Linux, plus a polkit agent that puts the fingerprint first.

> Unofficial. Not affiliated with or endorsed by immurok.

<p align="center">
  <img src="docs/sheet.png" width="300" alt="Fingerprint sheet">
  &nbsp;
  <img src="docs/password.png" width="330" alt="Password fallback sheet">
</p>

## What it changes

**1. The fingerprint dialog.** immurok's stock `immurok-auth-dialog` is a plain GTK window. touchsheet replaces it with a centred sheet:

- the icon and name of the app that asked (from Hyprland's focus history)
- what is being authorized, e.g. *"1Password wants to unlock."*, taken from the polkit request
- an animated fingerprint glyph
- a blurred backdrop of whatever is behind it
- Esc / Cancel to reject

`imk run --agent` approvals get their own layout: the command is shown and a countdown ring runs around the fingerprint.

<p align="center"><img src="docs/sheet-agent.png" width="360" alt="Agent approval sheet"></p>

**2. The polkit agent (optional).** Agents like hyprpolkitagent or polkit-gnome open their password window as soon as a request arrives, even though `pam_immurok` answers first with your fingerprint. So you get two dialogs stacked on top of each other. `touchsheet-polkit-agent` shows nothing until PAM actually asks for a password: when the fingerprint fails, times out, or you press Cancel on the fingerprint sheet. Then it shows a password sheet in the same style, like *Use Password…* on a Mac.

## Requirements

- immurok installed, paired, with the polkit/sudo PAM hooks installed (`immurok-cli settings`)
- Python 3 with PyGObject, GTK 4, and the `Polkit-1.0` / `PolkitAgent-1.0` typelibs
- Recommended: `gtk4-layer-shell` (draws the sheets as overlays), `grim` + Pillow (blurred backdrop), Hyprland (app names/icons and backdrop)

Arch:

```sh
sudo pacman -S --needed python-gobject gtk4 gtk4-layer-shell polkit python-pillow grim
```

Without the optional pieces it still works: the sheets open as normal windows on a solid background.

## Install

```sh
git clone https://github.com/sokryptk/immurok-touchsheet
cd immurok-touchsheet
./install.sh              # fingerprint sheet + polkit agent
./install.sh --no-polkit  # fingerprint sheet only, keep your current polkit agent
```

Then try `pkexec true` or `sudo -k && sudo true`.

Everything is per-user. The installer:

- copies the files to `~/.local/lib/immurok-touchsheet/`
- adds a drop-in to `immurok-session-agent.service` (see [How it works](#how-it-works))
- installs `touchsheet-polkit-agent.service` and enables it for `graphical-session.target`
- stops and disables known polkit agents running as systemd user units (hyprpolkitagent, polkit-gnome, polkit-kde, lxqt, mate) and records them, so uninstall can bring them back

It never touches `/usr` or `/etc`.

If your compositor config starts a polkit agent itself (`exec-once = …hyprpolkitagent`, or `hl.exec_cmd(...)` in a Lua config), the installer warns you. Remove that line, or the two agents will race at login.

## Uninstall

```sh
./uninstall.sh
```

This brings back the stock immurok dialog and re-enables any polkit agent the installer disabled.

## How it works

- **The dialog.** `immurok-session-agent` launches `immurok-auth-dialog` from the folder its own executable lives in, not from `PATH`. The drop-in runs a fresh copy of `/usr/bin/immurok-session-agent` from `~/.local/lib/immurok-touchsheet/`, next to the touchsheet dialog. The copy is refreshed every time the service starts, so immurok upgrades are picked up on the next restart or login.
- **The contract.** Same as the stock dialog: no args for PAM prompts; `--agent --command … --timeout …` for `imk`; SIGTERM from the daemon means done; exit 1 on Cancel means reject. If touchsheet fails to load for any reason, it execs the stock dialog, so authentication never breaks. Errors are logged to `$XDG_RUNTIME_DIR/touchsheet.log`.
- **The backdrop.** Hyprland won't blur this kind of overlay, so the sheet grabs the focused monitor with `grim` as it opens and blurs it with Pillow. The blurred image is written to `$XDG_RUNTIME_DIR` and deleted when the sheet closes.
- **The polkit agent.** It implements polkit's `AuthenticationAgent` D-Bus interface directly. (`PolkitAgent.Listener` can't be subclassed from Python: PyGObject drops its callback data and libpolkit-agent segfaults.) PAM runs through `PolkitAgent.Session`, and the password sheet only appears on a PAM password request. Before each request starts, the agent writes the polkit message to `$XDG_RUNTIME_DIR/touchsheet-context.json`; that's how the fingerprint sheet knows what is being authorized.

## Troubleshooting

- **Still seeing the old dialog:** `systemctl --user restart immurok-session-agent`, then check that `readlink /proc/$(systemctl --user show -p MainPID --value immurok-session-agent)/exe` points into `~/.local/lib/immurok-touchsheet/`.
- **`pkexec` says "Error creating textual authentication agent":** no polkit agent is running. Check `systemctl --user status touchsheet-polkit-agent` and `journalctl --user -u touchsheet-polkit-agent`.
- **Debug the polkit agent:** `systemctl --user stop touchsheet-polkit-agent && TOUCHSHEET_DEBUG=1 ~/.local/lib/immurok-touchsheet/touchsheet-polkit-agent`

## License

MIT
