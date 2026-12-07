#!/usr/bin/env python3
"""Guard removed legacy fullscreen button selectors in Tweaks/YTVideoOverlay/Tweak.x.

YouTube 21.49.5 removed -[YTInlinePlayerBarContainerView enterFullscreenButton] and
-exitFullscreenButton in favor of -enterExitFullscreenButton. Upstream YTVideoOverlay
(through 2.3.11 / 1863d87) still calls both legacy selectors without respondsToSelector:,
causing an unrecognized selector crash when opening any video.
"""
from pathlib import Path
import sys

TARGET = Path(__file__).resolve().parent.parent / "Tweaks" / "YTVideoOverlay" / "Tweak.x"

PATCHES = [
    (
        "YTQTMButton *enter = [self enterFullscreenButton];",
        "YTQTMButton *enter = [self respondsToSelector:@selector(enterFullscreenButton)] ? [self enterFullscreenButton] : nil;",
    ),
    (
        "YTQTMButton *exit = [self exitFullscreenButton];",
        "YTQTMButton *exit = [self respondsToSelector:@selector(exitFullscreenButton)] ? [self exitFullscreenButton] : nil;",
    ),
]


def main() -> int:
    text = TARGET.read_text(encoding="utf-8")
    changed = 0
    for old, new in PATCHES:
        if new in text:
            continue
        if old not in text:
            print(f"ERROR: expected snippet not found in {TARGET}: {old}", file=sys.stderr)
            return 1
        text = text.replace(old, new, 1)
        changed += 1
    if changed:
        TARGET.write_text(text, encoding="utf-8")
        print(f"Patched {changed} unguarded fullscreen selector(s) in {TARGET}")
    else:
        print(f"No changes needed in {TARGET} (already guarded)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
