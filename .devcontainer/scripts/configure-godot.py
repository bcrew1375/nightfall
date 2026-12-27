#!/usr/bin/env python3
"""Set Android paths in the container user's Godot settings, preserving other settings."""
import os
from pathlib import Path
import json
import re

home = Path.home()
config = Path(os.environ.get("XDG_CONFIG_HOME", home / ".config")) / "godot"
data = Path(os.environ.get("XDG_DATA_HOME", home / ".local/share")) / "godot"
config.mkdir(parents=True, exist_ok=True)
templates = data / "export_templates" / "4.7.stable"
templates.parent.mkdir(parents=True, exist_ok=True)
if not templates.exists() and not templates.is_symlink():
    templates.symlink_to(os.environ["NIGHTFALL_GODOT_TEMPLATE_DIR"], target_is_directory=True)
elif templates.resolve() != Path(os.environ["NIGHTFALL_GODOT_TEMPLATE_DIR"]).resolve():
    print(f"Keeping existing export templates: {templates}")
settings = config / "editor_settings-4.7.tres"
content = settings.read_text() if settings.exists() else '[gd_resource type="EditorSettings" format=3]\n\n[resource]\n'
if "[resource]" not in content:
    raise SystemExit(f"Unrecognized settings format: {settings}")
values = {
    "export/android/android_sdk_path": os.environ["ANDROID_HOME"],
    "export/android/java_sdk_path": os.environ["JAVA_HOME"],
    "export/android/debug_keystore": str(home / ".android/debug.keystore"),
    "export/android/debug_keystore_user": "androiddebugkey",
    "export/android/debug_keystore_pass": "android",
}
for key, value in values.items():
    entry = f"{key} = {json.dumps(value)}"
    pattern = rf"(?m)^{re.escape(key)}\s*=.*$"
    if re.search(pattern, content):
        content = re.sub(pattern, lambda _: entry, content)
    else:
        content = content.rstrip() + "\n" + entry + "\n"
settings.write_text(content)
print(f"Configured {settings}")
