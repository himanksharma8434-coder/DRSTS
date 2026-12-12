"""SQLite persistence and transactional business logic for relief packages."""

from contextlib import contextmanager
from datetime import datetime, timezone
from pathlib import Path
import re
import sqlite3
import time
from typing import Any
from urllib.parse import parse_qs, urlparse
import uuid

from .lifecycle import ROLE_LABELS, normalize_role, validate_transition

DEFAULT_DB_PATH = Path(__file__).resolve().parent / 'packages.db'
TRACKING_ID_RE = re.compile(r'(PKG-\d{4}-\d{3,})', re.IGNORECASE)


class PackageError(Exception):
    def __init__(self, status_code: int, message: str) -> None:
        super().__init__(message)
        self.status_code = status_code
        self.message = message


def _now_ms() -> int:
    return int(time.time() * 1000)


def parse_qr_code(raw_input: str) -> tuple[str | None, str | None]:
    clean = (raw_input or '').strip()
    if not clean:
        return None, None
    parsed = urlparse(clean)
    if (
        clean.startswith('relieftrack://')
        or '/pkg/' in clean
        or '/track/' in clean
    ):
        qs = parse_qs(parsed.query)
        token = (qs.get('t') or [None])[0]
        match = TRACKING_ID_RE.search(parsed.path)
        return (match.group(1).upper() if match else None), token
    match = TRACKING_ID_RE.search(clean)
    if match:
        return match.group(1).upper(), None
    return clean, clean


def _row_to_package(row: sqlite3.Row) -> dict[str, Any]:
    received = row['received_quantity']
    distributed = row['distributed_quantity'] or 0
    return {
        'trackingId': row['tracking_id'],
        'qrToken': row['qr_token'],
        'itemName': row['item_name'],
        'category': row['category'],
        'quantity': row['quantity'],
        'unit': row['unit'],
        'weightKg': row['weight_kg'],
        'sourceWarehouse': row['source_warehouse'],
        'destinationCamp': row['destination_camp'],
        'donorName': row['donor_name'],
        'assignedVolunteer': row['assigned_volunteer'],
        'priority': row['priority'],
        'currentStatus': row['current_status'],
        'instructions': row['instructions'],
        'registeredAt': row['registered_at'],
        'updatedAt': row['updated_at'],
        'latestLat': row['latest_lat'],
        'latestLng': row['latest_lng'],
        'latestLocationAt': row['latest_location_at'],
        'receivedQuantity': received,
        'damagedQuantity': row['damaged_quantity'] or 0,
        'missingQuantity': row['missing_quantity'] or 0,
        'confirmedBy': row['confirmed_by'],
        'confirmedAt': row['confirmed_at'],
        'confirmationRemarks': row['confirmation_remarks'],
        'distributedQuantity': distributed,
        'linkedBeaconId': row['linked_beacon_id'],
        'remainingStock': max(0, received - distributed) if received is not None else 0,
        'qrPayloadUrl': f"relieftrack://pkg/{row['tracking_id']}?t={row['qr_token']}",
    }


def _row_to_history(row: sqlite3.Row) -> dict[str, Any]:
    return {
        'id': row['id'],
        'trackingId': row['tracking_id'],
        'previousStatus': row['previous_status'],
        'newStatus': row['new_status'],
        'updatedBy': row['updated_by'],
        'updatedRole': row['updated_role'],
        'latitude': row['latitude'],
        'longitude': row['longitude'],
        'notes': row['notes'],
        'timestamp': row['timestamp'],
    }


def _row_to_distribution(row: sqlite3.Row) -> dict[str, Any]:
    return {
        'id': row['id'],
        'trackingId': row['tracking_id'],
        'quantityDistributed': row['quantity_distributed'],
        'remainingStock': row['remaining_stock'],
        'beneficiariesCount': row['beneficiaries_count'],
        'campName': row['camp_name'],
        'recordedBy': row['recorded_by'],
        'remarks': row['remarks'],
        'timestamp': row['timestamp'],
    }


