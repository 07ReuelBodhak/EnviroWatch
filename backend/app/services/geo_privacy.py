"""Geolocation privacy generalization and Haversine distance helpers."""

import math

EARTH_RADIUS_METRES = 6_371_000.0
METRES_PER_DEGREE_LAT = 111_320.0
MIN_COS_LAT = 1e-6


def _validate_coordinates(latitude: float, longitude: float) -> None:
    """Validate finite WGS84 latitude and longitude bounds."""
    if not (math.isfinite(latitude) and -90.0 <= latitude <= 90.0):
        raise ValueError("latitude must be a finite value between -90 and 90")
    if not (math.isfinite(longitude) and -180.0 <= longitude <= 180.0):
        raise ValueError("longitude must be a finite value between -180 and 180")


def haversine_distance_metres(
    lat1: float,
    lng1: float,
    lat2: float,
    lng2: float,
) -> float:
    """Return great-circle distance in metres between two WGS84 coordinates."""
    _validate_coordinates(lat1, lng1)
    _validate_coordinates(lat2, lng2)

    phi1 = math.radians(lat1)
    phi2 = math.radians(lat2)
    delta_phi = math.radians(lat2 - lat1)
    delta_lambda = math.radians(lng2 - lng1)

    sin_half_phi = math.sin(delta_phi / 2.0)
    sin_half_lambda = math.sin(delta_lambda / 2.0)
    a = (
        sin_half_phi * sin_half_phi
        + math.cos(phi1) * math.cos(phi2) * sin_half_lambda * sin_half_lambda
    )
    c = 2.0 * math.atan2(math.sqrt(a), math.sqrt(max(0.0, 1.0 - a)))
    return EARTH_RADIUS_METRES * c


def generalize_coordinates(
    latitude: float,
    longitude: float,
    grid_metres: int = 200,
) -> tuple[float, float]:
    """Snap coordinates deterministically to a metric-aligned grid cell center."""
    _validate_coordinates(latitude, longitude)
    if isinstance(grid_metres, bool) or not isinstance(grid_metres, int) or grid_metres <= 0:
        raise ValueError("grid_metres must be a positive integer")

    lat_step = grid_metres / METRES_PER_DEGREE_LAT
    lat_cell = math.floor(latitude / lat_step)
    snapped_lat = max(-90.0, min(90.0, (lat_cell + 0.5) * lat_step))

    cos_lat = max(math.cos(math.radians(snapped_lat)), MIN_COS_LAT)
    lng_step = grid_metres / (METRES_PER_DEGREE_LAT * cos_lat)
    lng_cell = math.floor(longitude / lng_step)
    snapped_lng = max(-180.0, min(180.0, (lng_cell + 0.5) * lng_step))

    return (round(snapped_lat, 6), round(snapped_lng, 6))
