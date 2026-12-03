"""
Elf v Beavers - 2D UI art (Frost & Timber): coin, icons, ribbons, snow cap, wood grain, logo.

Each piece is an SVG drawn here and rendered to a transparent PNG with headless Chrome,
into art/ui/export/ (asphalt input "ui"). Nine-slice pieces list their SliceCenter in
SLICES below; src/client/UI/Theme.luau copies those numbers.

Run from the repo root:  python3 art/ui/build_ui.py
"""
import math, os, subprocess, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
EXPORT = os.path.join(HERE, "export")
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"

BARK = "#3a2215"
RED, RED2, RED_L = "#e2403a", "#9e2420", "#ff7a6e"
GREEN, GREEN2, GREEN_L = "#2e9e5b", "#1c6b3b", "#63d68d"
GOLD, GOLD2, GOLD_L = "#ffc93c", "#c98a0b", "#ffe27a"
PLANK, PLANK2 = "#b9783f", "#d9995a"

# nine-slice centres (left, top, right, bottom) in image pixels
SLICES = {
    "Ribbon": (190, 40, 610, 150),
    "SnowCap": (160, 0, 440, 96),
}


def render(name, w, h, svg, fonts=False):
    head = ""
    if fonts:
        head = ('<link href="https://fonts.googleapis.com/css2?family=Fredoka:wght@700&display=block" rel="stylesheet">')
    html = (f"<!DOCTYPE html><html><head><meta charset='utf-8'>{head}"
            "<style>html,body{margin:0;padding:0;background:transparent;overflow:hidden}svg{display:block}</style>"
            f"</head><body><svg xmlns='http://www.w3.org/2000/svg' width='{w}' height='{h}' viewBox='0 0 {w} {h}'>{svg}</svg></body></html>")
    with tempfile.NamedTemporaryFile("w", suffix=".html", delete=False) as f:
        f.write(html)
        src = f.name
    out = os.path.join(EXPORT, name + ".png")
    subprocess.run([CHROME, "--headless=new", "--disable-gpu", "--hide-scrollbars",
                    "--default-background-color=00000000", f"--window-size={w},{h}",
                    "--virtual-time-budget=4000", f"--screenshot={out}", "file://" + src],
                   check=True, capture_output=True)
    os.unlink(src)
    print("[ui]", name, f"{w}x{h}")


def coin():
    flake = "".join(
        f"<g transform='rotate({a} 128 122)'><path d='M128 122V66M128 84l-14-14M128 84l14-14'/></g>"
        for a in range(0, 360, 60))
    return f"""
    <defs><radialGradient id='g' cx='.38' cy='.3' r='.8'><stop offset='0' stop-color='#fff1a8'/><stop offset='.45' stop-color='{GOLD}'/><stop offset='1' stop-color='#f3a51c'/></radialGradient></defs>
    <circle cx='128' cy='136' r='114' fill='{BARK}'/>
    <circle cx='128' cy='132' r='102' fill='{GOLD2}'/>
    <circle cx='128' cy='122' r='96' fill='url(#g)'/>
    <circle cx='128' cy='122' r='70' fill='none' stroke='#f0a91a' stroke-width='9'/>
    <g stroke='{GOLD2}' stroke-width='13' stroke-linecap='round' fill='none'>{flake}</g>
    <path d='M52 96a82 82 0 0 1 46-50' stroke='#fff' stroke-width='16' fill='none' stroke-linecap='round' opacity='.85'/>
    <circle cx='112' cy='42' r='7' fill='#fff' opacity='.9'/>"""


def lock():
    return f"""
    <path d='M76 120V86a52 52 0 0 1 104 0v34' fill='none' stroke='{BARK}' stroke-width='40'/>
    <path d='M76 120V86a52 52 0 0 1 104 0v34' fill='none' stroke='#d8d2cc' stroke-width='18'/>
    <path d='M96 110V88a32 32 0 0 1 20-30' fill='none' stroke='#fff' stroke-width='7' stroke-linecap='round' opacity='.7'/>
    <rect x='40' y='112' width='176' height='130' rx='28' fill='{BARK}'/>
    <rect x='50' y='120' width='156' height='112' rx='20' fill='{GOLD2}'/>
    <rect x='50' y='120' width='156' height='96' rx='20' fill='{GOLD}'/>
    <rect x='66' y='132' width='100' height='12' rx='6' fill='#fff' opacity='.55'/>
    <circle cx='128' cy='168' r='17' fill='{BARK}'/>
    <path d='M128 176v28' stroke='{BARK}' stroke-width='16' stroke-linecap='round'/>"""


