"""Perceptual and cryptographic image fingerprinting and duplicate evaluation."""

from dataclasses import dataclass
import hashlib
from typing import Iterable, Literal

import imagehash
from PIL import Image

from app.services.geo_privacy import generalize_coordinates, haversine_distance_metres

DuplicateStatus = Literal[
    "UNIQUE",
    "DUPLICATE_REPORT",
    "IMAGE_REUSE_SUSPECTED",
    "POSSIBLE_DUPLICATE",
]

_STATUS_PRIORITY: dict[DuplicateStatus, int] = {
    "UNIQUE": 0,
    "POSSIBLE_DUPLICATE": 1,
    "IMAGE_REUSE_SUSPECTED": 2,
    "DUPLICATE_REPORT": 3,
}


@dataclass(frozen=True, slots=True)
class ImageFingerprint:
    """Cryptographic and perceptual hashes derived from a sanitized image."""

    original_sha256: str
    canonical_pixel_sha256: str
    phash: str
    crop_resistant_hash: str | None


@dataclass(frozen=True, slots=True)
class StoredFingerprint:
    """Existing report fingerprint record with exact coordinates for internal matching."""

    report_id: str
    original_sha256: str
    canonical_pixel_sha256: str
    phash: str
    latitude_exact: float
    longitude_exact: float
    crop_resistant_hash: str | None = None
    user_id: str | None = None
    public_latitude: float | None = None
    public_longitude: float | None = None


@dataclass(frozen=True, slots=True)
class DuplicateThresholds:
    """Configurable thresholds for duplicate and image-reuse detection."""

    phash_exact_max_distance: int = 4
    phash_possible_max_distance: int = 8
    crop_hash_min_matching_segments: int = 3
    crop_hash_possible_min_segments: int = 2
    crop_segment_max_distance: int = 4
    crop_possible_max_phash_distance: int = 20
    same_location_radius_m: float = 150.0
    distant_location_min_m: float = 1000.0


@dataclass(frozen=True, slots=True)
class PublicLocation:
    """Generalized public coordinates safe to include in API/workflow responses."""

    latitude: float
    longitude: float


@dataclass(frozen=True, slots=True)
class DuplicateMatchResult:
    """Explainable outcome of comparing a candidate image against stored fingerprints."""

    status: DuplicateStatus
    reason: str
    matched_report_id: str | None = None
    matched_public_location: PublicLocation | None = None
    distance_metres: float | None = None
    phash_distance: int | None = None
    crop_matching_segments: int | None = None
    exact_hash_match: bool = False


def compute_canonical_pixel_sha256(image_rgb: Image.Image) -> str:
    """Compute SHA-256 over canonical RGB dimensions and raw pixel bytes."""
    rgb = image_rgb if image_rgb.mode == "RGB" else image_rgb.convert("RGB")
    width, height = rgb.size
    header = f"{width}x{height}:".encode("ascii")
    return hashlib.sha256(header + rgb.tobytes()).hexdigest()


def compute_image_fingerprint(
    image_rgb: Image.Image,
    original_sha256: str,
) -> ImageFingerprint:
    """Compute cryptographic and perceptual hashes without mutating the color image."""
    canonical_pixel_sha256 = compute_canonical_pixel_sha256(image_rgb)
    luminance = image_rgb.convert("L")
    phash_str = str(imagehash.phash(luminance))

    crop_hash_str: str | None
    try:
        crop_hash = imagehash.crop_resistant_hash(luminance)
        crop_hash_str = str(crop_hash) if crop_hash.segment_hashes else None
    except Exception:
        crop_hash_str = None

    return ImageFingerprint(
        original_sha256=original_sha256,
        canonical_pixel_sha256=canonical_pixel_sha256,
        phash=phash_str,
        crop_resistant_hash=crop_hash_str,
    )


def _public_location_for(stored: StoredFingerprint) -> PublicLocation:
    """Return generalized public location, never exposing exact coordinates."""
    if stored.public_latitude is not None and stored.public_longitude is not None:
        return PublicLocation(
            latitude=stored.public_latitude,
            longitude=stored.public_longitude,
        )
    lat, lng = generalize_coordinates(stored.latitude_exact, stored.longitude_exact)
    return PublicLocation(latitude=lat, longitude=lng)


def _crop_matching_segments(
    cand_crop: str | None,
    stored_crop: str | None,
    segment_max_distance: int,
) -> int:
    """Count matching segments between two crop-resistant hashes."""
    if not cand_crop or not stored_crop:
        return 0
    try:
        cand_multi = imagehash.hex_to_multihash(cand_crop)
        stored_multi = imagehash.hex_to_multihash(stored_crop)
        matched_count, _ = cand_multi.hash_diff(
            stored_multi,
            hamming_cutoff=segment_max_distance,
        )
        return int(matched_count)
    except Exception:
        return 0