class PackageStore:
    def __init__(self, db_path: str | Path | None = None) -> None:
        self.db_path = str(db_path or DEFAULT_DB_PATH)
        Path(self.db_path).parent.mkdir(parents=True, exist_ok=True)
        self._init_schema()

    @contextmanager
    def _connect(self, *, write: bool = False):
        conn = sqlite3.connect(self.db_path, timeout=15.0, isolation_level=None)
        conn.row_factory = sqlite3.Row
        conn.execute('PRAGMA foreign_keys = ON')
        if write:
            conn.execute('BEGIN IMMEDIATE')
        try:
            yield conn
            if write:
                conn.execute('COMMIT')
        except Exception:
            if write:
                conn.execute('ROLLBACK')
            raise
        finally:
            conn.close()

    def _init_schema(self) -> None:
        with self._connect() as conn:
            conn.execute('PRAGMA journal_mode = WAL')
            conn.executescript(
                '''
                CREATE TABLE IF NOT EXISTS relief_packages (
                    tracking_id TEXT PRIMARY KEY,
                    qr_token TEXT NOT NULL UNIQUE,
                    item_name TEXT NOT NULL,
                    category TEXT NOT NULL,
                    quantity INTEGER NOT NULL,
                    unit TEXT NOT NULL,
                    weight_kg REAL,
                    source_warehouse TEXT NOT NULL,
                    destination_camp TEXT NOT NULL,
                    donor_name TEXT NOT NULL,
                    assigned_volunteer TEXT NOT NULL DEFAULT 'Unassigned',
                    priority TEXT NOT NULL DEFAULT 'normal',
                    current_status TEXT NOT NULL DEFAULT 'Registered',
                    instructions TEXT NOT NULL DEFAULT '',
                    registered_at INTEGER NOT NULL,
                    updated_at INTEGER NOT NULL,
                    latest_lat REAL,
                    latest_lng REAL,
                    latest_location_at INTEGER,
                    received_quantity INTEGER,
                    damaged_quantity INTEGER NOT NULL DEFAULT 0,
                    missing_quantity INTEGER NOT NULL DEFAULT 0,
                    confirmed_by TEXT,
                    confirmed_at INTEGER,
                    confirmation_remarks TEXT,
                    distributed_quantity INTEGER NOT NULL DEFAULT 0,
                    linked_beacon_id TEXT
                );
                CREATE INDEX IF NOT EXISTS idx_srv_pkg_status
                    ON relief_packages (current_status, updated_at DESC);
                CREATE INDEX IF NOT EXISTS idx_srv_pkg_beacon
                    ON relief_packages (linked_beacon_id);

                CREATE TABLE IF NOT EXISTS package_history (
                    id TEXT PRIMARY KEY,
                    tracking_id TEXT NOT NULL,
                    previous_status TEXT,
                    new_status TEXT NOT NULL,
                    updated_by TEXT NOT NULL,
                    updated_role TEXT NOT NULL,
                    latitude REAL,
                    longitude REAL,
                    notes TEXT NOT NULL DEFAULT '',
                    timestamp INTEGER NOT NULL,
                    FOREIGN KEY (tracking_id) REFERENCES relief_packages(tracking_id) ON DELETE CASCADE
                );
                CREATE INDEX IF NOT EXISTS idx_srv_hist_tracking
                    ON package_history (tracking_id, timestamp ASC);

                CREATE TABLE IF NOT EXISTS package_distributions (
                    id TEXT PRIMARY KEY,
                    tracking_id TEXT NOT NULL,
                    quantity_distributed INTEGER NOT NULL,
                    remaining_stock INTEGER NOT NULL,
                    beneficiaries_count INTEGER NOT NULL DEFAULT 0,
                    camp_name TEXT NOT NULL,
                    recorded_by TEXT NOT NULL,
                    remarks TEXT NOT NULL DEFAULT '',
                    timestamp INTEGER NOT NULL,
                    FOREIGN KEY (tracking_id) REFERENCES relief_packages(tracking_id) ON DELETE CASCADE
                );
                CREATE INDEX IF NOT EXISTS idx_srv_dist_tracking
                    ON package_distributions (tracking_id, timestamp DESC);
                '''
            )

    def _next_tracking_id(self, conn: sqlite3.Connection) -> str:
        year = datetime.now(timezone.utc).year
        prefix = f'PKG-{year}-'
        rows = conn.execute(
            'SELECT tracking_id FROM relief_packages WHERE tracking_id LIKE ?',
            (f'{prefix}%',),
        ).fetchall()
        max_seq = 0
        for row in rows:
            tail = (row['tracking_id'] or '').split('-')[-1]
            if tail.isdigit():
                max_seq = max(max_seq, int(tail))
        return f'{prefix}{max_seq + 1:03d}'

    def health(self) -> dict[str, Any]:
        with self._connect() as conn:
            total = conn.execute(
                'SELECT COUNT(*) FROM relief_packages'
            ).fetchone()[0]
        return {
            'status': 'ok',
            'service': 'bitmsg-package-backend',
            'total_packages': total,
        }

    def list_packages(
        self,
        *,
        q: str | None = None,
        status: str | None = None,
        linked_beacon_id: str | None = None,
        include_details: bool = False,
    ) -> dict[str, Any]:
        with self._connect() as conn:
            rows = conn.execute(
                'SELECT * FROM relief_packages ORDER BY updated_at DESC'
            ).fetchall()
            packages = [_row_to_package(r) for r in rows]

            if status:
                packages = [
                    p for p in packages
                    if p['currentStatus'].lower() == status.strip().lower()
                ]
            if linked_beacon_id:
                packages = [
                    p for p in packages
                    if (p['linkedBeaconId'] or '') == linked_beacon_id.strip()
                ]
            if q and q.strip():
                needle = q.strip().lower()
                packages = [
                    p for p in packages
                    if needle in p['trackingId'].lower()
                    or needle in p['itemName'].lower()
                    or needle in p['destinationCamp'].lower()
                    or needle in p['assignedVolunteer'].lower()
                ]

            items = packages
            if include_details:
                detailed = []
                for pkg in packages:
                    tid = pkg['trackingId']
                    hist = conn.execute(
                        'SELECT * FROM package_history WHERE tracking_id = ? ORDER BY timestamp ASC',
                        (tid,),
                    ).fetchall()
                    dists = conn.execute(
                        'SELECT * FROM package_distributions WHERE tracking_id = ? ORDER BY timestamp DESC',
                        (tid,),
                    ).fetchall()
                    detailed.append({
                        'package': pkg,
                        'history': [_row_to_history(h) for h in hist],
                        'distributions': [_row_to_distribution(d) for d in dists],
                    })
                items = detailed

        in_transit = sum(
            1 for p in packages
            if p['currentStatus'] in ('Picked Up', 'In Transit', 'Reached Destination')
        )
        delivered = sum(
            1 for p in packages
            if p['currentStatus'] in ('Delivered', 'Distribution Completed')
        )
        alerts = sum(
            1 for p in packages
            if p['currentStatus'] in (
                'Delivery Delayed',
                'Damaged',
                'Missing',
                'Delivery Failed',
                'Returned to Warehouse',
            )
        )
        return {
            'packages': items,
            'stats': {
                'total': len(packages),
                'inTransit': in_transit,
                'delivered': delivered,
                'alerts': alerts,
            },
        }

    def get_package_detail(self, identifier: str) -> dict[str, Any]:
        ident = (identifier or '').strip()
        if not ident:
            raise PackageError(404, 'Package not found.')
        with self._connect() as conn:
            row = conn.execute(
                'SELECT * FROM relief_packages WHERE LOWER(tracking_id) = ? OR qr_token = ? LIMIT 1',
                (ident.lower(), ident),
            ).fetchone()
            if row is None:
                raise PackageError(404, f'Package "{identifier}" not found.')
            tid = row['tracking_id']
            hist = conn.execute(
                'SELECT * FROM package_history WHERE tracking_id = ? ORDER BY timestamp ASC',
                (tid,),
            ).fetchall()
            dists = conn.execute(
                'SELECT * FROM package_distributions WHERE tracking_id = ? ORDER BY timestamp DESC',
                (tid,),
            ).fetchall()
            return {
                'package': _row_to_package(row),
                'history': [_row_to_history(h) for h in hist],
                'distributions': [_row_to_distribution(d) for d in dists],
            }

    def scan_qr(self, raw_code: str) -> dict[str, Any]:
        tracking_id, token = parse_qr_code(raw_code)
        if not tracking_id and not token:
            raise PackageError(400, 'QR code or Tracking ID is required.')
        with self._connect() as conn:
            row = None
            if tracking_id:
                row = conn.execute(
                    'SELECT * FROM relief_packages WHERE LOWER(tracking_id) = ? LIMIT 1',
                    (tracking_id.lower(),),
                ).fetchone()
            if row is None and token:
                row = conn.execute(
                    'SELECT * FROM relief_packages WHERE qr_token = ? LIMIT 1',
                    (token,),
                ).fetchone()
            if row is None:
                raise PackageError(404, 'Invalid or unrecognized QR code.')
            if token and tracking_id and row['qr_token'] != token:
                raise PackageError(403, 'QR verification token mismatch.')
            tid = row['tracking_id']
            hist = conn.execute(
                'SELECT * FROM package_history WHERE tracking_id = ? ORDER BY timestamp ASC',
                (tid,),
            ).fetchall()
            dists = conn.execute(
                'SELECT * FROM package_distributions WHERE tracking_id = ? ORDER BY timestamp DESC',
                (tid,),
            ).fetchall()
            return {
                'package': _row_to_package(row),
                'history': [_row_to_history(h) for h in hist],
                'distributions': [_row_to_distribution(d) for d in dists],
            }

    def create_package(self, payload: dict[str, Any]) -> dict[str, Any]:
        try:
            norm_role = normalize_role(payload.get('registeredRole', 'admin'))
        except ValueError as exc:
            raise PackageError(400, str(exc)) from exc
        if norm_role not in ('admin', 'warehouseManager'):
            raise PackageError(
                403,
                'Only Admin or Warehouse Manager roles can register relief packages.',
            )

        item_name = (payload.get('itemName') or '').strip()
        unit = (payload.get('unit') or '').strip() or 'units'
        warehouse = (payload.get('sourceWarehouse') or '').strip()
        camp = (payload.get('destinationCamp') or '').strip()
        donor = (payload.get('donorName') or '').strip() or 'Disaster Relief Donor'
        volunteer = (payload.get('assignedVolunteer') or '').strip() or 'Unassigned'
        category = (payload.get('category') or 'other').strip()
        priority = (payload.get('priority') or 'normal').strip().lower()
        instructions = (payload.get('instructions') or '').strip()
        registered_by = (payload.get('registeredBy') or 'Operator').strip() or 'Operator'
        linked_beacon_id = (payload.get('linkedBeaconId') or '').strip() or None

        try:
            quantity = int(payload.get('quantity', 0))
        except (TypeError, ValueError) as exc:
            raise PackageError(400, 'Quantity must be a positive integer.') from exc
        if not item_name or quantity <= 0 or not warehouse or not camp:
            raise PackageError(
                400,
                'itemName, positive quantity, sourceWarehouse, and destinationCamp are required.',
            )
        if priority not in ('normal', 'high', 'emergency'):
            raise PackageError(400, 'priority must be normal, high, or emergency.')

        weight_kg = payload.get('weightKg')
        if weight_kg is not None:
            try:
                weight_kg = float(weight_kg)
                if weight_kg < 0:
                    raise ValueError()
            except (TypeError, ValueError) as exc:
                raise PackageError(400, 'weightKg must be non-negative.') from exc

        now = _now_ms()
        with self._connect(write=True) as conn:
            tracking_id = self._next_tracking_id(conn)
            qr_token = f'RT-{uuid.uuid4().hex[:12].upper()}'
            conn.execute(
                '''
                INSERT INTO relief_packages (
                    tracking_id, qr_token, item_name, category, quantity, unit, weight_kg,
                    source_warehouse, destination_camp, donor_name, assigned_volunteer,
                    priority, current_status, instructions, registered_at, updated_at,
                    linked_beacon_id
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'Registered', ?, ?, ?, ?)
                ''',
                (
                    tracking_id, qr_token, item_name, category, quantity, unit, weight_kg,
                    warehouse, camp, donor, volunteer, priority, instructions, now, now,
                    linked_beacon_id,
                ),
            )
            hist_id = str(uuid.uuid4())
            notes = (
                f'Registered at {warehouse} for {camp}'
                + (' (SOS Dispatch)' if linked_beacon_id else '')
            )
            conn.execute(
                '''
                INSERT INTO package_history (
                    id, tracking_id, previous_status, new_status,
                    updated_by, updated_role, notes, timestamp
                ) VALUES (?, ?, NULL, 'Registered', ?, ?, ?, ?)
                ''',
                (hist_id, tracking_id, registered_by, ROLE_LABELS[norm_role], notes, now),
            )

        return self.get_package_detail(tracking_id)

    def transition_status(self, identifier: str, payload: dict[str, Any]) -> dict[str, Any]:
        new_status = (payload.get('newStatus') or '').strip()
        updated_by = (payload.get('updatedBy') or 'Operator').strip() or 'Operator'
        notes = (payload.get('notes') or '').strip()
        assign_volunteer = payload.get('assignVolunteer')
        lat = payload.get('latitude')
        lng = payload.get('longitude')
        if (lat is not None) ^ (lng is not None):
            raise PackageError(400, 'Both latitude and longitude must be provided together.')
        if lat is not None and lng is not None:
            try:
                lat = float(lat)
                lng = float(lng)
                if not (-90 <= lat <= 90 and -180 <= lng <= 180):
                    raise ValueError()
            except (TypeError, ValueError) as exc:
                raise PackageError(400, 'Invalid latitude/longitude coordinates.') from exc

        try:
            norm_role = normalize_role(payload.get('role', 'admin'))
        except ValueError as exc:
            raise PackageError(400, str(exc)) from exc

        now = _now_ms()
        with self._connect(write=True) as conn:
            row = conn.execute(
                'SELECT * FROM relief_packages WHERE LOWER(tracking_id) = ? LIMIT 1',
                (identifier.strip().lower(),),
            ).fetchone()
            if row is None:
                raise PackageError(404, f'Package "{identifier}" not found.')

            has_conf = row['confirmed_at'] is not None and row['received_quantity'] is not None
            ok, code, err = validate_transition(
                current_status=row['current_status'],
                new_status=new_status,
                role=norm_role,
                has_confirmation=has_conf,
            )
            if not ok:
                raise PackageError(code, err or 'Invalid status transition.')

            conn.execute(
                '''
                UPDATE relief_packages SET
                    current_status = ?,
                    assigned_volunteer = COALESCE(?, assigned_volunteer),
                    updated_at = ?,
                    latest_lat = COALESCE(?, latest_lat),
                    latest_lng = COALESCE(?, latest_lng),
                    latest_location_at = CASE WHEN ? IS NOT NULL THEN ? ELSE latest_location_at END
                WHERE tracking_id = ?
                ''',
                (
                    new_status,
                    assign_volunteer.strip() if isinstance(assign_volunteer, str) and assign_volunteer.strip() else None,
                    now,
                    lat,
                    lng,
                    lat,
                    now,
                    row['tracking_id'],
                ),
            )
            conn.execute(
                '''
                INSERT INTO package_history (
                    id, tracking_id, previous_status, new_status, updated_by, updated_role,
                    latitude, longitude, notes, timestamp
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ''',
                (
                    str(uuid.uuid4()),
                    row['tracking_id'],
                    row['current_status'],
                    new_status,
                    updated_by,
                    ROLE_LABELS[norm_role],
                    lat,
                    lng,
                    notes,
                    now,
                ),
            )
        return self.get_package_detail(identifier)

    def confirm_delivery(self, identifier: str, payload: dict[str, Any]) -> dict[str, Any]:
        try:
            norm_role = normalize_role(payload.get('role', 'admin'))
        except ValueError as exc:
            raise PackageError(400, str(exc)) from exc
        if norm_role not in ('admin', 'reliefCampManager'):
            raise PackageError(
                403,
                'Only Relief Camp Managers or Admins can confirm package delivery.',
            )

        confirmed_by = (payload.get('confirmedBy') or 'Camp Manager').strip() or 'Camp Manager'
        remarks = (payload.get('remarks') or '').strip()
        try:
            received = int(payload.get('receivedQuantity'))
            damaged = int(payload.get('damagedQuantity', 0))
            missing = int(payload.get('missingQuantity', 0))
        except (TypeError, ValueError) as exc:
            raise PackageError(400, 'Quantities must be valid integers.') from exc

        if received < 0 or damaged < 0 or missing < 0:
            raise PackageError(400, 'Quantities cannot be negative.')

        now = _now_ms()
        with self._connect(write=True) as conn:
            row = conn.execute(
                'SELECT * FROM relief_packages WHERE LOWER(tracking_id) = ? LIMIT 1',
                (identifier.strip().lower(),),
            ).fetchone()
            if row is None:
                raise PackageError(404, f'Package "{identifier}" not found.')
            if row['confirmed_at'] is not None and row['received_quantity'] is not None:
                raise PackageError(
                    409,
                    f"Duplicate delivery confirmation rejected: {row['tracking_id']} is already confirmed.",
                )
            if row['current_status'] not in (
                'Picked Up',
                'In Transit',
                'Delivery Delayed',
                'Reached Destination',
            ):
                raise PackageError(
                    400,
                    f"Package cannot be confirmed from \"{row['current_status']}\" status.",
                )
            dispatched = row['quantity']
            if received + damaged + missing > dispatched:
                raise PackageError(
                    400,
                    f'Received + Damaged + Missing cannot exceed dispatched quantity ({dispatched}).',
                )
            total_missing = missing + (dispatched - (received + damaged + missing))
            target_status = 'Damaged' if (received == 0 and damaged > 0) else 'Delivered'

            conn.execute(
                '''
                UPDATE relief_packages SET
                    current_status = ?,
                    updated_at = ?,
                    received_quantity = ?,
                    damaged_quantity = ?,
                    missing_quantity = ?,
                    confirmed_by = ?,
                    confirmed_at = ?,
                    confirmation_remarks = ?
                WHERE tracking_id = ?
                ''',
                (
                    target_status,
                    now,
                    received,
                    damaged,
                    total_missing,
                    confirmed_by,
                    now,
                    remarks,
                    row['tracking_id'],
                ),
            )
            notes = (
                f"Confirmed {received}/{dispatched} {row['unit']} at {row['destination_camp']}"
                + (f' ({damaged} damaged)' if damaged > 0 else '')
                + (f' ({total_missing} missing)' if total_missing > 0 else '')
                + (f' — {remarks}' if remarks else '')
            )
            conn.execute(
                '''
                INSERT INTO package_history (
                    id, tracking_id, previous_status, new_status, updated_by, updated_role,
                    notes, timestamp
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                ''',
                (
                    str(uuid.uuid4()),
                    row['tracking_id'],
                    row['current_status'],
                    target_status,
                    confirmed_by,
                    ROLE_LABELS[norm_role],
                    notes,
                    now,
                ),
            )
        return self.get_package_detail(identifier)

    def record_distribution(self, identifier: str, payload: dict[str, Any]) -> dict[str, Any]:
        try:
            norm_role = normalize_role(payload.get('role', 'admin'))
        except ValueError as exc:
            raise PackageError(400, str(exc)) from exc
        if norm_role not in ('admin', 'reliefCampManager'):
            raise PackageError(
                403,
                'Only Relief Camp Managers or Admins can record supply distribution.',
            )

        recorded_by = (payload.get('recordedBy') or 'Camp Manager').strip() or 'Camp Manager'
        remarks = (payload.get('remarks') or '').strip()
        try:
            qty_dist = int(payload.get('quantityDistributed', 0))
            beneficiaries = int(payload.get('beneficiariesCount', 0))
        except (TypeError, ValueError) as exc:
            raise PackageError(400, 'Distribution quantities must be integers.') from exc

        if qty_dist <= 0:
            raise PackageError(400, 'quantityDistributed must be greater than 0.')
        if beneficiaries < 0:
            raise PackageError(400, 'beneficiariesCount cannot be negative.')

        now = _now_ms()
        with self._connect(write=True) as conn:
            row = conn.execute(
                'SELECT * FROM relief_packages WHERE LOWER(tracking_id) = ? LIMIT 1',
                (identifier.strip().lower(),),
            ).fetchone()
            if row is None:
                raise PackageError(404, f'Package "{identifier}" not found.')
            if row['confirmed_at'] is None or row['received_quantity'] is None:
                raise PackageError(
                    400,
                    'Package delivery must be confirmed before recording distribution.',
                )

            available = max(0, row['received_quantity'] - (row['distributed_quantity'] or 0))
            if qty_dist > available:
                raise PackageError(
                    400,
                    f"Insufficient stock: cannot distribute {qty_dist} {row['unit']}; only {available} {row['unit']} remaining.",
                )

            new_distributed = (row['distributed_quantity'] or 0) + qty_dist
            new_remaining = available - qty_dist
            completed = new_remaining == 0
            next_status = 'Distribution Completed' if completed else row['current_status']

            conn.execute(
                '''
                UPDATE relief_packages SET
                    distributed_quantity = ?,
                    current_status = ?,
                    updated_at = ?
                WHERE tracking_id = ?
                ''',
                (new_distributed, next_status, now, row['tracking_id']),
            )
            conn.execute(
                '''
                INSERT INTO package_distributions (
                    id, tracking_id, quantity_distributed, remaining_stock,
                    beneficiaries_count, camp_name, recorded_by, remarks, timestamp
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                ''',
                (
                    str(uuid.uuid4()),
                    row['tracking_id'],
                    qty_dist,
                    new_remaining,
                    beneficiaries,
                    row['destination_camp'],
                    recorded_by,
                    remarks,
                    now,
                ),
            )
            if completed and row['current_status'] != 'Distribution Completed':
                conn.execute(
                    '''
                    INSERT INTO package_history (
                        id, tracking_id, previous_status, new_status, updated_by, updated_role,
                        notes, timestamp
                    ) VALUES (?, ?, ?, 'Distribution Completed', ?, ?, ?, ?)
                    ''',
                    (
                        str(uuid.uuid4()),
                        row['tracking_id'],
                        row['current_status'],
                        recorded_by,
                        ROLE_LABELS[norm_role],
                        f"Full camp stock distributed ({new_distributed} {row['unit']}).",
                        now,
                    ),
                )
        return self.get_package_detail(identifier)

    def upsert_sync(
        self,
        package: dict[str, Any],
        history_events: list[dict[str, Any]] | None = None,
        distribution_events: list[dict[str, Any]] | None = None,
    ) -> dict[str, Any]:
        tid = (package.get('trackingId') or '').strip()
        if not tid or not package.get('qrToken'):
            raise PackageError(400, 'trackingId and qrToken are required for sync.')

        params = (
            package['qrToken'],
            package['itemName'],
            package.get('category', 'other'),
            int(package['quantity']),
            package.get('unit', 'units'),
            package.get('weightKg'),
            package['sourceWarehouse'],
            package['destinationCamp'],
            package.get('donorName', 'Disaster Relief Donor'),
            package.get('assignedVolunteer', 'Unassigned'),
            package.get('priority', 'normal'),
            package.get('currentStatus', 'Registered'),
            package.get('instructions', ''),
            int(package['registeredAt']),
            int(package['updatedAt']),
            package.get('latestLat'),
            package.get('latestLng'),
            package.get('latestLocationAt'),
            package.get('receivedQuantity'),
            int(package.get('damagedQuantity', 0) or 0),
            int(package.get('missingQuantity', 0) or 0),
            package.get('confirmedBy'),
            package.get('confirmedAt'),
            package.get('confirmationRemarks'),
            int(package.get('distributedQuantity', 0) or 0),
            package.get('linkedBeaconId'),
        )

        with self._connect(write=True) as conn:
            existing = conn.execute(
                'SELECT updated_at FROM relief_packages WHERE tracking_id = ? LIMIT 1',
                (tid,),
            ).fetchone()
            if existing is None:
                conn.execute(
                    '''
                    INSERT INTO relief_packages (
                        tracking_id, qr_token, item_name, category, quantity, unit, weight_kg,
                        source_warehouse, destination_camp, donor_name, assigned_volunteer,
                        priority, current_status, instructions, registered_at, updated_at,
                        latest_lat, latest_lng, latest_location_at, received_quantity,
                        damaged_quantity, missing_quantity, confirmed_by, confirmed_at,
                        confirmation_remarks, distributed_quantity, linked_beacon_id
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    ''',
                    (tid, *params),
                )
            elif int(package['updatedAt']) >= int(existing['updated_at']):
                conn.execute(
                    '''
                    UPDATE relief_packages SET
                        qr_token = ?, item_name = ?, category = ?, quantity = ?, unit = ?,
                        weight_kg = ?, source_warehouse = ?, destination_camp = ?,
                        donor_name = ?, assigned_volunteer = ?, priority = ?,
                        current_status = ?, instructions = ?, registered_at = ?,
                        updated_at = ?, latest_lat = ?, latest_lng = ?,
                        latest_location_at = ?, received_quantity = ?,
                        damaged_quantity = ?, missing_quantity = ?, confirmed_by = ?,
                        confirmed_at = ?, confirmation_remarks = ?,
                        distributed_quantity = ?, linked_beacon_id = ?
                    WHERE tracking_id = ?
                    ''',
                    (*params, tid),
                )

            for ev in history_events or []:
                conn.execute(
                    '''
                    INSERT OR IGNORE INTO package_history (
                        id, tracking_id, previous_status, new_status, updated_by,
                        updated_role, latitude, longitude, notes, timestamp
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    ''',
                    (
                        ev['id'],
                        ev['trackingId'],
                        ev.get('previousStatus'),
                        ev['newStatus'],
                        ev['updatedBy'],
                        ev['updatedRole'],
                        ev.get('latitude'),
                        ev.get('longitude'),
                        ev.get('notes', ''),
                        int(ev['timestamp']),
                    ),
                )

            for dist in distribution_events or []:
                conn.execute(
                    '''
                    INSERT OR IGNORE INTO package_distributions (
                        id, tracking_id, quantity_distributed, remaining_stock,
                        beneficiaries_count, camp_name, recorded_by, remarks, timestamp
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                    ''',
                    (
                        dist['id'],
                        dist['trackingId'],
                        int(dist['quantityDistributed']),
                        int(dist['remainingStock']),
                        int(dist.get('beneficiariesCount', 0) or 0),
                        dist['campName'],
                        dist['recordedBy'],
                        dist.get('remarks', ''),
                        int(dist['timestamp']),
                    ),
                )

        return self.get_package_detail(tid)
