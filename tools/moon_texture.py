# SPDX-License-Identifier: GPL-3.0-or-later
"""Bake public-domain NASA LRO/LOLA CGI Moon Kit maps into runtime WebP albedo
and spherical tangent-space normal maps for native/shaders/skydome.gdshader.

Source (Public Domain, NASA Scientific Visualization Studio #4720):
- lroc_color_poles_2k.tif (LROC WAC global color mosaic)
- ldem_16_uint.tif        (LOLA lunar digital elevation model)
"""
from pathlib import Path
import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter, sobel

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "local/cache/moon"
OUT = ROOT / "data/atmosphere"

def main():
    OUT.mkdir(parents=True, exist_ok=True)
    W, H = 1024, 512

    # 1. Albedo map (preserve real mare/highland contrast, remove any gamma crush).
    albedo_im = Image.open(SRC / "lroc_color_poles_2k.tif").convert("RGB").resize((W, H), Image.Resampling.LANCZOS)
    arr = np.asarray(albedo_im, dtype=np.float32) / 255.0
    # Slight realistic contrast enhancement matching Earth-based telescopic lunar albedo
    # (maria ~0.07-0.11 reflectance vs highlands ~0.16-0.24 -> ~2.6:1 contrast ratio).
    lum = 0.299 * arr[..., 0] + 0.587 * arr[..., 1] + 0.114 * arr[..., 2]
    lo, hi = np.percentile(lum, [2, 99.5])
    norm = np.clip((arr - lo * 0.65) / max(1e-4, hi - lo * 0.65), 0.0, 1.0)
    # Keep subtle natural warm-grey / basaltic blue-grey mare tint from LROC WAC.
    enhanced = np.clip(np.power(norm, 1.15) * 0.96 + 0.03, 0.0, 1.0)
    albedo_out = Image.fromarray(np.rint(enhanced * 255.0).astype(np.uint8), mode="RGB")
    albedo_path = OUT / "moon_albedo.webp"
    albedo_out.save(albedo_path, format="WEBP", quality=92, method=6)

    # 2. Tangent-space crater relief normal map from NASA LOLA DEM.
    dem_im = Image.open(SRC / "ldem_16_uint.tif").convert("L").resize((W, H), Image.Resampling.LANCZOS)
    dem = np.asarray(dem_im, dtype=np.float32) / 255.0
    # Combine crisp crater rims with gentle multi-scale relief.
    dem_s = gaussian_filter(dem, 0.45)
    gx = sobel(dem_s, axis=1, mode="wrap")
    gy = sobel(dem_s, axis=0, mode="nearest")
    # Account for equirectangular meridian convergence cos(lat), clamped near poles.
    lats = (0.5 - (np.arange(H, dtype=np.float32) + 0.5) / H) * np.pi
    cos_lat = np.clip(np.cos(lats), 0.22, 1.0)[:, None]
    strength = 2.6
    nx = -gx / cos_lat * strength
    ny = gy * strength
    nz = np.ones_like(nx)
    inv = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz)
    rgb = np.stack([(nx * inv) * 0.5 + 0.5, (ny * inv) * 0.5 + 0.5, (nz * inv) * 0.5 + 0.5], axis=-1)
    normal_out = Image.fromarray(np.rint(np.clip(rgb, 0.0, 1.0) * 255.0).astype(np.uint8), mode="RGB")
    normal_path = OUT / "moon_normal.webp"
    normal_out.save(normal_path, format="WEBP", quality=92, method=6)

    print(f"Baked {albedo_path} ({albedo_path.stat().st_size} bytes)")
    print(f"Baked {normal_path} ({normal_path.stat().st_size} bytes)")

if __name__ == "__main__":
    main()
