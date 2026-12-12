"""Tests for the bitmsg Relief Package FastAPI + SQLite backend."""

from pathlib import Path

from fastapi.testclient import TestClient

from backend.app import create_app


def _make_client(tmp_path: Path) -> TestClient:
    app = create_app(tmp_path / 'test_packages.db')
    return TestClient(app)


def test_health_and_empty_list(tmp_path: Path) -> None:
    client = _make_client(tmp_path)
    res = client.get('/health')
    assert res.status_code == 200
    assert res.json()['status'] == 'ok'
    assert res.json()['total_packages'] == 0

    lst = client.get('/api/packages')
    assert lst.status_code == 200
    assert lst.json()['stats']['total'] == 0


def test_full_package_lifecycle_qr_and_safeguards(tmp_path: Path) -> None:
    client = _make_client(tmp_path)

    # 1. Unauthorized role cannot register package
    denied = client.post(
        '/api/packages',
        json={
            'itemName': 'Trauma Kits',
            'category': 'medical',
            'quantity': 10,
            'unit': 'kits',
            'sourceWarehouse': 'Hub A',
            'destinationCamp': 'Camp B',
            'registeredRole': 'deliveryVolunteer',
        },
    )
    assert denied.status_code == 403

    # 2. Warehouse Manager registers package linked to SOS beacon
    created = client.post(
        '/api/packages',
        json={
            'itemName': 'Water Purification Kits',
            'category': 'water',
            'quantity': 100,
            'unit': 'boxes',
            'sourceWarehouse': 'Central Depot',
            'destinationCamp': 'River Camp',
            'donorName': 'Relief Aid',
            'assignedVolunteer': 'Driver Sam',
            'priority': 'emergency',
            'linkedBeaconId': 'sos-123',
            'registeredBy': 'Warehouse Alice',
            'registeredRole': 'warehouseManager',
        },
    )
    assert created.status_code == 201
    pkg = created.json()['package']
    tid = pkg['trackingId']
    assert tid.startswith('PKG-')
    assert pkg['linkedBeaconId'] == 'sos-123'
    assert pkg['qrToken'].startswith('RT-')

    # 3. QR scan verification works & tampered token returns 403
    ok_scan = client.get('/api/packages/scan', params={'code': pkg['qrPayloadUrl']})
    assert ok_scan.status_code == 200
    assert ok_scan.json()['package']['trackingId'] == tid

    bad_scan = client.get(
        '/api/packages/scan',
        params={'code': f'relieftrack://pkg/{tid}?t=RT-FAKE'},
    )
    assert bad_scan.status_code == 403

    # 4. Invalid lifecycle skip blocked (Registered -> Delivered)
    bad_jump = client.patch(
        f'/api/packages/{tid}/status',
        json={'newStatus': 'Delivered', 'role': 'admin'},
    )
    assert bad_jump.status_code == 400

    # 5. Valid chain + GPS checkpoint: Ready -> Picked Up -> In Transit (with GPS)
    assert (
        client.patch(
            f'/api/packages/{tid}/status',
            json={'newStatus': 'Ready for Pickup', 'role': 'warehouseManager'},
        ).status_code
        == 200
    )
    assert (
        client.patch(
            f'/api/packages/{tid}/status',
            json={'newStatus': 'Picked Up', 'role': 'deliveryVolunteer'},
        ).status_code
        == 200
    )
    transit = client.patch(
        f'/api/packages/{tid}/status',
        json={
            'newStatus': 'In Transit',
            'role': 'deliveryVolunteer',
            'latitude': 28.6139,
            'longitude': 77.2090,
            'notes': 'Highway toll passed',
        },
    )
    assert transit.status_code == 200
    assert transit.json()['package']['latestLat'] == 28.6139

    # 6. Confirm delivery (90 good, 5 damaged -> 5 missing), reject duplicate confirmation
    conf = client.post(
        f'/api/packages/{tid}/confirm-delivery',
        json={
            'role': 'reliefCampManager',
            'confirmedBy': 'Camp Chief',
            'receivedQuantity': 90,
            'damagedQuantity': 5,
            'remarks': '5 water-damaged',
        },
    )
    assert conf.status_code == 200
    assert conf.json()['package']['currentStatus'] == 'Delivered'
    assert conf.json()['package']['missingQuantity'] == 5
    assert conf.json()['package']['remainingStock'] == 90

    dup = client.post(
        f'/api/packages/{tid}/confirm-delivery',
        json={'role': 'reliefCampManager', 'receivedQuantity': 90},
    )
    assert dup.status_code == 409

    # 7. Over-distribution rejected, exact distribution completes lifecycle
    over = client.post(
        f'/api/packages/{tid}/distribute',
        json={'role': 'reliefCampManager', 'quantityDistributed': 95},
    )
    assert over.status_code == 400

    done = client.post(
        f'/api/packages/{tid}/distribute',
        json={
            'role': 'reliefCampManager',
            'quantityDistributed': 90,
            'beneficiariesCount': 45,
            'remarks': 'All camp families',
        },
    )
    assert done.status_code == 200
    assert done.json()['package']['remainingStock'] == 0
    assert done.json()['package']['currentStatus'] == 'Distribution Completed'


