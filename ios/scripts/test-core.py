#!/usr/bin/env python3
"""Reference tests for AETHERCore algorithms, in Python.

Why Python? This sandbox is Linux without Xcode/Swift (Swift toolchain
download is blocked: release-assets.githubusercontent.com is not allowlisted).
The Swift code in Sources/AETHERCore is a direct translation of these
algorithms; these tests prove the algorithms, and the Swift XCTest files in
Tests/AETHERCoreTests assert the same cases on macOS (`swift test`).

Run: python3 ios/scripts/test-core.py   (exit 0 = all pass)
"""
import math, sys

failures = []
def check(name, cond, detail=""):
    print(f"[{'PASS' if cond else 'FAIL'}] {name}" + (f" — {detail}" if detail else ""))
    if not cond:
        failures.append(name)

# --- Layout (mirrors Layout.swift) ---
def mode(w, h):
    return "columns" if (w >= 700 and w > h and h >= 600) else "stacked"

check("portrait iPad 820x1180 = stacked", mode(820, 1180) == "stacked")
check("landscape iPad 1180x820 = columns", mode(1180, 820) == "columns")
check("split 1/2 590x820 = stacked", mode(590, 820) == "stacked")
check("split 2/3 787x820 = stacked (width<height)", mode(787, 820) == "stacked")
check("large portrait 1024x1366 = stacked", mode(1024, 1366) == "stacked")
check("wide but short 1200x400 = stacked", mode(1200, 400) == "stacked")
check("wide compact 1000x550 = stacked for control fit", mode(1000, 550) == "stacked")

def shows_side(w, h):
    return mode(w, h) == "columns" and w >= 1100

def main_column(w, side):
    return max(0, (w - 40 - 2*24 - (280 if side else 0)) / 2)

def art_width(w, side):
    return max(120, main_column(w, side) - 16)

def art_height(w, h, side):
    return min(art_width(w, side) * 1.5, max(120, h - 220))

check("wide landscape 1180x820 keeps queue sidebar", shows_side(1180, 820))
check("medium landscape 1024x768 hides queue sidebar", not shows_side(1024, 768))
wide_col = main_column(1180, True)
check("wide portrait artwork uses free vertical space", art_height(1180, 820, True) > art_width(1180, True))
check("wide art stays inside available height", art_height(1180, 820, True) <= 820 - 220)
medium_col = main_column(1024, False)
check("medium landscape gets larger portrait artwork", art_height(1024, 768, False) > art_width(1024, False))
check("medium art stays inside available height", art_height(1024, 768, False) <= 768 - 220)

def grid_cols(w):
    return 4 if w >= 1200 else 3 if w >= 900 else 2 if w >= 500 else 1
check("grid 400->1, 600->2, 1000->3, 1366->4",
      (grid_cols(400), grid_cols(600), grid_cols(1000), grid_cols(1366)) == (1, 2, 3, 4))

# --- iPhone + iPad interface (mirrors Layout.swift GridLayout.albumColumns/libraryColumns)
def album_cols(w):
    return 4 if w >= 1100 else 3 if w >= 640 else 2 if w >= 320 else 1
check("album columns: SE 280->1, iPhone 353->2, Pro Max 410->2, iPad+sidebar 460->2, "
      "12.9 portrait+sidebar 664->3, iPad portrait 780->3, 1140->4, 1326->4",
      (album_cols(280), album_cols(353), album_cols(410), album_cols(460), album_cols(664),
       album_cols(780), album_cols(1140), album_cols(1326)) == (1, 2, 2, 2, 3, 3, 4, 4))

def library_cols(w):
    return 2 if w >= 640 else 1
check("library columns: iPhone 353->1, iPad+sidebar 460->1, iPad portrait 664->2, 780->2",
      (library_cols(353), library_cols(460), library_cols(664), library_cols(780)) == (1, 1, 2, 2))

def shell_chrome(compact_width):
    return "bottomTabBar" if compact_width else "sidebar"
check("shell chrome: compact (iPhone/Slide Over) -> bottom tab bar, regular iPad -> sidebar",
      shell_chrome(True) == "bottomTabBar" and shell_chrome(False) == "sidebar")

# --- Now Playing stacked tuning (mirrors NowPlayingLayout.stackedMetrics)
def stacked_metrics(w):
    if w < 500:
        return dict(compact=True, spacing=10, dial=128, cover_frac=0.37)
    return dict(compact=False, spacing=16, dial=180, cover_frac=0.52)

