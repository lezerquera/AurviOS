"""Process-wide locale for human-facing text only, not decision codes."""
import gettext
import os
from pathlib import Path

def ui_language():
    preferences = os.environ.get("LANGUAGE") or os.environ.get("LC_ALL") or os.environ.get("LC_MESSAGES") or os.environ.get("LANG") or "en"
    for item in preferences.split(":"):
        language = item.split(".")[0].split("@")[0].replace("-", "_").split("_")[0].lower()
        if language in ("en","es"):
            return language
    return "en"

_ = gettext.translation("aurvios-mind-backend", Path(__file__).resolve().parent / "locale",
                        languages=[ui_language()], fallback=True).gettext