def test_offline_ble_to_server_idempotent_sync(tmp_path: Path) -> None:
    client = _make_client(tmp_path)
    pkg_payload = {
        'trackingId': 'PKG-2026-099',
        'qrToken': 'RT-OFFLINE9999',
        'itemName': 'Offline Solar Radios',
        'category': 'power',
        'quantity': 15,
        'unit': 'units',
        'sourceWarehouse': 'Field Cache',
        'destinationCamp': 'Ridge Shelter',
        'donorName': 'Mesh Aid',
        'assignedVolunteer': 'Maya',
        'priority': 'high',
        'currentStatus': 'In Transit',
        'instructions': 'Charge on arrival',
        'registeredAt': 1700000000000,
        'updatedAt': 1700000050000,
        'latestLat': 19.0760,
        'latestLng': 72.8777,
        'latestLocationAt': 1700000050000,
        'linkedBeaconId': 'beacon-xyz',
    }
    hist_events = [
        {
            'id': 'hist-1',
            'trackingId': 'PKG-2026-099',
            'previousStatus': None,
            'newStatus': 'Registered',
            'updatedBy': 'Maya',
            'updatedRole': 'Warehouse',
            'notes': 'Created offline over BLE',
            'timestamp': 1700000000000,
        },
        {
            'id': 'hist-2',
            'trackingId': 'PKG-2026-099',
            'previousStatus': 'Ready for Pickup',
            'newStatus': 'In Transit',
            'updatedBy': 'Maya',
            'updatedRole': 'Volunteer',
            'latitude': 19.0760,
            'longitude': 72.8777,
            'notes': 'Departed field depot',
            'timestamp': 1700000050000,
        },
    ]

    first = client.post(
        '/api/packages/sync',
        json={'package': pkg_payload, 'historyEvents': hist_events},
    )
    assert first.status_code == 200
    assert first.json()['synced'] is True
    assert len(first.json()['history']) == 2

    # Replay same sync & stale update: idempotent, does not downgrade or duplicate history
    stale_pkg = {**pkg_payload, 'currentStatus': 'Registered', 'updatedAt': 1700000000000}
    replay = client.post(
        '/api/packages/sync',
        json={'package': stale_pkg, 'historyEvents': hist_events},
    )
    assert replay.status_code == 200
    assert replay.json()['package']['currentStatus'] == 'In Transit'
    assert len(replay.json()['history']) == 2

    listed = client.get('/api/packages', params={'include_details': 'true'})
    assert listed.status_code == 200
    assert len(listed.json()['packages']) == 1
    assert listed.json()['packages'][0]['package']['trackingId'] == 'PKG-2026-099'
