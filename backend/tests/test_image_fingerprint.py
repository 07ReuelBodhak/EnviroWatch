"""Empirical tests for image fingerprinting and duplicate/reuse decision rules."""

import hashlib
import io
import random

from PIL import Image, ImageDraw, ImageEnhance

from app.ai.image_fingerprint import (
    DuplicateThresholds,
    StoredFingerprint,
    compute_image_fingerprint,
    evaluate_duplicate_match,
)
from app.ai.image_sanitizer import sanitize_image_bytes

LOC_A_LAT, LOC_A_LNG = 24.860712, 67.001123
LOC_NEAR_LAT, LOC_NEAR_LNG = 24.861100, 67.001400  # ~50m away (< 150m)
LOC_FAR_LAT, LOC_FAR_LNG = 24.920000, 67.090000    # > 10km away (>= 1000m)


def _make_textured_scene(seed: int, size: tuple[int, int] = (320, 240)) -> Image.Image:
    """Create a deterministic multi-feature scene suitable for pHash and crop-resistant hashing."""
    rng = random.Random(seed)
    img = Image.new("RGB", size, (185, 175, 160))
    draw = ImageDraw.Draw(img)

    # Background horizon / ground gradient bands
    draw.rectangle([0, 0, size[0], size[1] // 2], fill=(135, 170, 205))
    draw.rectangle([0, size[1] // 2, size[0], size[1]], fill=(120, 105, 85))

    # Distinct seeded features
    for _ in range(18):
        x0 = rng.randint(10, size[0] - 60)
        y0 = rng.randint(10, size[1] - 60)
        w = rng.randint(25, 75)
        h = rng.randint(20, 65)
        color = (rng.randint(20, 235), rng.randint(20, 235), rng.randint(20, 235))
        if rng.random() < 0.5:
            draw.rectangle([x0, y0, x0 + w, y0 + h], fill=color, outline=(25, 25, 25), width=2)
        else:
            draw.ellipse([x0, y0, x0 + w, y0 + h], fill=color, outline=(240, 240, 240), width=2)

    return img


def _encode(img: Image.Image, fmt: str, **kwargs) -> bytes:
    buf = io.BytesIO()
    img.save(buf, format=fmt, **kwargs)
    return buf.getvalue()


def _fingerprint_bytes(raw: bytes):
    sanitized = sanitize_image_bytes(raw)
    return compute_image_fingerprint(sanitized.image_rgb, sanitized.original_sha256)


def _stored_from(
    fp,
    *,
    report_id: str = "rep-1",
    user_id: str = "user-1",
    lat: float = LOC_A_LAT,
    lng: float = LOC_A_LNG,
) -> StoredFingerprint:
    return StoredFingerprint(
        report_id=report_id,
        user_id=user_id,
        original_sha256=fp.original_sha256,
        canonical_pixel_sha256=fp.canonical_pixel_sha256,
        phash=fp.phash,
        crop_resistant_hash=fp.crop_resistant_hash,
        latitude_exact=lat,
        longitude_exact=lng,
    )


def test_exact_same_image_and_different_metadata_and_lossless_formats() -> None:
    scene = _make_textured_scene(seed=42)
    png_bytes = _encode(scene, "PNG")
    fp_base = _fingerprint_bytes(png_bytes)
    stored = _stored_from(fp_base)

    # 1. Exact same bytes at same location -> DUPLICATE_REPORT
    res_exact = evaluate_duplicate_match(
        fp_base, [stored], latitude_exact=LOC_NEAR_LAT, longitude_exact=LOC_NEAR_LNG
    )
    assert res_exact.status == "DUPLICATE_REPORT"
    assert res_exact.matched_report_id == "rep-1"
    assert res_exact.exact_hash_match is True
    assert res_exact.matched_public_location is not None
    assert (res_exact.matched_public_location.latitude, res_exact.matched_public_location.longitude) != (
        LOC_A_LAT,
        LOC_A_LNG,
    )

    # 2. Same visual pixels with different EXIF metadata (JPEG with EXIF vs JPEG without EXIF)
    jpeg_plain = _encode(scene, "JPEG", quality=95)
    exif = Image.Exif()
    exif[0x010E] = "different metadata"
    jpeg_with_exif = _encode(scene, "JPEG", quality=95, exif=exif.tobytes())
    fp_plain = _fingerprint_bytes(jpeg_plain)
    fp_exif = _fingerprint_bytes(jpeg_with_exif)
    assert fp_plain.original_sha256 != fp_exif.original_sha256
    assert fp_plain.canonical_pixel_sha256 == fp_exif.canonical_pixel_sha256

    # 3. Same image saved in different lossless format (PNG vs lossless WebP)
    webp_lossless = _encode(scene, "WEBP", lossless=True)
    fp_webp = _fingerprint_bytes(webp_lossless)
    assert fp_webp.canonical_pixel_sha256 == fp_base.canonical_pixel_sha256

    # 4. Same image saved as lossy JPEG/WebP -> strong perceptual match -> DUPLICATE_REPORT
    jpeg_lossy = _encode(scene, "JPEG", quality=85)
    fp_jpeg_lossy = _fingerprint_bytes(jpeg_lossy)
    res_fmt = evaluate_duplicate_match(
        fp_jpeg_lossy, [stored], latitude_exact=LOC_NEAR_LAT, longitude_exact=LOC_NEAR_LNG
    )
    assert res_fmt.status == "DUPLICATE_REPORT"


def test_transformations_recompression_resize_grayscale_brightness_and_crop() -> None:
    scene = _make_textured_scene(seed=7, size=(400, 300))
    fp_base = _fingerprint_bytes(_encode(scene, "JPEG", quality=95))
    stored = _stored_from(fp_base)

    # JPEG recompression
    fp_recompressed = _fingerprint_bytes(_encode(scene, "JPEG", quality=55))
    assert (
        evaluate_duplicate_match(
            fp_recompressed, [stored], latitude_exact=LOC_NEAR_LAT, longitude_exact=LOC_NEAR_LNG
        ).status
        == "DUPLICATE_REPORT"
    )

    # Resizing
    resized = scene.resize((200, 150), Image.Resampling.BILINEAR)
    fp_resized = _fingerprint_bytes(_encode(resized, "PNG"))
    assert (
        evaluate_duplicate_match(
            fp_resized, [stored], latitude_exact=LOC_NEAR_LAT, longitude_exact=LOC_NEAR_LNG
        ).status
        == "DUPLICATE_REPORT"
    )

    # Grayscale conversion
    gray = scene.convert("L").convert("RGB")
    fp_gray = _fingerprint_bytes(_encode(gray, "PNG"))
    assert (
        evaluate_duplicate_match(
            fp_gray, [stored], latitude_exact=LOC_NEAR_LAT, longitude_exact=LOC_NEAR_LNG
        ).status
        == "DUPLICATE_REPORT"
    )

    # Mild brightness/contrast changes
    bright = ImageEnhance.Brightness(scene).enhance(1.15)
    contrast = ImageEnhance.Contrast(bright).enhance(1.1)
    fp_bc = _fingerprint_bytes(_encode(contrast, "JPEG", quality=90))
    assert (
        evaluate_duplicate_match(
            fp_bc, [stored], latitude_exact=LOC_NEAR_LAT, longitude_exact=LOC_NEAR_LNG
        ).status
        == "DUPLICATE_REPORT"
    )

    # Moderate cropping (remove 10% border on each side)
    w, h = scene.size
    cropped = scene.crop((int(w * 0.1), int(h * 0.1), int(w * 0.9), int(h * 0.9)))
    fp_cropped = _fingerprint_bytes(_encode(cropped, "PNG"))
    res_crop = evaluate_duplicate_match(
        fp_cropped,
        [stored],
        latitude_exact=LOC_NEAR_LAT,
        longitude_exact=LOC_NEAR_LNG,
    )
    assert res_crop.status in ("DUPLICATE_REPORT", "POSSIBLE_DUPLICATE")


def test_different_photos_of_similar_hazards_do_not_trigger_duplicate() -> None:
    scene_a = _make_textured_scene(seed=101)
    scene_b = _make_textured_scene(seed=202)
    fp_a = _fingerprint_bytes(_encode(scene_a, "JPEG", quality=90))
    fp_b = _fingerprint_bytes(_encode(scene_b, "JPEG", quality=90))

    stored_a = _stored_from(fp_a, user_id="user-1", lat=LOC_A_LAT, lng=LOC_A_LNG)
    res = evaluate_duplicate_match(
        fp_b, [stored_a], latitude_exact=LOC_NEAR_LAT, longitude_exact=LOC_NEAR_LNG
    )
    assert res.status == "UNIQUE"
    assert res.matched_report_id is None


def test_same_image_different_users_and_distant_location_triggers_reuse_suspected() -> None:
    scene = _make_textured_scene(seed=99)
    raw = _encode(scene, "JPEG", quality=90)
    fp = _fingerprint_bytes(raw)
    stored = _stored_from(fp, report_id="rep-orig", user_id="user-alice", lat=LOC_A_LAT, lng=LOC_A_LNG)

    # Different user, distant location -> IMAGE_REUSE_SUSPECTED
    res_far = evaluate_duplicate_match(
        fp, [stored], latitude_exact=LOC_FAR_LAT, longitude_exact=LOC_FAR_LNG
    )
    assert res_far.status == "IMAGE_REUSE_SUSPECTED"
    assert res_far.matched_report_id == "rep-orig"
    assert res_far.distance_metres is not None and res_far.distance_metres >= 1000.0

    # Different user, same location -> DUPLICATE_REPORT (global cross-user check)
    res_near = evaluate_duplicate_match(
        fp, [stored], latitude_exact=LOC_NEAR_LAT, longitude_exact=LOC_NEAR_LNG
    )
    assert res_near.status == "DUPLICATE_REPORT"
    assert res_near.matched_report_id == "rep-orig"


def test_possible_duplicate_when_phash_in_moderate_band() -> None:
    scene = _make_textured_scene(seed=55)
    fp = _fingerprint_bytes(_encode(scene, "PNG"))
    stored = _stored_from(fp)

    # Flip 6 bits of the 64-bit phash (within (4, 8] band) with different sha256 and no crop hash
    val = int(fp.phash, 16) ^ 0b111111
    moderate_fp = type(fp)(
        original_sha256=hashlib.sha256(b"other").hexdigest(),
        canonical_pixel_sha256=hashlib.sha256(b"other-pixels").hexdigest(),
        phash=f"{val:016x}",
        crop_resistant_hash=None,
    )
    res = evaluate_duplicate_match(
        moderate_fp, [stored], latitude_exact=LOC_NEAR_LAT, longitude_exact=LOC_NEAR_LNG
    )
    assert res.status == "POSSIBLE_DUPLICATE"
    assert res.phash_distance == 6
