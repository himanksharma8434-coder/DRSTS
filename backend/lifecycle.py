"""Strict package delivery lifecycle and role-based access rules."""

PRIMARY_STEPS = [
    'Registered',
    'Ready for Pickup',
    'Picked Up',
    'In Transit',
    'Reached Destination',
    'Delivered',
    'Distribution Completed',
]

EXCEPTION_STATUSES = [
    'Delivery Delayed',
    'Damaged',
    'Missing',
    'Delivery Failed',
    'Returned to Warehouse',
]

ALL_STATUSES = PRIMARY_STEPS + EXCEPTION_STATUSES

VALID_TRANSITIONS: dict[str, set[str]] = {
    'Registered': {'Ready for Pickup', 'Damaged', 'Missing'},
    'Ready for Pickup': {'Picked Up', 'Delivery Delayed', 'Damaged', 'Missing'},
    'Picked Up': {
        'In Transit',
        'Delivery Delayed',
        'Damaged',
        'Missing',
        'Delivery Failed',
        'Returned to Warehouse',
    },
    'In Transit': {
        'Reached Destination',
        'Delivery Delayed',
        'Damaged',
        'Missing',
        'Delivery Failed',
        'Returned to Warehouse',
    },
    'Delivery Delayed': {
        'In Transit',
        'Reached Destination',
        'Delivery Failed',
        'Returned to Warehouse',
        'Damaged',
        'Missing',
    },
    'Delivery Failed': {
        'In Transit',
        'Returned to Warehouse',
        'Damaged',
        'Missing',
    },
    'Reached Destination': {
        'Delivered',
        'Damaged',
        'Missing',
        'Delivery Failed',
        'Returned to Warehouse',
    },
    'Delivered': {'Distribution Completed', 'Damaged'},
    'Returned to Warehouse': {'Ready for Pickup', 'Damaged'},
    'Damaged': {'Ready for Pickup', 'Returned to Warehouse'},
    'Missing': {'Ready for Pickup', 'Returned to Warehouse'},
    'Distribution Completed': set(),
}

ROLE_ALIASES = {
    'admin': 'admin',
    'warehousemanager': 'warehouseManager',
    'warehouse': 'warehouseManager',
    'warehouse_manager': 'warehouseManager',
    'deliveryvolunteer': 'deliveryVolunteer',
    'volunteer': 'deliveryVolunteer',
    'delivery_volunteer': 'deliveryVolunteer',
    'reliefcampmanager': 'reliefCampManager',
    'camp mgr': 'reliefCampManager',
    'campmgr': 'reliefCampManager',
    'relief_camp_manager': 'reliefCampManager',
}

ROLE_ALLOWED_TARGETS: dict[str, set[str]] = {
    'admin': set(ALL_STATUSES),
    'warehouseManager': {
        'Registered',
        'Ready for Pickup',
        'Returned to Warehouse',
        'Damaged',
        'Missing',
    },
    'deliveryVolunteer': {
        'Picked Up',
        'In Transit',
        'Reached Destination',
        'Delivery Delayed',
        'Damaged',
        'Missing',
        'Delivery Failed',
        'Returned to Warehouse',
    },
    'reliefCampManager': {
        'Reached Destination',
        'Delivered',
        'Distribution Completed',
        'Damaged',
        'Missing',
    },
}

ROLE_LABELS = {
    'admin': 'Admin',
    'warehouseManager': 'Warehouse',
    'deliveryVolunteer': 'Volunteer',
    'reliefCampManager': 'Camp Mgr',
}


def normalize_role(raw_role: str | None) -> str:
    key = (raw_role or 'admin').strip().lower()
    if key in ROLE_ALIASES:
        return ROLE_ALIASES[key]
    raise ValueError(f'Unsupported role "{raw_role}".')


def validate_transition(
    *,
    current_status: str,
    new_status: str,
    role: str,
    has_confirmation: bool,
) -> tuple[bool, int, str | None]:
    if new_status not in ALL_STATUSES:
        return False, 400, f'Unknown package status "{new_status}".'
    if current_status == new_status:
        return False, 400, f'Package is already in "{new_status}" status.'
    if new_status not in VALID_TRANSITIONS.get(current_status, set()):
        return False, 400, f'Invalid transition from "{current_status}" to "{new_status}".'
    norm_role = normalize_role(role)
    if new_status not in ROLE_ALLOWED_TARGETS.get(norm_role, set()):
        return (
            False,
            403,
            f'Role "{ROLE_LABELS[norm_role]}" is not permitted to set status "{new_status}".',
        )
    if new_status == 'Delivered' and not has_confirmation:
        return (
            False,
            400,
            'Use Delivery Confirmation to verify received quantity before marking Delivered.',
        )
    return True, 200, None
