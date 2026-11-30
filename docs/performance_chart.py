#!/usr/bin/env python3
"""Draw docs/emulator-performance.svg, the expected-performance chart in the README.

Standard library only. Edit RATINGS when real OUYA results come in, then run:
    python3 docs/performance_chart.py
The ratings are expectations for a Tegra 3 with OpenGL ES 2.0, not measurements.
"""
import os
from xml.sax.saxutils import escape

# (system, emulator, rating 0-5). Scale in SCALE below.
RATINGS = [
    ("NES / Famicom", "FCEUmm", 5),
    ("SNES / Super Famicom", "Snes9x 2010", 5),
    ("Game Boy / Color", "Gambatte", 5),
    ("Mega Drive / Genesis", "Genesis Plus GX", 5),
    ("Master System / Game Gear", "Genesis Plus GX", 5),
    ("PC Engine / TurboGrafx-16", "Beetle PCE Fast", 5),
    ("Atari 2600 / 7800 / Lynx", "Stella 2014, ProSystem, Handy", 5),
    ("Neo Geo Pocket / WonderSwan", "Beetle NGP, Beetle WSwan", 5),
    ("ScummVM adventures", "ScummVM", 5),
    ("Game Boy Advance", "mGBA (gpSP if slow)", 4),
    ("PlayStation", "PCSX ReARMed", 4),
    ("Sega CD / 32X", "Genesis Plus GX, PicoDrive", 4),
    ("PC Engine CD", "Beetle PCE Fast", 4),
    ("Arcade / Neo Geo", "FinalBurn Neo, MAME 2003-Plus", 4),
    ("DOS", "DOSBox Pure", 3),
    ("Nintendo 64", "Mupen64Plus-Next", 2),
    ("Nintendo DS", "DraStic (DeSmuME 2015 slower)", 2),
    ("PSP", "PPSSPP 1.19", 2),
    ("Dreamcast", "Flycast needs GLES 3.0", 1),
    ("GameCube / Wii", "no emulator for this GPU", 0),
]

SCALE = {
    5: ("Full speed", "#2e7d32"),
    4: ("Full speed for most games", "#66a33a"),
    3: ("Playable, lighter games", "#c0a000"),
    2: ("Slow, a few games playable", "#e07b1f"),
    1: ("Not worth it", "#c62828"),
    0: ("Not possible", "#7a7a7a"),
}

W = 1080
LEFT = 250          # system names
BAR_X = LEFT + 10
BAR_MAX = 300       # width of a 5
ROW = 30
TOP = 70
FONT = "font-family=\"DejaVu Sans, Helvetica, Arial, sans-serif\""


def main():
    rows = len(RATINGS)
    legend_y = TOP + rows * ROW + 30
    h = legend_y + 3 * 24 + 40
    out = []
    add = out.append
    add(f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{h}" viewBox="0 0 {W} {h}" {FONT}>')
    # Solid background so it reads in GitHub's dark theme too.
    add(f'<rect width="{W}" height="{h}" fill="#ffffff"/>')
    add(f'<text x="20" y="32" font-size="20" font-weight="bold" fill="#111">Expected emulator performance on the OUYA (Tegra 3, GLES 2.0)</text>')
    add(f'<text x="20" y="54" font-size="13" fill="#555">Expectations, not measurements. Bars show how much of a system\'s library should play well.</text>')
    for i, (system, emu, r) in enumerate(RATINGS):
        y = TOP + i * ROW
        label, color = SCALE[r]
        if i % 2 == 0:
            add(f'<rect x="10" y="{y - 4}" width="{W - 20}" height="{ROW}" fill="#f4f4f4"/>')
        add(f'<text x="{LEFT}" y="{y + 16}" font-size="14" text-anchor="end" fill="#111">{escape(system)}</text>')
        # Faint track for the full scale, then the bar.
        add(f'<rect x="{BAR_X}" y="{y + 3}" width="{BAR_MAX}" height="16" rx="3" fill="#e2e2e2"/>')
        bw = max(BAR_MAX * r / 5, 0)
        if bw:
            add(f'<rect x="{BAR_X}" y="{y + 3}" width="{bw:.0f}" height="16" rx="3" fill="{color}"/>')
        add(f'<text x="{BAR_X + BAR_MAX + 12}" y="{y + 16}" font-size="13" fill="#111">{escape(label)}</text>')
        add(f'<text x="{BAR_X + BAR_MAX + 215}" y="{y + 16}" font-size="12" fill="#666">{escape(emu)}</text>')
    add(f'<text x="20" y="{legend_y}" font-size="13" font-weight="bold" fill="#111">Scale</text>')
    for j, r in enumerate(sorted(SCALE, reverse=True)):
        label, color = SCALE[r]
        x = 20 + (j % 3) * 290
        y = legend_y + 12 + (j // 3) * 24
        add(f'<rect x="{x}" y="{y}" width="14" height="14" rx="2" fill="{color}"/>')
        add(f'<text x="{x + 20}" y="{y + 12}" font-size="13" fill="#111">{escape(label)}</text>')
    add('</svg>')
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'emulator-performance.svg')
    with open(path, 'w') as f:
        f.write('\n'.join(out) + '\n')
    print(path)


if __name__ == '__main__':
    main()