def _evaluate_pair(
    candidate: ImageFingerprint,
    stored: StoredFingerprint,
    candidate_lat: float,
    candidate_lng: float,
    thresholds: DuplicateThresholds,
) -> DuplicateMatchResult:
    """Evaluate duplicate/reuse status for a single candidate-vs-stored pair."""
    distance_m = haversine_distance_metres(
        candidate_lat,
        candidate_lng,
        stored.latitude_exact,
        stored.longitude_exact,
    )
    exact_hash_match = (
        candidate.original_sha256 == stored.original_sha256
        or candidate.canonical_pixel_sha256 == stored.canonical_pixel_sha256
    )

    cand_phash = imagehash.hex_to_hash(candidate.phash)
    stored_phash = imagehash.hex_to_hash(stored.phash)
    phash_dist = int(cand_phash - stored_phash)

    crop_matches = _crop_matching_segments(
        candidate.crop_resistant_hash,
        stored.crop_resistant_hash,
        thresholds.crop_segment_max_distance,
    )

    strong_perceptual = (
        phash_dist <= thresholds.phash_exact_max_distance
        or crop_matches >= thresholds.crop_hash_min_matching_segments
    )
    moderate_perceptual = (
        thresholds.phash_exact_max_distance < phash_dist <= thresholds.phash_possible_max_distance
        or (
            crop_matches >= thresholds.crop_hash_possible_min_segments
            and phash_dist <= thresholds.crop_possible_max_phash_distance
        )
    )

    public_loc = _public_location_for(stored)

    if (exact_hash_match or strong_perceptual) and distance_m <= thresholds.same_location_radius_m:
        reason = (
            "Exact image hash match within same-location radius"
            if exact_hash_match
            else "Strong perceptual match within same-location radius"
        )
        return DuplicateMatchResult(
            status="DUPLICATE_REPORT",
            reason=reason,
            matched_report_id=stored.report_id,
            matched_public_location=public_loc,
            distance_metres=round(distance_m, 2),
            phash_distance=phash_dist,
            crop_matching_segments=crop_matches,
            exact_hash_match=exact_hash_match,
        )

    if exact_hash_match and distance_m > thresholds.same_location_radius_m:
        return DuplicateMatchResult(
            status="IMAGE_REUSE_SUSPECTED",
            reason="Exact image hash matches an earlier report at a different location",
            matched_report_id=stored.report_id,
            matched_public_location=public_loc,
            distance_metres=round(distance_m, 2),
            phash_distance=phash_dist,
            crop_matching_segments=crop_matches,
            exact_hash_match=True,
        )

    if strong_perceptual and distance_m >= thresholds.distant_location_min_m:
        return DuplicateMatchResult(
            status="IMAGE_REUSE_SUSPECTED",
            reason="Strong perceptual match to an earlier report at a distant location",
            matched_report_id=stored.report_id,
            matched_public_location=public_loc,
            distance_metres=round(distance_m, 2),
            phash_distance=phash_dist,
            crop_matching_segments=crop_matches,
            exact_hash_match=False,
        )

    if strong_perceptual or moderate_perceptual:
        return DuplicateMatchResult(
            status="POSSIBLE_DUPLICATE",
            reason="Moderate perceptual similarity to an existing report",
            matched_report_id=stored.report_id,
            matched_public_location=public_loc,
            distance_metres=round(distance_m, 2),
            phash_distance=phash_dist,
            crop_matching_segments=crop_matches,
            exact_hash_match=False,
        )

    return DuplicateMatchResult(
        status="UNIQUE",
        reason="No matching duplicate fingerprint found",
    )


def evaluate_duplicate_match(
    candidate: ImageFingerprint,
    existing: Iterable[StoredFingerprint],
    *,
    latitude_exact: float,
    longitude_exact: float,
    thresholds: DuplicateThresholds | None = None,
) -> DuplicateMatchResult:
    """Compare candidate fingerprint globally against stored records using exact coordinates."""
    cfg = thresholds or DuplicateThresholds()
    best = DuplicateMatchResult(
        status="UNIQUE",
        reason="No matching duplicate fingerprint found",
    )

    for stored in existing:
        result = _evaluate_pair(
            candidate,
            stored,
            latitude_exact,
            longitude_exact,
            cfg,
        )
        if result.status == "UNIQUE":
            continue
        best_score = (
            _STATUS_PRIORITY[best.status],
            -(best.phash_distance if best.phash_distance is not None else 999),
            best.crop_matching_segments or 0,
        )
        cand_score = (
            _STATUS_PRIORITY[result.status],
            -(result.phash_distance if result.phash_distance is not None else 999),
            result.crop_matching_segments or 0,
        )
        if cand_score > best_score:
            best = result

    return best
