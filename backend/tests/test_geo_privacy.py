"""Unit tests for geolocation privacy generalization and Haversine helpers."""

import math
import pytest

from app.services.geo_privacy import generalize_coordinates, haversine_distance_metres


def test_generalize_coordinates_is_deterministic_and_snaps_nearby_points() -> None:
    p1 = generalize_coordinates(12.971601, 77.594601, grid_metres=200)
    p2 = generalize_coordinates(12.971605, 77.594605, grid_metres=200)
    assert p1 == p2
    assert p1 != (12.971601, 77.594601)


def test_generalize_coordinates_clamps_extreme_bounds() -> None:
    lat_n, lng_e = generalize_coordinates(90.0, 180.0, grid_metres=200)
    lat_s, lng_w = generalize_coordinates(-90.0, -180.0, grid_metres=200)
    assert -90.0 <= lat_n <= 90.0
    assert -180.0 <= lng_e <= 180.0
    assert -90.0 <= lat_s <= 90.0
    assert -180.0 <= lng_w <= 180.0


@pytest.mark.parametrize(
    ("lat", "lng", "grid"),
    [
        (90.1, 0.0, 200),
        (-90.1, 0.0, 200),
        (0.0, 180.1, 200),
        (0.0, -180.1, 200),
        (math.nan, 0.0, 200),
        (0.0, math.inf, 200),
        (10.0, 10.0, 0),
        (10.0, 10.0, -50),
    ],
)
def test_generalize_coordinates_rejects_invalid_inputs(
    lat: float,
    lng: float,
    grid: int,
) -> None:
    with pytest.raises(ValueError):
        generalize_coordinates(lat, lng, grid_metres=grid)


def test_haversine_distance_metres_known_values() -> None:
    assert haversine_distance_metres(10.0, 20.0, 10.0, 20.0) == pytest.approx(0.0, abs=1e-6)
    one_deg_lat = haversine_distance_metres(0.0, 0.0, 1.0, 0.0)
    assert 111_000.0 <= one_deg_lat <= 111_400.0
