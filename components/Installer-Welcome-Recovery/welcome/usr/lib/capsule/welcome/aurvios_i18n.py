"""Locale-aware presentation for the Welcome process. No diagnostic logic."""
import gettext
import os
from pathlib import Path

def ui_language():
    order = os.environ.get("LANGUAGE") or os.environ.get("LC_ALL") or os.environ.get("LC_MESSAGES") or os.environ.get("LANG") or "en"
    for locale in order.split(":"):
        language = locale.split(".")[0].split("@")[0].replace("-", "_").split("_")[0].lower()
        if language in ("es", "en"):
            return language
    return "en"

_ = gettext.translation("aurvios-welcome", Path(__file__).resolve().parent / "locale",
                        languages=[ui_language()], fallback=True).gettext
