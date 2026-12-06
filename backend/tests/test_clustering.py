"""Unit tests for deterministic spatial-temporal clustering."""

from datetime import datetime, timedelta, timezone
from uuid import UUID, uuid4

from app.core.config import Settings
from app.services.clustering_service import ReportPoint, cluster_reports
from app.services.geo_privacy import generalize_coordinates

BASE_TIME = datetime(2026, 1, 1, 12, 0, tzinfo=timezone.utc)
BASE_LAT = 10.0
BASE_LNG = 20.0
# At lat=10.0, 1 metre north is ~ 1 / 111194.9 deg; use exact offset helper via ~111195 m/deg
METRES_PER_DEG_LAT = 111_194.9266


def _offset_lat(metres_north: float) -> float:
    return BASE_LAT + (metres_north / METRES_PER_DEG_LAT)


def _make_report(
    *,
    user_id: UUID | None = None,
    report_id: UUID | None = None,
    idempotency_key: str | None = None,
    category: str = "stagnant_water",
    metres_north: float = 0.0,
    hours_offset: float = 0.0,
) -> ReportPoint:
    rid = report_id or uuid4()
    return ReportPoint(
        report_id=rid,
        user_id=user_id or uuid4(),
        idempotency_key=idempotency_key or f"key-{rid}",
        category=category,
        latitude_exact=_offset_lat(metres_north),
        longitude_exact=BASE_LNG,
        observed_at=BASE_TIME + timedelta(hours=hours_offset),
        created_at=BASE_TIME + timedelta(hours=hours_offset, minutes=1),
    )


def test_radius_boundary_99m_clusters_and_101m_splits() -> None:
    settings = Settings()
    r1 = _make_report(metres_north=0.0)
    r_inside = _make_report(metres_north=99.0, hours_offset=1.0)
    r_outside = _make_report(metres_north=101.0, hours_offset=2.0)

    clusters = cluster_reports([r1, r_inside, r_outside], settings)
    assert len(clusters) == 2
    assert clusters[0].report_ids == [r1.report_id, r_inside.report_id]
    assert clusters[1].report_ids == [r_outside.report_id]


def test_chaining_is_prevented_beyond_cluster_radius() -> None:
    settings = Settings()
    r_a = _make_report(metres_north=0.0, hours_offset=0.0)
    r_b = _make_report(metres_north=70.0, hours_offset=1.0)
    r_c = _make_report(metres_north=140.0, hours_offset=2.0)

    clusters = cluster_reports([r_a, r_b, r_c], settings)
    assert len(clusters) == 2
    assert clusters[0].report_ids == [r_a.report_id, r_b.report_id]
    assert clusters[1].report_ids == [r_c.report_id]


def test_temporal_window_47h_clusters_and_49h_splits() -> None:
    settings = Settings()
    r1 = _make_report(hours_offset=0.0)
    r_47 = _make_report(hours_offset=47.0)
    r_49 = _make_report(hours_offset=49.0)

    clusters = cluster_reports([r1, r_47, r_49], settings)
    assert len(clusters) == 2
    assert clusters[0].report_ids == [r1.report_id, r_47.report_id]
    assert clusters[1].report_ids == [r_49.report_id]


def test_hotspot_activation_requires_min_reports_and_distinct_users() -> None:
    settings = Settings()
    same_user = uuid4()
    other_user = uuid4()

    single_user_reports = [
        _make_report(user_id=same_user, hours_offset=0.0),
        _make_report(user_id=same_user, hours_offset=1.0),
        _make_report(user_id=same_user, hours_offset=2.0),
    ]
    candidate_clusters = cluster_reports(single_user_reports, settings)
    assert len(candidate_clusters) == 1
    assert candidate_clusters[0].status == "candidate"
    assert candidate_clusters[0].report_count == 3
    assert candidate_clusters[0].distinct_user_count == 1

    multi_user_reports = [
        _make_report(user_id=same_user, hours_offset=0.0),
        _make_report(user_id=same_user, hours_offset=1.0),
        _make_report(user_id=other_user, hours_offset=2.0),
    ]
    active_clusters = cluster_reports(multi_user_reports, settings)
    assert len(active_clusters) == 1
    assert active_clusters[0].status == "active"
    assert active_clusters[0].distinct_user_count == 2


def test_idempotency_key_and_report_id_deduplication() -> None:
    settings = Settings()
    user = uuid4()
    shared_rid = uuid4()
    r1 = _make_report(user_id=user, report_id=shared_rid, idempotency_key="idem-1", hours_offset=0.0)
    r_dup_id = _make_report(user_id=uuid4(), report_id=shared_rid, idempotency_key="idem-2", hours_offset=1.0)
    r_dup_idem = _make_report(user_id=user, idempotency_key="idem-1", hours_offset=2.0)

    clusters = cluster_reports([r1, r_dup_id, r_dup_idem], settings)
    assert len(clusters) == 1
    assert clusters[0].report_count == 1
    assert clusters[0].report_ids == [shared_rid]


def test_related_categories_group_and_other_uncertain_never_bridges() -> None:
    settings = Settings()
    r_water = _make_report(category="stagnant_water", hours_offset=0.0)
    r_sewage = _make_report(category="open_sewage", hours_offset=1.0)
    r_uncertain_1 = _make_report(category="other_uncertain", hours_offset=2.0)
    r_uncertain_2 = _make_report(category="other_uncertain", hours_offset=3.0)
    r_garbage = _make_report(category="garbage_accumulation", hours_offset=4.0)

    clusters = cluster_reports(
        [r_water, r_sewage, r_uncertain_1, r_uncertain_2, r_garbage],
        settings,
    )
    assert len(clusters) == 3
    assert clusters[0].report_ids == [r_water.report_id, r_sewage.report_id]
    assert clusters[0].relationship_reasons[r_sewage.report_id] == "related_category_within_radius"
    assert clusters[1].report_ids == [r_uncertain_1.report_id, r_uncertain_2.report_id]
    assert clusters[2].report_ids == [r_garbage.report_id]


def test_center_public_uses_grid_generalization() -> None:
    settings = Settings()
    r1 = _make_report(metres_north=0.0)
    r2 = _make_report(metres_north=20.0, hours_offset=1.0)
    clusters = cluster_reports([r1, r2], settings)
    mean_lat = (r1.latitude_exact + r2.latitude_exact) / 2.0
    expected_public = generalize_coordinates(mean_lat, BASE_LNG, settings.PUBLIC_LOCATION_GRID_METRES)
    assert clusters[0].center_public == expected_public
