#!/usr/bin/env python3
"""Generate seamless PBR texture sets and synthesized sound for Liminal Stacks.

No external art or audio is used, so the repository stays self-contained.
Run: python3 tools/generate_assets.py --out assets --size 512
"""
import argparse
import math
import os
import wave
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

TAU = math.tau


def periodic_noise(res, cells, rng):
    """Tileable value noise in [0,1]."""
    grid = rng.random((cells, cells)).astype(np.float32)
    coords = np.linspace(0.0, cells, res, endpoint=False)
    xi = np.floor(coords).astype(np.int32)
    xf = coords - xi
    xi = xi % cells
    xin = (xi + 1) % cells
    u = xf * xf * (3.0 - 2.0 * xf)
    out = np.empty((res, res), np.float32)
    for y in range(res):
        y0 = y % cells
        y1 = (y + 1) % cells
        v = u[y]
        v = v * v * (3.0 - 2.0 * v)
        top = grid[y0, xi] * (1.0 - u) + grid[y0, xin] * u
        bot = grid[y1, xi] * (1.0 - u) + grid[y1, xin] * u
        out[y] = top * (1.0 - v) + bot * v
    return out


def fbm(res, cells, rng, octaves=5, roughness=0.55):
    total = np.zeros((res, res), np.float32)
    amp = 1.0
    norm = 0.0
    for o in range(octaves):
        total += periodic_noise(res, cells * (2 ** o), rng) * amp
        norm += amp
        amp *= roughness
    return total / norm


def normal_from_height(h, strength=1.0):
    dx = (np.roll(h, -1, axis=1) - np.roll(h, 1, axis=1)) * strength
    dy = (np.roll(h, -1, axis=0) - np.roll(h, 1, axis=0)) * strength
    n = np.dstack((-dx, -dy, np.ones_like(h)))
    n /= np.maximum(np.linalg.norm(n, axis=2, keepdims=True), 1e-6)
    return ((n * 0.5 + 0.5) * 255.0).clip(0, 255).astype(np.uint8)


def gray(a):
    return (np.clip(a, 0, 1) * 255).astype(np.uint8)


def rgb(a):
    return (np.clip(a, 0, 1) * 255).astype(np.uint8)


def save_set(root, mid, albedo, height, rough, ao=None, normal_strength=1.0):
    d = Path(root) / mid
    d.mkdir(parents=True, exist_ok=True)
    Image.fromarray(albedo, "RGB").save(d / "albedo.png", optimize=True)
    Image.fromarray(normal_from_height(height, normal_strength), "RGB").save(d / "normal.png", optimize=True)
    def as_rgb(a):
        arr = gray(a) if a.ndim == 2 else rgb(a)
        if arr.ndim == 2:
            arr = np.repeat(arr[:, :, None], 3, axis=2)
        return Image.fromarray(arr, "RGB")
    as_rgb(rough).save(d / "roughness.png", optimize=True)
    if ao is None:
        ao = np.clip(0.72 + height * 0.28, 0, 1)
    as_rgb(ao).save(d / "ao.png", optimize=True)


def tint(base, variation):
    return np.clip(base[None, None, :] * (1.0 + variation[:, :, None]), 0, 1)


