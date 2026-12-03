"""
Elf v Beavers - the game's own snow look: tileable colour / normal / roughness maps.

Run (plain python3 with numpy + Pillow, no Blender needed):
  python3 art/snow/build_snow.py
  asphalt sync            # from the repo root

Writes export/:
  Snow_Color.png / Snow_Normal.png / Snow_Rough.png
      plain powder snow, one tile = SNOW_STUDS. Overrides Enum.Material.Snow in the game
      (terrain drifts and any Snow part).
  SnowChecker_Color.png / SnowChecker_Normal.png / SnowChecker_Rough.png
      the same snow with the old ground checker pressed into it (bright and shaded
      8-stud squares), one tile = CHECKER_STUDS. Used only on the Baseplate.

Everything is built from periodic noise (random-phase FFT), so the tiles wrap with no seams.
src/server/Scenery.luau builds the MaterialVariants from the uploaded ids.
"""
import os
import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
EXPORT = os.path.join(HERE, "export")

PX = 1024
SNOW_STUDS = 32        # plain snow tile
CHECKER_STUDS = 32     # checker tile: 2 x 2 periods of 16 studs = 8-stud squares, like the old ground
SQUARE_STUDS = 8

# palette: sunlit snow, the cool blue-grey it falls to in dimples, and the shaded checker squares
SNOW_HI = np.array([250, 252, 255]) / 255
SNOW_LO = np.array([214, 225, 239]) / 255
SHADE = np.array([0.86, 0.89, 0.94])   # multiplier for the "dark" checker squares (cool, not grey)


def periodic_noise(n, beta, seed, lo_cut=0):
    """Tileable fractal noise: random phases with a 1/f^beta amplitude spectrum."""
    rng = np.random.default_rng(seed)
    fx = np.fft.fftfreq(n)[:, None] * n
    fy = np.fft.fftfreq(n)[None, :] * n
    f = np.sqrt(fx ** 2 + fy ** 2)
    f[0, 0] = 1
    amp = 1 / f ** beta
    amp[f < lo_cut] = 0
    amp[0, 0] = 0
    spec = amp * np.exp(2j * np.pi * rng.random((n, n)))
    h = np.real(np.fft.ifft2(spec))
    h -= h.min()
    return h / h.max()


def height_field(studs, seed):
    """Soft wind-rippled powder: broad drifts + elongated ripples + fine grain."""
    per_stud = PX / studs
    broad = periodic_noise(PX, 2.2, seed)                       # gentle undulation
    # ripples: noise stretched along one axis (sum of shifted rows gives streaks)
    rip = periodic_noise(PX, 1.6, seed + 1, lo_cut=studs / 6)
    rip = (rip + np.roll(rip, int(per_stud * 0.6), axis=1) + np.roll(rip, -int(per_stud * 0.6), axis=1)) / 3
    grain = periodic_noise(PX, 0.9, seed + 2, lo_cut=studs * 2)
    h = 0.60 * broad + 0.30 * rip + 0.10 * grain
    h -= h.min()
    return h / h.max()


def normals(h, strength):
    dx = (np.roll(h, -1, axis=1) - np.roll(h, 1, axis=1)) * strength
    dy = (np.roll(h, -1, axis=0) - np.roll(h, 1, axis=0)) * strength
    n = np.stack([-dx, dy, np.ones_like(h)], axis=-1)   # OpenGL (+Y) tangent space, as Roblox expects
    return n / np.linalg.norm(n, axis=-1, keepdims=True)


def sparkles(seed, density):
    rng = np.random.default_rng(seed)
    s = (rng.random((PX, PX)) < density).astype(float)
    # 2-px soft glints
    s = np.maximum(s, 0.5 * (np.roll(s, 1, 0) + np.roll(s, 1, 1)))
    return np.clip(s, 0, 1)


def build(name, studs, checker, seed):
    h = height_field(studs, seed)
    nrm = normals(h, strength=PX / studs * 0.45)
    light = np.array([-0.35, 0.45, 0.82])
    light /= np.linalg.norm(light)
    shade = np.clip(nrm @ light, 0, 1)
    t = np.clip((shade - 0.82) / 0.18, 0, 1) * 0.55 + h * 0.45      # 1 = sunlit crest, 0 = dimple
    col = SNOW_LO[None, None, :] * (1 - t[..., None]) + SNOW_HI[None, None, :] * t[..., None]

    if checker:
        yy, xx = np.mgrid[0:PX, 0:PX]
        sq = PX / studs * SQUARE_STUDS
        dark = ((xx // sq + yy // sq) % 2).astype(bool)
        # soften the square edges a little, so it reads as snow lying over a pattern
        k = np.zeros((PX, PX))
        k[dark] = 1
        for _ in range(3):
            k = (k + np.roll(k, 1, 0) + np.roll(k, -1, 0) + np.roll(k, 1, 1) + np.roll(k, -1, 1)) / 5
        mul = 1 - k[..., None] * (1 - SHADE[None, None, :])
        col = col * mul

    sp = sparkles(seed + 9, 0.0009)
    col = col * (1 - sp[..., None]) + sp[..., None]

    rough = 0.88 - 0.35 * sp      # glints are a bit glossier
    os.makedirs(EXPORT, exist_ok=True)
    Image.fromarray((np.clip(col, 0, 1) * 255).astype(np.uint8)).save(os.path.join(EXPORT, name + "_Color.png"))
    nimg = ((nrm * 0.5 + 0.5) * 255).astype(np.uint8)
    Image.fromarray(nimg).save(os.path.join(EXPORT, name + "_Normal.png"))
    Image.fromarray((np.clip(rough, 0, 1) * 255).astype(np.uint8)).save(os.path.join(EXPORT, name + "_Rough.png"))
    print(f"[snow] {name}: {studs} studs per tile")


if __name__ == "__main__":
    build("Snow", SNOW_STUDS, checker=False, seed=31)
    build("SnowChecker", CHECKER_STUDS, checker=True, seed=57)
