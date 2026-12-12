"""FastAPI REST API backend for bitmsg Relief Package Tracking."""

import os
from pathlib import Path
from typing import Any

from fastapi import FastAPI, Query, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from pydantic import BaseModel, Field

from .database import DEFAULT_DB_PATH, PackageError, PackageStore


class CreatePackageRequest(BaseModel):
    itemName: str
    category: str = 'other'
    quantity: int
    unit: str = 'units'
    weightKg: float | None = None
    sourceWarehouse: str
    destinationCamp: str
    donorName: str = 'Disaster Relief Donor'
    assignedVolunteer: str = 'Unassigned'
    priority: str = 'normal'
    instructions: str = ''
    linkedBeaconId: str | None = None
    registeredBy: str = 'Operator'
    registeredRole: str = 'admin'


class TransitionStatusRequest(BaseModel):
    newStatus: str
    role: str = 'admin'
    updatedBy: str = 'Operator'
    notes: str = ''
    latitude: float | None = None
    longitude: float | None = None
    assignVolunteer: str | None = None


class ConfirmDeliveryRequest(BaseModel):
    role: str = 'reliefCampManager'
    confirmedBy: str = 'Camp Manager'
    receivedQuantity: int
    damagedQuantity: int = 0
    missingQuantity: int = 0
    remarks: str = ''


class DistributeRequest(BaseModel):
    role: str = 'reliefCampManager'
    recordedBy: str = 'Camp Manager'
    quantityDistributed: int
    beneficiariesCount: int = 0
    remarks: str = ''


class SyncPackageRequest(BaseModel):
    package: dict[str, Any]
    historyEvents: list[dict[str, Any]] = Field(default_factory=list)
    distributionEvents: list[dict[str, Any]] = Field(default_factory=list)


def create_app(db_path: str | Path | None = None) -> FastAPI:
    resolved_db = db_path or os.environ.get('BITMSG_DB_PATH') or DEFAULT_DB_PATH
    store = PackageStore(resolved_db)

    application = FastAPI(
        title='bitmsg Relief Package Backend',
        description='Real-time REST & offline-sync API for bitmsg disaster relief packages.',
        version='1.0.0',
    )

    application.add_middleware(
        CORSMiddleware,
        allow_origins=['*'],
        allow_credentials=False,
        allow_methods=['*'],
        allow_headers=['*'],
    )

    @application.exception_handler(PackageError)
    async def handle_package_error(_: Request, exc: PackageError) -> JSONResponse:
        return JSONResponse(status_code=exc.status_code, content={'error': exc.message})

    @application.get('/health')
    def health() -> dict[str, Any]:
        return store.health()

    @application.get('/api/packages')
    def list_packages(
        q: str | None = Query(default=None),
        status: str | None = Query(default=None),
        linked_beacon_id: str | None = Query(default=None),
        include_details: bool = Query(default=False),
    ) -> dict[str, Any]:
        return store.list_packages(
            q=q,
            status=status,
            linked_beacon_id=linked_beacon_id,
            include_details=include_details,
        )

    @application.post('/api/packages', status_code=201)
    def create_package(body: CreatePackageRequest) -> dict[str, Any]:
        return store.create_package(body.model_dump())

    @application.get('/api/packages/scan')
    def scan_qr(code: str = Query(..., min_length=1)) -> dict[str, Any]:
        return store.scan_qr(code)

    @application.post('/api/packages/sync')
    def sync_package(body: SyncPackageRequest) -> dict[str, Any]:
        detail = store.upsert_sync(
            body.package,
            history_events=body.historyEvents,
            distribution_events=body.distributionEvents,
        )
        return {'synced': True, **detail}

    @application.get('/api/packages/{identifier}')
    def get_package(identifier: str) -> dict[str, Any]:
        return store.get_package_detail(identifier)

    @application.patch('/api/packages/{identifier}/status')
    def update_status(
        identifier: str,
        body: TransitionStatusRequest,
    ) -> dict[str, Any]:
        return store.transition_status(identifier, body.model_dump())

    @application.post('/api/packages/{identifier}/confirm-delivery')
    def confirm_delivery(
        identifier: str,
        body: ConfirmDeliveryRequest,
    ) -> dict[str, Any]:
        return store.confirm_delivery(identifier, body.model_dump())

    @application.post('/api/packages/{identifier}/distribute')
    def distribute(identifier: str, body: DistributeRequest) -> dict[str, Any]:
        return store.record_distribution(identifier, body.model_dump())

    return application


app = create_app()
