"""Shared bits for the immurok-touch fingerprint and password sheets.

Kept free of GTK imports so the screen capture can start before GTK loads.
"""

import io
import json
import os
import subprocess
import time

RUNTIME = os.environ.get("XDG_RUNTIME_DIR", "/tmp")
CONTEXT_FILE = os.path.join(RUNTIME, "immurok-touch-context.json")


def start_capture():
    """Start grabbing the focused monitor in the background.

    Returns (process, monitor) or (None, None). Hyprland + grim only; on other
    compositors the sheets fall back to a solid background.
    """
    try:
        mons = json.loads(subprocess.run(["hyprctl", "monitors", "-j"], capture_output=True,
                                         text=True, timeout=0.5).stdout)
        mon = next(m for m in mons if m.get("focused"))
        proc = subprocess.Popen(["grim", "-t", "ppm", "-o", mon["name"], "-"],
                                stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        return proc, mon
    except Exception:
        return None, None


def build_backdrop(capture, monitor, tag):
    """Blur a capture and return (css_bytes, png_path), or None.

    The sheet is centred on the monitor, so a monitor-sized background centred
    on the card lines up with what is really behind it.
    """
    if capture is None:
        return None
    try:
        from PIL import Image, ImageEnhance, ImageFilter
        raw, _ = capture.communicate(timeout=1.5)
        im = Image.open(io.BytesIO(raw)).convert("RGB")
        im = im.reduce(max(1, im.width // 640))            # ~640 px wide
        im = im.filter(ImageFilter.GaussianBlur(7))
        im = ImageEnhance.Color(im).enhance(1.5)           # macOS-style vibrancy
        path = os.path.join(RUNTIME, f"immurok-touch-{tag}-{os.getpid()}.png")
        im.save(path, compress_level=1)
        scale = float(monitor.get("scale") or 1)
        lw, lh = round(monitor["width"] / scale), round(monitor["height"] / scale)
        css = f"""
.sheet {{
  background-color: transparent;
  background-image: linear-gradient(rgba(24, 24, 28, 0.30), rgba(24, 24, 28, 0.42)),
                    url("file://{path}");
  background-size: auto, {lw}px {lh}px;
  background-position: center, center;
  background-repeat: no-repeat;
}}
"""
        return css.encode(), path
    except Exception:
        return None


def friendly(message):
    """Turn a polkit message into (title or None, reason).

    'Authenticate to unlock 1Password'  -> ('1Password', 'wants to unlock.')
    'Authentication is needed to run `/usr/bin/true' as the super user'
                                        -> (None, 'Run /usr/bin/true as administrator.')
    """
    m = (message or "").strip().rstrip(".")
    low = m.lower()
    if low.startswith("authentication is needed to run `"):
        cmd = m.split("`", 1)[1].split("'", 1)[0]
        return None, f"Run {cmd} as administrator."
    for pre in ("authentication is required to ", "authentication is needed to ",
                "authenticate to "):
        if low.startswith(pre):
            rest = m[len(pre):]
            words = rest.split()
            # "unlock 1Password" -> app name + verb
            if 2 <= len(words) <= 4 and words[0].islower() and (words[-1][:1].isupper() or words[-1][:1].isdigit()):
                return " ".join(words[1:]), f"wants to {words[0]}."
            return None, rest[:1].upper() + rest[1:] + "."
    return None, (m + ".") if m else "An app is requesting your approval."


def write_context(message, icon):
    try:
        with open(CONTEXT_FILE, "w") as f:
            json.dump({"t": time.time(), "message": message, "icon": icon}, f)
    except OSError:
        pass


def clear_context():
    try:
        os.unlink(CONTEXT_FILE)
    except OSError:
        pass


def read_context(max_age=15):
    """The polkit request currently being authorized, if one is fresh."""
    try:
        with open(CONTEXT_FILE) as f:
            ctx = json.load(f)
        if time.time() - float(ctx.get("t", 0)) <= max_age:
            return ctx
    except (OSError, ValueError):
        pass
    return None