def make_textures(root, size, seed):
    rng = np.random.default_rng(seed)
    S = size
    yy, xx = np.mgrid[0:S, 0:S].astype(np.float32)
    un = xx / S
    vn = yy / S

    # --- Carpet -------------------------------------------------------------
    for mid, base in (("carpet", np.array([0.30, 0.325, 0.275])), ("carpet_red", np.array([0.285, 0.175, 0.145]))):
        broad = fbm(S, 5, rng, 5)
        stain = fbm(S, 3, rng, 3)
        weave = (np.sin(xx * TAU * 96 / S) * np.sin(yy * TAU * 96 / S)) * 0.5 + 0.5
        fine = periodic_noise(S, S // 2, rng)
        var = (broad - 0.5) * 0.34 + (stain - 0.5) * 0.18 + (weave - 0.5) * 0.055 + (fine - 0.5) * 0.05
        alb = tint(base, var)
        alb *= np.where((stain < 0.32)[:, :, None], 0.78, 1.0)
        h = broad * 0.35 + weave * 0.35 + fine * 0.3
        rough = np.clip(0.9 + (broad - 0.5) * 0.1, 0.78, 1.0)
        save_set(root, mid, rgb(alb), h, rough, normal_strength=0.5)

    # --- Wall plaster / old wallpaper --------------------------------------
    for mid, base in (("plaster", np.array([0.47, 0.49, 0.445])), ("plaster_old", np.array([0.51, 0.465, 0.395]))):
        broad = fbm(S, 4, rng, 5)
        grime = fbm(S, 7, rng, 4)
        stripe = (np.sin(xx * TAU * 12 / S) * 0.5 + 0.5) ** 6
        damp = np.clip((vn - 0.55) * 1.8, 0, 1) * np.clip(0.6 - grime, 0, 0.6)
        var = (broad - 0.5) * 0.24 + stripe * 0.045 - grime * 0.09 - damp * 0.28
        alb = tint(base, var)
        h = broad * 0.4 + stripe * 0.2 + grime * 0.4 - damp * 0.2
        rough = np.clip(0.87 + grime * 0.1 - stripe * 0.05, 0.72, 1.0)
        save_set(root, mid, rgb(alb), h, rough, normal_strength=0.7)

    # --- Board-formed concrete ---------------------------------------------
    for mid, base in (("concrete", np.array([0.44, 0.45, 0.425])), ("concrete_floor", np.array([0.35, 0.36, 0.34]))):
        broad = fbm(S, 4, rng, 5)
        pores = periodic_noise(S, S // 3, rng)
        aggregate = periodic_noise(S, S // 2, rng)
        var = (broad - 0.5) * 0.28 + (pores - 0.5) * 0.13 + (aggregate - 0.5) * 0.09
        alb = tint(base, var)
        # Formwork seams and tie holes.
        seam = ((xx % (S // 2)) < 2) | ((yy % (S // 2)) < 2)
        alb *= np.where(seam[:, :, None], 0.82, 1.0)
        h = broad * 0.45 + pores * 0.35 + aggregate * 0.2 - seam * 0.25
        for cx in (S // 4, S * 3 // 4):
            for cy in (S // 4, S * 3 // 4):
                d = np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2)
                hole = np.clip(1.0 - d / (S * 0.022), 0, 1)
                h -= hole * 0.5
                alb *= 1.0 - hole[:, :, None] * 0.45
        rough = np.clip(0.9 + (pores - 0.5) * 0.15, 0.72, 1.0)
        save_set(root, mid, rgb(alb), h, rough, normal_strength=0.9)

    # --- Acoustic ceiling tile ---------------------------------------------
    broad = fbm(S, 5, rng, 4)
    pin = np.zeros((S, S), np.float32)
    for y in range(6, S, 11):
        for x in range(6, S, 11):
            jx = min(S - 1, x + int(rng.integers(-2, 3)))
            jy = min(S - 1, y + int(rng.integers(-2, 3)))
            pin[jy, jx] = 1.0
    border = ((xx < 5) | (yy < 5) | (xx > S - 6) | (yy > S - 6)).astype(np.float32)
    base = np.array([0.63, 0.625, 0.565])
    var = (broad - 0.5) * 0.16 - pin * 0.18 - border * 0.12
    alb = tint(base, var)
    h = broad * 0.5 - pin * 0.55 - border * 0.3
    save_set(root, "ceiling_tile", rgb(alb), h, np.clip(0.94 + broad * 0.05, 0, 1), normal_strength=0.5)

    # --- Dark library wood --------------------------------------------------
    warp = fbm(S, 6, rng, 4)
    grain = np.sin((vn * 22.0 + warp * 1.8) * TAU) * 0.5 + 0.5
    fine_grain = np.sin((vn * 180.0 + warp * 3.0) * TAU) * 0.5 + 0.5
    plank = ((xx % (S // 4)) < 3).astype(np.float32)
    base = np.array([0.19, 0.125, 0.078])
    var = (grain - 0.5) * 0.2 + (fine_grain - 0.5) * 0.06 + (warp - 0.5) * 0.16 - plank * 0.22
    alb = tint(base, var)
    h = grain * 0.35 + fine_grain * 0.15 + warp * 0.35 - plank * 0.35
    save_set(root, "dark_wood", rgb(alb), h, np.clip(0.58 + warp * 0.2 + plank * 0.1, 0.35, 0.9), normal_strength=0.55)

    # --- Painted / rusted metal --------------------------------------------
    brush = periodic_noise(S, S // 2, rng)
    broad = fbm(S, 5, rng, 4)
    scratch = periodic_noise(S, S, rng)
    base = np.array([0.245, 0.29, 0.27])
    var = (broad - 0.5) * 0.22 + (brush - 0.5) * 0.07 + np.where(scratch > 0.93, 0.18, 0.0)
    alb = tint(base, var)
    h = broad * 0.3 + brush * 0.15 + np.where(scratch > 0.93, -0.2, 0.0)
    save_set(root, "painted_metal", rgb(alb), h, np.clip(0.46 + broad * 0.18, 0.28, 0.8), normal_strength=0.5)

    rust = fbm(S, 7, rng, 5)
    pitting = periodic_noise(S, S // 2, rng)
    rust_mask = np.clip((rust - 0.42) * 2.4, 0, 1)
    metal_col = np.array([0.22, 0.24, 0.23])
    rust_col = np.array([0.32, 0.12, 0.045])
    alb = metal_col[None, None, :] * (1 - rust_mask[:, :, None]) + rust_col[None, None, :] * rust_mask[:, :, None]
    alb *= 1.0 + (pitting[:, :, None] - 0.5) * 0.25
    h = rust * 0.55 + pitting * 0.45
    save_set(root, "rust_metal", rgb(alb), h, np.clip(0.62 + rust * 0.35, 0.4, 1.0), normal_strength=0.85)

    # --- Book cloth / paper -------------------------------------------------
    cloth = periodic_noise(S, S // 2, rng)
    broad = fbm(S, 6, rng, 4)
    bands = ((vn * 6) % 1.0)
    emboss = ((bands < 0.055) | (bands > 0.94)).astype(np.float32)
    border = ((un < 0.05) | (un > 0.95) | (vn < 0.04) | (vn > 0.96)).astype(np.float32)
    base = np.array([0.62, 0.58, 0.49])
    var = (cloth - 0.5) * 0.12 + (broad - 0.5) * 0.1 + emboss * 0.1 + border * 0.08
    alb = tint(base, var)
    h = cloth * 0.35 + broad * 0.3 + emboss * 0.25 + border * 0.2
    save_set(root, "book_spines", rgb(alb), h, np.clip(0.82 + cloth * 0.12, 0, 1), normal_strength=0.4)

    fibers = periodic_noise(S, S // 2, rng)
    broad = fbm(S, 4, rng, 4)
    base = np.array([0.72, 0.7, 0.62])
    var = (fibers - 0.5) * 0.09 + (broad - 0.5) * 0.08
    alb = tint(base, var)
    save_set(root, "paper", rgb(alb), fibers * 0.4 + broad * 0.3, np.clip(0.9 + broad * 0.08, 0, 1), normal_strength=0.25)

    # --- Ceramic tile -------------------------------------------------------
    grout = ((xx % (S // 4)) < 5) | ((yy % (S // 4)) < 5)
    broad = fbm(S, 6, rng, 4)
    base = np.array([0.24, 0.32, 0.32])
    var = (broad - 0.5) * 0.2
    alb = tint(base, var)
    alb *= np.where(grout[:, :, None], 0.38, 1.0)
    h = broad * 0.3 - grout * 0.5
    save_set(root, "ceramic_tile", rgb(alb), h, np.where(grout, 0.85, 0.3), normal_strength=0.45)

    # --- Water normal -------------------------------------------------------
    w1 = fbm(S, 8, rng, 4)
    w2 = fbm(S, 22, rng, 3)
    wh = w1 * 0.65 + w2 * 0.35
    d = Path(root) / "water"
    d.mkdir(parents=True, exist_ok=True)
    Image.fromarray(normal_from_height(wh, 1.3), "RGB").save(d / "normal.png", optimize=True)

    # --- Light panel --------------------------------------------------------
    d = Path(root) / "light_panel"
    d.mkdir(parents=True, exist_ok=True)
    Image.fromarray(np.full((S, S, 3), 232, np.uint8), "RGB").save(d / "albedo.png")

    # --- Grime card (RGBA) --------------------------------------------------
    d = Path(root) / "grime"
    d.mkdir(parents=True, exist_ok=True)
    n = fbm(S, 5, rng, 5)
    edge = np.clip(np.minimum.reduce([un, 1 - un, vn, 1 - vn]) * 5.0, 0, 1)
    alpha = np.clip((0.35 + n * 0.65) * edge, 0, 1)
    rgba = np.dstack((np.full((S, S), 0.12), np.full((S, S), 0.13), np.full((S, S), 0.105), alpha))
    Image.fromarray(rgb(rgba), "RGBA").save(d / "albedo.png", optimize=True)

    # --- Icon ---------------------------------------------------------------
    icon = np.zeros((256, 256, 3), np.uint8)
    icon[:, :] = (16, 20, 20)
    for i in range(7):
        x0 = 24 + i * 18
        shade = 40 + i * 12
        icon[30:226, x0:x0 + 10] = (shade, shade + 8, shade + 6)
    icon[112:140, 80:176] = (130, 138, 124)
    icon_img = Image.fromarray(icon, "RGB")
    icon_img.save(Path(root) / "icon.png")
    icon_img.save(Path(root) / "icon.ico", sizes=[(16, 16), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])


# ------------------------------- AUDIO -------------------------------------

def colored_noise(n, rng, kind="white"):
    white = rng.standard_normal(n)
    if kind == "white":
        return white
    spec = np.fft.rfft(white)
    freqs = np.fft.rfftfreq(n, 1.0)
    if kind == "brown":
        spec *= 1.0 / np.maximum(freqs, 0.002)
    elif kind == "pink":
        spec *= 1.0 / np.sqrt(np.maximum(freqs, 0.002))
    elif kind == "low":
        spec *= np.exp(-((freqs / 0.03) ** 2))
    elif kind == "air":
        spec *= np.exp(-((freqs - 0.12) / 0.09) ** 2)
    out = np.fft.irfft(spec, n)
    return out / (np.max(np.abs(out)) + 1e-9)


def lowpass(x, cutoff):
    spec = np.fft.rfft(x)
    f = np.fft.rfftfreq(len(x))
    spec *= np.exp(-((f / cutoff) ** 4))
    return np.fft.irfft(spec, len(x))


def bandpass(x, lo, hi):
    spec = np.fft.rfft(x)
    f = np.fft.rfftfreq(len(x))
    spec *= np.exp(-((f / hi) ** 4)) * (1.0 - np.exp(-((f / lo) ** 4)))
    return np.fft.irfft(spec, len(x))


def envelope(n, points):
    return np.interp(np.linspace(0, 1, n), [p[0] for p in points], [p[1] for p in points])


def norm(x, peak=0.9):
    m = np.max(np.abs(x))
    return x * (peak / m) if m > 1e-8 else x


def loopify(x, fade_s=2.0, sr=48000):
    fade = int(fade_s * sr)
    n = len(x) - fade
    out = x[:n].copy()
    t = np.linspace(0, 1, fade)
    out[:fade] = x[:fade] * np.sqrt(t) + x[n:n + fade] * np.sqrt(1 - t)
    return out


def save_wav(path, data, sr=48000):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    data = np.clip(data, -1, 1)
    pcm = (data * 32767).astype("<i2")
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(sr)
        w.writeframes(pcm.tobytes())


def make_audio(root, seed):
    rng = np.random.default_rng(seed + 991)
    sr = 48000
    dur = 20.0
    n = int(sr * (dur + 2.0))
    t = np.arange(n) / sr

    def hum(base, color, air=0.0):
        sig = np.sin(TAU * base * t) * 0.32 + np.sin(TAU * base * 2 * t) * 0.16 + np.sin(TAU * base * 3 * t) * 0.07
        sig += colored_noise(n, rng, color) * 0.24
        if air:
            sig += bandpass(colored_noise(n, rng, "white"), 0.015, 0.12) * air
        sig *= 0.85 + 0.15 * np.sin(TAU * 0.07 * t + 1.0)
        return norm(loopify(sig, 2.0, sr), 0.62)

    save_wav(Path(root) / "amb_amber.wav", hum(60.0, "brown", 0.05))
    save_wav(Path(root) / "amb_warm.wav", hum(50.0, "pink", 0.035))
    save_wav(Path(root) / "amb_cold.wav", hum(60.0, "low", 0.11))
    void = colored_noise(n, rng, "brown") * 0.5 + np.sin(TAU * 32 * t) * 0.12
    void += bandpass(colored_noise(n, rng, "air"), 0.008, 0.08) * (0.4 + 0.3 * np.sin(TAU * 0.05 * t))
    save_wav(Path(root) / "amb_void.wav", norm(loopify(void, 2.0, sr), 0.58))

    def one(name, data, peak=0.85):
        save_wav(Path(root) / (name + ".wav"), norm(data, peak))

    # Footsteps: four variations per surface.
    for i in range(4):
        nn = int(sr * 0.24)
        tt = np.arange(nn) / sr
        env = np.exp(-tt * 30)
        carpet = lowpass(colored_noise(nn, rng, "pink"), 0.09) * env + np.sin(TAU * (80 + i * 4) * tt) * np.exp(-tt * 24) * 0.4
        one(f"step_carpet_{i}", carpet, 0.62)
        concrete = bandpass(colored_noise(nn, rng, "white"), 0.01, 0.22) * np.exp(-tt * 36) + np.sin(TAU * (145 + i * 7) * tt) * np.exp(-tt * 28) * 0.34
        one(f"step_concrete_{i}", concrete, 0.72)
        water = bandpass(colored_noise(nn, rng, "white"), 0.04, 0.4) * np.exp(-tt * 12) + np.sin(TAU * 420 * tt) * np.exp(-tt * 18) * 0.1
        one(f"step_water_{i}", water, 0.68)
        wet = bandpass(colored_noise(nn, rng, "pink"), 0.015, 0.2) * np.exp(-tt * 15) + lowpass(colored_noise(nn, rng, "brown"), 0.05) * np.exp(-tt * 20) * 0.4
        one(f"step_wet_{i}", wet, 0.65)

    nn = int(sr * 0.5)
    tt = np.arange(nn) / sr
    cloth = bandpass(colored_noise(nn, rng, "pink"), 0.01, 0.18) * envelope(nn, [(0, 0.8), (0.2, 0.4), (1, 0)])
    one("jump_cloth", cloth, 0.55)
    one("vault_anticipation", cloth * envelope(nn, [(0, 0.2), (0.3, 1), (1, 0)]), 0.4)
    one("cloth_turn", bandpass(colored_noise(nn, rng, "pink"), 0.012, 0.16) * envelope(nn, [(0, 0), (0.25, 0.7), (1, 0)]), 0.4)
    slide_n = int(sr * 0.75)
    slide_t = np.arange(slide_n) / sr
    one("slide_cloth", bandpass(colored_noise(slide_n, rng, "pink"), 0.008, 0.13) * envelope(slide_n, [(0, 0.1), (0.2, 0.9), (0.7, 0.5), (1, 0)]), 0.6)
    vault = bandpass(colored_noise(nn, rng, "pink"), 0.01, 0.2) * envelope(nn, [(0, 0), (0.18, 1), (0.5, 0.3), (1, 0)]) + np.sin(TAU * 95 * tt) * np.exp(-tt * 16) * 0.3
    one("vault", vault, 0.72)
    one("mantle", vault * 0.8 + np.sin(TAU * 70 * tt) * np.exp(-tt * 12) * 0.25, 0.7)
    push = bandpass(colored_noise(nn, rng, "white"), 0.01, 0.25) * np.exp(-tt * 12) + np.sin(TAU * 60 * tt) * np.exp(-tt * 10) * 0.5
    one("push_off", push, 0.78)
    kick = bandpass(colored_noise(int(sr * 0.3), rng, "white"), 0.02, 0.3) * np.exp(-np.arange(int(sr * 0.3)) / sr * 20) + np.sin(TAU * 90 * np.arange(int(sr * 0.3)) / sr) * np.exp(-np.arange(int(sr * 0.3)) / sr * 18) * 0.35
    one("wall_kick", kick, 0.75)
    one("wallrun_start", bandpass(colored_noise(nn, rng, "pink"), 0.01, 0.16) * envelope(nn, [(0, 0), (0.1, 0.8), (1, 0)]), 0.5)
    for name, peak in (("land_soft", 0.65), ("land_hard", 0.9)):
        ln = int(sr * 0.5)
        lt = np.arange(ln) / sr
        land = lowpass(colored_noise(ln, rng, "brown"), 0.06) * np.exp(-lt * 14) + bandpass(colored_noise(ln, rng, "white"), 0.01, 0.2) * np.exp(-lt * 25) * 0.5
        one(name, land, peak)

    # Library / presence one-shots.
    bn = int(sr * 0.8)
    bt = np.arange(bn) / sr
    book = lowpass(colored_noise(bn, rng, "brown"), 0.05) * np.exp(-bt * 18) + bandpass(colored_noise(bn, rng, "pink"), 0.02, 0.2) * np.exp(-bt * 30) * 0.5
    book += bandpass(colored_noise(bn, rng, "white"), 0.08, 0.3) * np.exp(-bt * 22) * 0.25 * np.sin(bt * 90)
    one("book_drop", book, 0.85)
    buzz_n = int(sr * 1.0)
    buzz_t = np.arange(buzz_n) / sr
    buzz = (np.sin(TAU * 120 * buzz_t) * 0.4 + np.sin(TAU * 240 * buzz_t) * 0.2 + colored_noise(buzz_n, rng, "white") * 0.08) * envelope(buzz_n, [(0, 0), (0.03, 1), (0.75, 1), (1, 0)])
    one("light_buzz", buzz, 0.45)
    fail_n = int(sr * 0.8)
    fail_t = np.arange(fail_n) / sr
    fail = (np.sin(TAU * 120 * fail_t) * 0.35 + colored_noise(fail_n, rng, "white") * 0.3) * envelope(fail_n, [(0, 1), (0.12, 1), (0.13, 0.05), (0.16, 0.7), (0.17, 0), (1, 0)])
    one("light_fail", fail, 0.6)
    wh_n = int(sr * 1.5)
    wh_t = np.arange(wh_n) / sr
    syllables = envelope(wh_n, [(0, 0), (0.08, 0.8), (0.2, 0.25), (0.32, 0.9), (0.45, 0.2), (0.6, 0.75), (0.75, 0.15), (1, 0)])
    whisper = bandpass(colored_noise(wh_n, rng, "white"), 0.03, 0.32) * syllables
    whisper += bandpass(colored_noise(wh_n, rng, "pink"), 0.015, 0.09) * syllables * 0.4
    one("whisper", whisper, 0.72)
    br_n = int(sr * 1.8)
    breath = bandpass(colored_noise(br_n, rng, "pink"), 0.006, 0.08) * envelope(br_n, [(0, 0), (0.25, 0.55), (0.45, 0.2), (0.65, 0.8), (1, 0)])
    one("breath_presence", breath, 0.55)
    boom_n = int(sr * 3.0)
    boom_t = np.arange(boom_n) / sr
    boom = np.sin(TAU * (46 - 12 * boom_t / 3.0) * boom_t) * np.exp(-boom_t * 1.7) + lowpass(colored_noise(boom_n, rng, "brown"), 0.025) * np.exp(-boom_t * 2.5) * 0.7
    one("deep_boom", boom, 0.95)
    water_boom = boom * 0.7 + bandpass(colored_noise(boom_n, rng, "white"), 0.01, 0.12) * np.exp(-boom_t * 2.0) * 0.4
    one("water_boom", water_boom, 0.9)
    groan_n = int(sr * 2.8)
    groan_t = np.arange(groan_n) / sr
    groan = np.sin(TAU * (110 + 35 * np.sin(groan_t * 1.7)) * groan_t) * 0.22 + np.sin(TAU * (173 + 41 * np.sin(groan_t * 1.1)) * groan_t) * 0.14
    groan += bandpass(colored_noise(groan_n, rng, "brown"), 0.005, 0.05) * 0.5
    groan *= envelope(groan_n, [(0, 0), (0.2, 1), (0.7, 0.8), (1, 0)])
    one("metal_groan", groan, 0.72)
    air_n = int(sr * 2.4)
    deep_air = lowpass(colored_noise(air_n, rng, "brown"), 0.03) * envelope(air_n, [(0, 0), (0.35, 0.9), (1, 0)])
    one("deep_air", deep_air, 0.7)
    for i in range(3):
        cr_n = int(sr * (0.7 + i * 0.15))
        cr_t = np.arange(cr_n) / sr
        creak = np.sin(TAU * (170 - 60 * cr_t / cr_t[-1] + 15 * np.sin(cr_t * 17)) * cr_t) * envelope(cr_n, [(0, 0), (0.15, 0.7), (0.6, 0.4), (1, 0)])
        creak += bandpass(colored_noise(cr_n, rng, "brown"), 0.005, 0.04) * 0.3
        one(f"wood_creak_{i}", creak, 0.5)
        tick_n = int(sr * 0.45)
        tick_t = np.arange(tick_n) / sr
        tick = np.sin(TAU * (1600 + i * 340) * tick_t) * np.exp(-tick_t * 16) + colored_noise(tick_n, rng, "white") * np.exp(-tick_t * 50) * 0.2
        one(f"metal_tick_{i}", tick, 0.48)
    for i in range(4):
        dr_n = int(sr * 0.5)
        dr_t = np.arange(dr_n) / sr
        freq = 1100 + i * 180
        drip = np.sin(TAU * (freq * np.exp(-dr_t * 5)) * dr_t) * np.exp(-dr_t * 14)
        drip += bandpass(colored_noise(dr_n, rng, "white"), 0.08, 0.4) * np.exp(-dr_t * 30) * 0.25
        one(f"drip_{i}", drip, 0.5)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default="assets")
    ap.add_argument("--size", type=int, default=512)
    ap.add_argument("--seed", type=int, default=1337)
    ap.add_argument("--textures-only", action="store_true")
    ap.add_argument("--audio-only", action="store_true")
    args = ap.parse_args()
    if not args.audio_only:
        make_textures(Path(args.out) / "textures", args.size, args.seed)
        print("textures written")
    if not args.textures_only:
        make_audio(Path(args.out) / "audio", args.seed)
        print("audio written")


if __name__ == "__main__":
    main()