def close_x():
    p = "M34 34L94 94M94 34L34 94"
    return f"""<path d='{p}' stroke='{BARK}' stroke-width='40' stroke-linecap='round' transform='translate(0 4)'/>
    <path d='{p}' stroke='{RED2}' stroke-width='34' stroke-linecap='round'/>
    <path d='{p}' stroke='#fff' stroke-width='20' stroke-linecap='round'/>"""


def check():
    p = "M28 70L54 96L102 34"
    return f"""<path d='{p}' stroke='{BARK}' stroke-width='38' fill='none' stroke-linecap='round' stroke-linejoin='round' transform='translate(0 4)'/>
    <path d='{p}' stroke='{GREEN2}' stroke-width='32' fill='none' stroke-linecap='round' stroke-linejoin='round'/>
    <path d='{p}' stroke='{GREEN_L}' stroke-width='18' fill='none' stroke-linecap='round' stroke-linejoin='round'/>"""


def arrow():
    body = "M128 18L226 150H170V236H86V150H30Z"
    return f"""
    <path d='{body}' fill='{BARK}' stroke='{BARK}' stroke-width='22' stroke-linejoin='round' transform='translate(0 8)'/>
    <path d='{body}' fill='{RED}' stroke='{BARK}' stroke-width='14' stroke-linejoin='round'/>
    <path d='M128 18L226 150H170V236H128Z' fill='{RED2}' opacity='.45'/>
    <path d='M128 40L72 116' stroke='#fff' stroke-width='14' stroke-linecap='round' opacity='.6'/>"""


def sack():
    return f"""
    <path d='M84 64q44-34 88 0l-16 22h-56z' fill='{GOLD2}' stroke='{BARK}' stroke-width='12' stroke-linejoin='round'/>
    <path d='M100 80h56q78 44 68 120q-8 40-96 40t-96-40q-10-76 68-120z' fill='{PLANK}' stroke='{BARK}' stroke-width='12' stroke-linejoin='round'/>
    <path d='M100 80h56q78 44 68 120q-8 40-96 40' fill='#8e5629' opacity='.45'/>
    <path d='M64 150q20-38 50-44' stroke='#fff' stroke-width='14' fill='none' stroke-linecap='round' opacity='.45'/>
    <path d='M94 86q34 16 68 0' stroke='{RED}' stroke-width='14' fill='none' stroke-linecap='round'/>
    <circle cx='182' cy='196' r='24' fill='{GREEN}' stroke='{BARK}' stroke-width='10'/>
    <circle cx='176' cy='188' r='6' fill='#fff' opacity='.7'/>"""


def crosshair():
    return f"""
    <circle cx='128' cy='128' r='84' fill='none' stroke='{BARK}' stroke-width='26'/>
    <circle cx='128' cy='128' r='84' fill='none' stroke='{GOLD}' stroke-width='12'/>
    <g stroke-linecap='round'>
     <path d='M128 20v54M128 182v54M20 128h54M182 128h54' stroke='{BARK}' stroke-width='26'/>
     <path d='M128 20v54M128 182v54M20 128h54M182 128h54' stroke='{GOLD}' stroke-width='12'/>
    </g>
    <circle cx='128' cy='128' r='12' fill='{GOLD}' stroke='{BARK}' stroke-width='7'/>"""


def rays():
    n = 16
    out = []
    for i in range(n):
        a0 = (i / n) * 2 * math.pi
        a1 = a0 + math.pi / n * 0.9
        out.append(f"M256 256L{256 + 300 * math.cos(a0):.1f} {256 + 300 * math.sin(a0):.1f}L{256 + 300 * math.cos(a1):.1f} {256 + 300 * math.sin(a1):.1f}Z")
    return f"""<defs><radialGradient id='f'><stop offset='.1' stop-color='#fff' stop-opacity='1'/><stop offset='1' stop-color='#fff' stop-opacity='0'/></radialGradient>
    <mask id='m'><rect width='512' height='512' fill='url(#f)'/></mask></defs>
    <path d='{"".join(out)}' fill='#fff' mask='url(#m)'/>"""