def stacked_cover(w, h):
    return max(120, min(w - 40, h * stacked_metrics(w)["cover_frac"]))

s = stacked_cover(820, 1180)
check("stacked cover fits width", 120 < s <= 820 - 40, f"s={s:.0f}")
check("iPad portrait keeps the original stacked tuning",
      stacked_metrics(820) == dict(compact=False, spacing=16, dial=180, cover_frac=0.52))
phone_metrics = stacked_metrics(393)
check("iPhone stacked tuning is compact and its cover fits the width",
      phone_metrics["compact"] and 120 < stacked_cover(393, 852) <= 393 - 40,
      f"cover={stacked_cover(393, 852):.0f}")

# --- EqMath (mirrors EqMath.swift / Equaliser.kt RBJ biquads) ---
def coeffs(shape, hz, gain_db, q, fs=48000):
    w = 2 * math.pi * hz / fs
    c = math.cos(w)
    alpha = math.sin(w) / (2 * q)
    a = 10 ** (gain_db / 40)
    shelf = 2 * math.sqrt(a) * alpha
    if shape == "peak":
        raw = [1+alpha*a, -2*c, 1-alpha*a, 1+alpha/a, -2*c, 1-alpha/a]
    elif shape == "lowShelf":
        raw = [a*((a+1)-(a-1)*c+shelf), 2*a*((a-1)-(a+1)*c), a*((a+1)-(a-1)*c-shelf),
               (a+1)+(a-1)*c+shelf, -2*((a-1)+(a+1)*c), (a+1)+(a-1)*c-shelf]
    elif shape == "lowPass":
        raw = [(1-c)/2, 1-c, (1-c)/2, 1+alpha, -2*c, 1-alpha]
    else:
        raise ValueError(shape)
    a0 = raw[3]
    return [raw[0]/a0, raw[1]/a0, raw[2]/a0, raw[4]/a0, raw[5]/a0]

def response_db(c, hz, fs=48000):
    w = 2 * math.pi * hz / fs
    cw, sw, c2w, s2w = math.cos(w), math.sin(w), math.cos(2*w), math.sin(2*w)
    num_re = c[0] + c[1]*cw + c[2]*c2w
    num_im = c[1]*sw + c[2]*s2w
    den_re = 1 + c[3]*cw + c[4]*c2w
    den_im = c[3]*sw + c[4]*s2w
    return 10 * math.log10(max((num_re**2+num_im**2)/(den_re**2+den_im**2), 1e-12))

flat = coeffs("peak", 1000, 0, 1)
check("flat peak = 0dB at 1kHz", abs(response_db(flat, 1000)) < 0.01,
      f"{response_db(flat, 1000):.4f} dB")
boost = coeffs("peak", 1000, 6, 1)
check("+6dB peak measures ~+6dB at centre", abs(response_db(boost, 1000) - 6) < 0.5,
      f"{response_db(boost, 1000):.2f} dB")
lp = coeffs("lowPass", 1000, 0, 0.707)
check("lowpass attenuates 10kHz by >10dB", response_db(lp, 10000) < -10,
      f"{response_db(lp, 10000):.1f} dB")

# --- Halftone (mirrors Halftone.swift) ---
def dots(w, h, spacing, brightness):
    out = []
    y = spacing / 2
    while y < h:
        x = spacing / 2
        while x < w:
            b = min(1, max(0, brightness(x, y)))
            if b > 0.02:
                out.append((x, y, b))
            x += spacing
        y += spacing
    return out

check("100x100@10 all-bright = 100 dots", len(dots(100, 100, 10, lambda x, y: 1)) == 100)
check("all-black = 0 dots", len(dots(100, 100, 10, lambda x, y: 0)) == 0)
check("tone clamped <=1", all(t <= 1 for _, _, t in dots(20, 20, 10, lambda x, y: 5)))

# --- FakeLibrary / PlaybackState (mirrors FakeLibraryTests) ---
tracks = [(f"fake:track-{i:02d}", 150_000 + i * 10_000) for i in range(1, 13)]
check("12 fake tracks, unique ids, positive durations",
      len(tracks) == 12 and len({t[0] for t in tracks}) == 12 and all(d > 0 for _, d in tracks))

print()
if failures:
    print(f"FAILED: {len(failures)}: {failures}")
    sys.exit(1)
print("ALL CORE TESTS PASSED (Python reference; Swift XCTest asserts the same on macOS)")