def sparkle():
    return """<path d='M64 4C70 50 78 58 124 64C78 70 70 78 64 124C58 78 50 70 4 64C50 58 58 50 64 4Z' fill='#fff'/>"""


def grain():
    # transparent tile: dark grain lines and light streaks, seamless both ways (512 x 128)
    paths = []
    rows = [(14, 4, 1, 3.5), (34, 6, 2, 2.5), (52, 3, 1, 4.5), (72, 5, 2, 3), (92, 4, 1, 4), (112, 6, 2, 2.5)]
    for y, amp, k, wdt in rows:
        pts = " ".join(f"{x},{y + amp * math.sin(2 * math.pi * k * x / 512 + y):.1f}" for x in range(0, 513, 8))
        paths.append(f"<polyline points='{pts}' fill='none' stroke='#5a2d0f' stroke-opacity='.32' stroke-width='{wdt}'/>")
    for y in (24, 62, 102):
        pts = " ".join(f"{x},{y + 3 * math.sin(2 * math.pi * x / 512 + y * 0.3):.1f}" for x in range(0, 513, 8))
        paths.append(f"<polyline points='{pts}' fill='none' stroke='#fff3dc' stroke-opacity='.16' stroke-width='5'/>")
    knots = "".join(
        f"<ellipse cx='{x}' cy='{y}' rx='{rx}' ry='{rx * .38:.1f}' fill='none' stroke='#5a2d0f' stroke-opacity='.35' stroke-width='3'/>"
        f"<ellipse cx='{x}' cy='{y}' rx='{rx * .45:.1f}' ry='{rx * .15:.1f}' fill='#5a2d0f' fill-opacity='.3'/>"
        for x, y, rx in ((150, 44, 20), (390, 96, 15)))
    return "".join(paths) + knots


def flakes():
    out = []
    for x, y, r, op in ((46, 52, 20, .55), (176, 34, 12, .45), (128, 140, 16, .5), (214, 196, 22, .5), (58, 206, 11, .4)):
        arms = "".join(f"<path transform='rotate({a} {x} {y})' d='M{x} {y - r}V{y + r}M{x - r * .3:.1f} {y - r * .7:.1f}L{x} {y - r * .45:.1f}L{x + r * .3:.1f} {y - r * .7:.1f}'/>" for a in (0, 60, 120))
        out.append(f"<g stroke='#a9cbe6' stroke-width='3.2' stroke-linecap='round' stroke-linejoin='round' fill='none' opacity='{op}'>{arms}</g>")
    return "".join(out)


def snowcap():
    # 600 x 100 lump of snow with a bark outline; drips at both ends
    top = ("M10 70 Q4 40 30 38 Q44 16 74 26 Q96 12 120 24 Q142 14 160 24 "
           "Q200 16 240 22 Q300 14 360 22 Q400 16 440 24 "
           "Q462 12 486 24 Q510 10 532 24 Q560 16 572 38 Q598 40 590 70 Z")
    drips = "M84 64 q8 22 0 28 q-10 -8 -4 -28Z M520 64 q8 16 2 22 q-10 -6 -6 -22Z"
    return f"""
    <path d='{top}' fill='{BARK}' transform='translate(0 6)'/>
    <path d='{top}' fill='#ffffff' stroke='{BARK}' stroke-width='7' stroke-linejoin='round'/>
    <path d='{drips}' fill='#ffffff' stroke='{BARK}' stroke-width='6' stroke-linejoin='round'/>
    <path d='M30 62 Q300 70 570 62' stroke='#d6e7f5' stroke-width='9' fill='none' stroke-linecap='round'/>
    <path d='M44 40 Q70 28 96 34 M260 28 Q300 22 340 28' stroke='#dceaf6' stroke-width='8' stroke-linecap='round' fill='none'/>"""


def ribbon(c, d, l):
    # 800 x 200: body 80..720, tails behind each end
    tail_l = "M120 70 L10 78 L54 122 L14 172 L120 166 Z"
    tail_r = "M680 70 L790 78 L746 122 L786 172 L680 166 Z"
    fold_l = "M80 150 L130 150 L130 172 Z"
    fold_r = "M720 150 L670 150 L670 172 Z"
    body = "M80 34 Q80 24 92 24 L708 24 Q720 24 720 34 L720 148 Q720 158 708 158 L92 158 Q80 158 80 148 Z"
    return f"""
    <defs><linearGradient id='b' x1='0' y1='0' x2='0' y2='1'><stop offset='0' stop-color='{l}'/><stop offset='.55' stop-color='{c}'/><stop offset='1' stop-color='{c}'/></linearGradient></defs>
    <g transform='translate(0 8)' fill='{BARK}'><path d='{tail_l}'/><path d='{tail_r}'/><path d='{body}'/></g>
    <path d='{tail_l}' fill='{d}' stroke='{BARK}' stroke-width='8' stroke-linejoin='round'/>
    <path d='{tail_r}' fill='{d}' stroke='{BARK}' stroke-width='8' stroke-linejoin='round'/>
    <path d='{fold_l}' fill='{BARK}'/><path d='{fold_r}' fill='{BARK}'/>
    <path d='{body}' fill='url(#b)' stroke='{BARK}' stroke-width='8' stroke-linejoin='round'/>
    <path d='M96 38 L704 38' stroke='#fff' stroke-width='9' stroke-linecap='round' opacity='.45'/>
    <path d='M84 140 L716 140 L716 148 Q716 154 708 154 L92 154 Q84 154 84 148Z' fill='{d}' opacity='.6'/>"""


def logo():
    def word(text, x, y, size, rot, top, bot, d, sw):
        return f"""<g transform='rotate({rot} {x} {y})' font-family='Fredoka' font-weight='700' font-size='{size}' text-anchor='middle'>
        <defs><linearGradient id='w{text}' x1='0' y1='0' x2='0' y2='1'><stop offset='.1' stop-color='{top}'/><stop offset='.9' stop-color='{bot}'/></linearGradient></defs>
        <text x='{x}' y='{y + 14}' fill='{BARK}' stroke='{BARK}' stroke-width='{sw + 6}' stroke-linejoin='round'>{text}</text>
        <text x='{x}' y='{y}' fill='{d}' stroke='{BARK}' stroke-width='{sw}' stroke-linejoin='round'>{text}</text>
        <text x='{x}' y='{y}' fill='url(#w{text})'>{text}</text></g>"""
    snow = "".join(
        f"<ellipse cx='{x}' cy='{y}' rx='{rx}' ry='{ry}' fill='#fff' stroke='{BARK}' stroke-width='6'/>"
        for x, y, rx, ry in ((214, 82, 38, 14), (350, 74, 30, 12), (470, 84, 26, 11), (884, 268, 34, 13), (1056, 262, 30, 12), (1200, 272, 26, 11)))
    vs = f"""<g transform='rotate(-8 640 300)'><circle cx='640' cy='308' r='74' fill='{BARK}'/><circle cx='640' cy='300' r='66' fill='{RED}' stroke='{BARK}' stroke-width='8'/>
    <path d='M590 268a58 58 0 0 1 60-28' stroke='#fff' stroke-width='10' fill='none' stroke-linecap='round' opacity='.5'/>
    <text x='640' y='330' font-family='Fredoka' font-weight='700' font-size='86' text-anchor='middle' fill='#fff' stroke='{RED2}' stroke-width='14' paint-order='stroke' stroke-linejoin='round'>vs</text></g>"""
    return (word("Elves", 350, 200, 190, -4, "#8ef0a8", GREEN, GREEN2, 30)
            + word("Beavers", 1080, 386, 190, 3, "#ffd39a", PLANK, "#7a4a2a", 30)
            + vs)


def main():
    os.makedirs(EXPORT, exist_ok=True)
    render("Coin", 256, 256, coin())
    render("Lock", 256, 256, lock())
    render("CloseX", 128, 128, close_x())
    render("Check", 128, 128, check())
    render("Arrow", 256, 256, arrow())
    render("Sack", 256, 256, sack())
    render("Crosshair", 256, 256, crosshair())
    render("Rays", 512, 512, rays())
    render("Sparkle", 128, 128, sparkle())
    render("Grain", 512, 128, grain())
    render("Flakes", 256, 256, flakes())
    render("SnowCap", 600, 100, snowcap())
    render("Ribbon_Red", 800, 200, ribbon(RED, RED2, RED_L))
    render("Ribbon_Green", 800, 200, ribbon(GREEN, GREEN2, GREEN_L))
    render("Ribbon_Gold", 800, 200, ribbon(GOLD, GOLD2, GOLD_L))
    render("Logo", 1440, 470, logo(), fonts=True)


main()
