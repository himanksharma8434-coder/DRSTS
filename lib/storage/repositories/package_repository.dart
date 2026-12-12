import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../protocol/models/crisis_supply_payload.dart';
import '../../protocol/models/relief_package.dart';
import '../database_helper.dart';

/// Transactional SQLite repository for offline relief package tracking.
class PackageRepository {
  final DatabaseHelper _dbHelper;

  PackageRepository(this._dbHelper);

  Future<String> _generateNextTrackingId(Transaction txn) async {
    final year = DateTime.now().year;
    final prefix = 'PKG-$year-';
    final rows = await txn.query(
      'relief_packages',
      columns: ['trackingId'],
      where: 'trackingId LIKE ?',
      whereArgs: ['$prefix%'],
    );
    var maxSeq = 0;
    for (final row in rows) {
      final id = (row['trackingId'] as String?) ?? '';
      final tail = id.split('-').last;
      final parsed = int.tryParse(tail);
      if (parsed != null && parsed > maxSeq) {
        maxSeq = parsed;
      }
    }
    final nextSeq = (maxSeq + 1).toString().padLeft(3, '0');
    return '$prefix$nextSeq';
  }

  Future<({ReliefPackage package, PackageTrackingEvent event})> createPackage({
    required String itemName,
    required DisasterSupplyCategory category,
    required int quantity,
    required String unit,
    double? weightKg,
    required String sourceWarehouse,
    required String destinationCamp,
    required String donorName,
    String assignedVolunteer = 'Unassigned',
    PackagePriority priority = PackagePriority.normal,
    String instructions = '',
    String? linkedBeaconId,
    required String registeredBy,
    required ReliefUserRole registeredRole,
  }) async {
    if (itemName.trim().isEmpty) {
      throw ArgumentError('Item name is required.');
    }
    if (quantity <= 0) {
      throw ArgumentError('Quantity must be greater than 0.');
    }
    if (sourceWarehouse.trim().isEmpty || destinationCamp.trim().isEmpty) {
      throw ArgumentError('Source warehouse and destination camp are required.');
    }

    final db = await _dbHelper.database;
    final now = DateTime.now().millisecondsSinceEpoch;

    return await db.transaction((txn) async {
      final trackingId = await _generateNextTrackingId(txn);
      final qrToken = 'RT-${const Uuid().v4().substring(0, 12).toUpperCase()}';

      final cleanBeaconId =
          linkedBeaconId?.trim().isEmpty == true ? null : linkedBeaconId?.trim();

      final pkg = ReliefPackage(
        trackingId: trackingId,
        qrToken: qrToken,
        itemName: itemName.trim(),
        category: category,
        quantity: quantity,
        unit: unit.trim().isEmpty ? 'units' : unit.trim(),
        weightKg: weightKg,
        sourceWarehouse: sourceWarehouse.trim(),
        destinationCamp: destinationCamp.trim(),
        donorName: donorName.trim().isEmpty ? 'Disaster Relief Donor' : donorName.trim(),
        assignedVolunteer:
            assignedVolunteer.trim().isEmpty ? 'Unassigned' : assignedVolunteer.trim(),
        priority: priority,
        currentStatus: PackageStatus.registered,
        instructions: instructions.trim(),
        registeredAt: now,
        updatedAt: now,
        linkedBeaconId: cleanBeaconId,
      );

      final initialEvent = PackageTrackingEvent.create(
        trackingId: trackingId,
        previousStatus: null,
        newStatus: PackageStatus.registered.label,
        updatedBy: registeredBy,
        updatedRole: registeredRole.label,
        notes: cleanBeaconId != null
            ? 'Registered at ${pkg.sourceWarehouse} for ${pkg.destinationCamp} (SOS Dispatch)'
            : 'Registered at ${pkg.sourceWarehouse} for ${pkg.destinationCamp}',
        timestamp: now,
      );

      await txn.insert('relief_packages', pkg.toMap());
      await txn.insert('package_history', initialEvent.toMap());

      return (package: pkg, event: initialEvent);
    });
  }

  Future<List<ReliefPackage>> getAllPackages({
    String? searchQuery,
    PackageStatus? statusFilter,
  }) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'relief_packages',
      orderBy: 'updatedAt DESC',
    );
    var list = rows.map(ReliefPackage.fromMap).toList();
    if (statusFilter != null) {
      list = list.where((p) => p.currentStatus == statusFilter).toList();
    }
    if (searchQuery != null && searchQuery.trim().isNotEmpty) {
      final q = searchQuery.trim().toLowerCase();
      list = list.where((p) {
        return p.trackingId.toLowerCase().contains(q) ||
            p.itemName.toLowerCase().contains(q) ||
            p.destinationCamp.toLowerCase().contains(q) ||
            p.assignedVolunteer.toLowerCase().contains(q);
      }).toList();
    }
    return list;
  }

  Future<List<ReliefPackage>> getPackagesForBeacon(String beaconId) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'relief_packages',
      where: 'linkedBeaconId = ?',
      whereArgs: [beaconId.trim()],
      orderBy: 'updatedAt DESC',
    );
    return rows.map(ReliefPackage.fromMap).toList();
  }

  Future<ReliefPackage?> getByTrackingId(String trackingId) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'relief_packages',
      where: 'LOWER(trackingId) = ?',
      whereArgs: [trackingId.trim().toLowerCase()],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return ReliefPackage.fromMap(rows.first);
  }

  Future<ReliefPackage?> lookupByQr(String rawCode) async {
    final parsed = PackageMeshSyncPayload.parseQrCode(rawCode);
    final db = await _dbHelper.database;

    ReliefPackage? pkg;
    if (parsed.trackingId != null) {
      final rows = await db.query(
        'relief_packages',
        where: 'LOWER(trackingId) = ?',
        whereArgs: [parsed.trackingId!.toLowerCase()],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        pkg = ReliefPackage.fromMap(rows.first);
      }
    }
    if (pkg == null && parsed.token != null) {
      final rows = await db.query(
        'relief_packages',
        where: 'qrToken = ?',
        whereArgs: [parsed.token],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        pkg = ReliefPackage.fromMap(rows.first);
      }
    }
    if (pkg == null) return null;

    if (parsed.token != null &&
        parsed.trackingId != null &&
        pkg.qrToken != parsed.token) {
      throw StateError('QR verification token mismatch.');
    }
    return pkg;
  }

  Future<List<PackageTrackingEvent>> getHistory(String trackingId) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'package_history',
      where: 'LOWER(trackingId) = ?',
      whereArgs: [trackingId.trim().toLowerCase()],
      orderBy: 'timestamp ASC',
    );
    return rows.map(PackageTrackingEvent.fromMap).toList();
  }

  Future<List<PackageDistributionEvent>> getDistributions(
    String trackingId,
  ) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'package_distributions',
      where: 'LOWER(trackingId) = ?',
      whereArgs: [trackingId.trim().toLowerCase()],
      orderBy: 'timestamp DESC',
    );
    return rows.map(PackageDistributionEvent.fromMap).toList();
  }

  Future<({ReliefPackage package, PackageTrackingEvent event})> transitionStatus({
    required String trackingId,
    required PackageStatus newStatus,
    required ReliefUserRole role,
    required String updatedBy,
    String notes = '',
    double? latitude,
    double? longitude,
    String? assignVolunteer,
  }) async {
    final db = await _dbHelper.database;
    final now = DateTime.now().millisecondsSinceEpoch;

    return await db.transaction((txn) async {
      final rows = await txn.query(
        'relief_packages',
        where: 'LOWER(trackingId) = ?',
        whereArgs: [trackingId.trim().toLowerCase()],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw StateError('Package "$trackingId" not found.');
      }

      final currentPkg = ReliefPackage.fromMap(rows.first);
      final error = PackageLifecycle.validateTransition(
        current: currentPkg.currentStatus,
        next: newStatus,
        role: role,
        hasConfirmation: currentPkg.isConfirmed,
      );
      if (error != null) {
        throw StateError(error);
      }

      final updatedPkg = currentPkg.copyWith(
        currentStatus: newStatus,
        assignedVolunteer: assignVolunteer ?? currentPkg.assignedVolunteer,
        updatedAt: now,
        latestLat: latitude ?? currentPkg.latestLat,
        latestLng: longitude ?? currentPkg.latestLng,
        latestLocationAt:
            (latitude != null && longitude != null) ? now : currentPkg.latestLocationAt,
      );

      final event = PackageTrackingEvent.create(
        trackingId: currentPkg.trackingId,
        previousStatus: currentPkg.currentStatus.label,
        newStatus: newStatus.label,
        updatedBy: updatedBy,
        updatedRole: role.label,
        latitude: latitude,
        longitude: longitude,
        notes: notes.trim(),
        timestamp: now,
      );

      await txn.update(
        'relief_packages',
        updatedPkg.toMap(),
        where: 'trackingId = ?',
        whereArgs: [currentPkg.trackingId],
      );
      await txn.insert('package_history', event.toMap());

      return (package: updatedPkg, event: event);
    });
  }

  Future<({ReliefPackage package, PackageTrackingEvent event})> confirmDelivery({
    required String trackingId,
    required ReliefUserRole role,
    required String confirmedBy,
    required int receivedQuantity,
    int damagedQuantity = 0,
    int missingQuantity = 0,
    String remarks = '',
  }) async {
    if (role != ReliefUserRole.admin &&
        role != ReliefUserRole.reliefCampManager) {
      throw StateError(
        'Only Relief Camp Managers or Admins can confirm package delivery.',
      );
    }

    final db = await _dbHelper.database;
    final now = DateTime.now().millisecondsSinceEpoch;

    return await db.transaction((txn) async {
      final rows = await txn.query(
        'relief_packages',
        where: 'LOWER(trackingId) = ?',
        whereArgs: [trackingId.trim().toLowerCase()],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw StateError('Package "$trackingId" not found.');
      }

      final currentPkg = ReliefPackage.fromMap(rows.first);
      if (currentPkg.isConfirmed) {
        throw StateError(
          'Duplicate delivery confirmation rejected: ${currentPkg.trackingId} is already confirmed.',
        );
      }

      if (currentPkg.currentStatus != PackageStatus.inTransit &&
          currentPkg.currentStatus != PackageStatus.deliveryDelayed &&
          currentPkg.currentStatus != PackageStatus.reachedDestination &&
          currentPkg.currentStatus != PackageStatus.pickedUp) {
        throw StateError(
          'Package cannot be confirmed from "${currentPkg.currentStatus.label}" status.',
        );
      }

      if (receivedQuantity < 0 || damagedQuantity < 0 || missingQuantity < 0) {
        throw ArgumentError('Quantities cannot be negative.');
      }
      if (receivedQuantity + damagedQuantity + missingQuantity >
          currentPkg.quantity) {
        throw ArgumentError(
          'Received + Damaged + Missing cannot exceed dispatched quantity (${currentPkg.quantity}).',
        );
      }

      final unaccounted = currentPkg.quantity -
          (receivedQuantity + damagedQuantity + missingQuantity);
      final totalMissing = missingQuantity + unaccounted;

      final targetStatus = (receivedQuantity == 0 && damagedQuantity > 0)
          ? PackageStatus.damaged
          : PackageStatus.delivered;

      final updatedPkg = currentPkg.copyWith(
        currentStatus: targetStatus,
        updatedAt: now,
        receivedQuantity: receivedQuantity,
        damagedQuantity: damagedQuantity,
        missingQuantity: totalMissing,
        confirmedBy: confirmedBy,
        confirmedAt: now,
        confirmationRemarks: remarks.trim(),
      );

      final event = PackageTrackingEvent.create(
        trackingId: currentPkg.trackingId,
        previousStatus: currentPkg.currentStatus.label,
        newStatus: targetStatus.label,
        updatedBy: confirmedBy,
        updatedRole: role.label,
        notes:
            'Confirmed $receivedQuantity/${currentPkg.quantity} ${currentPkg.unit} at ${currentPkg.destinationCamp}'
            '${damagedQuantity > 0 ? ' ($damagedQuantity damaged)' : ''}'
            '${totalMissing > 0 ? ' ($totalMissing missing)' : ''}'
            '${remarks.trim().isNotEmpty ? ' — ${remarks.trim()}' : ''}',
        timestamp: now,
      );

      await txn.update(
        'relief_packages',
        updatedPkg.toMap(),
        where: 'trackingId = ?',
        whereArgs: [currentPkg.trackingId],
      );
      await txn.insert('package_history', event.toMap());

      return (package: updatedPkg, event: event);
    });
  }

  Future<({
    ReliefPackage package,
    PackageDistributionEvent distribution,
    PackageTrackingEvent? statusEvent,
  })> recordDistribution({
    required String trackingId,
    required ReliefUserRole role,
    required String recordedBy,
    required int quantityDistributed,
    int beneficiariesCount = 0,
    String remarks = '',
  }) async {
    if (role != ReliefUserRole.admin &&
        role != ReliefUserRole.reliefCampManager) {
      throw StateError(
        'Only Relief Camp Managers or Admins can record supply distribution.',
      );
    }
    if (quantityDistributed <= 0) {
      throw ArgumentError('Distributed quantity must be greater than 0.');
    }
    if (beneficiariesCount < 0) {
      throw ArgumentError('Beneficiaries count cannot be negative.');
    }

    final db = await _dbHelper.database;
    final now = DateTime.now().millisecondsSinceEpoch;

    return await db.transaction((txn) async {
      final rows = await txn.query(
        'relief_packages',
        where: 'LOWER(trackingId) = ?',
        whereArgs: [trackingId.trim().toLowerCase()],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw StateError('Package "$trackingId" not found.');
      }

      final currentPkg = ReliefPackage.fromMap(rows.first);
      if (!currentPkg.isConfirmed) {
        throw StateError(
          'Package delivery must be confirmed before recording distribution.',
        );
      }

      final available = currentPkg.remainingStock;
      if (quantityDistributed > available) {
        throw StateError(
          'Insufficient stock: cannot distribute $quantityDistributed ${currentPkg.unit}; '
          'only $available ${currentPkg.unit} remaining.',
        );
      }

      final newDistributed = currentPkg.distributedQuantity + quantityDistributed;
      final newRemaining = available - quantityDistributed;
      final completed = newRemaining == 0;
      final nextStatus = completed
          ? PackageStatus.distributionCompleted
          : currentPkg.currentStatus;

      final updatedPkg = currentPkg.copyWith(
        distributedQuantity: newDistributed,
        currentStatus: nextStatus,
        updatedAt: now,
      );

      final distEvent = PackageDistributionEvent.create(
        trackingId: currentPkg.trackingId,
        quantityDistributed: quantityDistributed,
        remainingStock: newRemaining,
        beneficiariesCount: beneficiariesCount,
        campName: currentPkg.destinationCamp,
        recordedBy: recordedBy,
        remarks: remarks.trim(),
        timestamp: now,
      );

      PackageTrackingEvent? statusEvent;
      if (completed &&
          currentPkg.currentStatus != PackageStatus.distributionCompleted) {
        statusEvent = PackageTrackingEvent.create(
          trackingId: currentPkg.trackingId,
          previousStatus: currentPkg.currentStatus.label,
          newStatus: PackageStatus.distributionCompleted.label,
          updatedBy: recordedBy,
          updatedRole: role.label,
          notes: 'Full camp stock distributed ($newDistributed ${currentPkg.unit}).',
          timestamp: now,
        );
        await txn.insert('package_history', statusEvent.toMap());
      }

      await txn.update(
        'relief_packages',
        updatedPkg.toMap(),
        where: 'trackingId = ?',
        whereArgs: [currentPkg.trackingId],
      );
      await txn.insert('package_distributions', distEvent.toMap());

      return (
        package: updatedPkg,
        distribution: distEvent,
        statusEvent: statusEvent,
      );
    });
  }

  /// Applies an incoming `[PACKAGE_TRACK_V1]:` mesh sync update idempotently.
  Future<void> applyRemoteSync(PackageMeshSyncPayload sync) async {
    final db = await _dbHelper.database;
    await db.transaction((txn) async {
      final existingRows = await txn.query(
        'relief_packages',
        where: 'trackingId = ?',
        whereArgs: [sync.package.trackingId],
        limit: 1,
      );
      if (existingRows.isEmpty) {
        await txn.insert('relief_packages', sync.package.toMap());
      } else {
        final existing = ReliefPackage.fromMap(existingRows.first);
        if (sync.package.updatedAt >= existing.updatedAt) {
          await txn.update(
            'relief_packages',
            sync.package.toMap(),
            where: 'trackingId = ?',
            whereArgs: [sync.package.trackingId],
          );
        }
      }

      if (sync.historyEvent != null) {
        await txn.insert(
          'package_history',
          sync.historyEvent!.toMap(),
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
      if (sync.distributionEvent != null) {
        await txn.insert(
          'package_distributions',
          sync.distributionEvent!.toMap(),
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    });
  }

  /// Marks a package [trackingId] as needing upload to the central REST backend.
  Future<void> markPendingSync(String trackingId) async {
    final db = await _dbHelper.database;
    await db.insert(
      'package_sync_queue',
      {
        'trackingId': trackingId.trim(),
        'queuedAt': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> clearPendingSync(String trackingId) async {
    final db = await _dbHelper.database;
    await db.delete(
      'package_sync_queue',
      where: 'trackingId = ?',
      whereArgs: [trackingId.trim()],
    );
  }

  Future<List<String>> getPendingSyncTrackingIds() async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'package_sync_queue',
      columns: ['trackingId'],
      orderBy: 'queuedAt ASC',
    );
    return rows.map((r) => r['trackingId'] as String).toList();
  }

  Future<int> pendingSyncCount() async {
    final db = await _dbHelper.database;
    final rows = await db.rawQuery('SELECT COUNT(*) AS c FROM package_sync_queue');
    return Sqflite.firstIntValue(rows) ?? 0;
  }

  /// Merges a complete package + history + distributions bundle pulled from backend.
  /// Returns `true` when any new package, status, GPS update, or event was stored.
  Future<bool> applyFullRemoteRecord({
    required ReliefPackage package,
    required List<PackageTrackingEvent> history,
    required List<PackageDistributionEvent> distributions,
  }) async {
    final db = await _dbHelper.database;
    return await db.transaction((txn) async {
      var changed = false;
      final existingRows = await txn.query(
        'relief_packages',
        where: 'trackingId = ?',
        whereArgs: [package.trackingId],
        limit: 1,
      );
      if (existingRows.isEmpty) {
        await txn.insert('relief_packages', package.toMap());
        changed = true;
      } else {
        final existing = ReliefPackage.fromMap(existingRows.first);
        final isNewerUpdate = package.updatedAt > existing.updatedAt;
        final isNewerLoc = (package.latestLocationAt ?? 0) >
            (existing.latestLocationAt ?? 0);
        if (isNewerUpdate || isNewerLoc) {
          await txn.update(
            'relief_packages',
            package.toMap(),
            where: 'trackingId = ?',
            whereArgs: [package.trackingId],
          );
          changed = true;
        }
      }

      final existingHistRows = await txn.query(
        'package_history',
        columns: ['id'],
        where: 'trackingId = ?',
        whereArgs: [package.trackingId],
      );
      final existingHistIds =
          existingHistRows.map((r) => r['id'] as String).toSet();
      for (final h in history) {
        if (!existingHistIds.contains(h.id)) {
          await txn.insert(
            'package_history',
            h.toMap(),
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
          changed = true;
        }
      }

      final existingDistRows = await txn.query(
        'package_distributions',
        columns: ['id'],
        where: 'trackingId = ?',
        whereArgs: [package.trackingId],
      );
      final existingDistIds =
          existingDistRows.map((r) => r['id'] as String).toSet();
      for (final d in distributions) {
        if (!existingDistIds.contains(d.id)) {
          await txn.insert(
            'package_distributions',
            d.toMap(),
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
          changed = true;
        }
      }

      return changed;
    });
  }

  /// Imports a new package offline from a scanned self-contained QR manifest.
  /// Returns `null` if [rawCode] is not a valid `relieftrack://pkg/...` QR payload.
  Future<({ReliefPackage package, PackageTrackingEvent event})?>
      importPackageFromQr(
    String rawCode, {
    required String importedBy,
    required ReliefUserRole importedRole,
  }) async {
    final candidate = PackageMeshSyncPayload.parseQrManifest(rawCode);
    if (candidate == null) return null;

    final db = await _dbHelper.database;
    final now = DateTime.now().millisecondsSinceEpoch;

    return await db.transaction((txn) async {
      final existingRows = await txn.query(
        'relief_packages',
        where: 'LOWER(trackingId) = ?',
        whereArgs: [candidate.trackingId.toLowerCase()],
        limit: 1,
      );
      if (existingRows.isNotEmpty) {
        final existing = ReliefPackage.fromMap(existingRows.first);
        if (existing.qrToken != candidate.qrToken) {
          throw StateError('QR verification token mismatch.');
        }
        final event = PackageTrackingEvent.create(
          trackingId: existing.trackingId,
          previousStatus: existing.currentStatus.label,
          newStatus: existing.currentStatus.label,
          updatedBy: importedBy,
          updatedRole: importedRole.label,
          notes: 'Verified via QR scan',
          timestamp: now,
        );
        return (package: existing, event: event);
      }

      final event = PackageTrackingEvent.create(
        trackingId: candidate.trackingId,
        previousStatus: null,
        newStatus: candidate.currentStatus.label,
        updatedBy: importedBy,
        updatedRole: importedRole.label,
        notes:
            'Auto-added offline via QR scan (${candidate.sourceWarehouse} -> ${candidate.destinationCamp})',
        timestamp: now,
      );

      await txn.insert('relief_packages', candidate.toMap());
      await txn.insert('package_history', event.toMap());
      return (package: candidate, event: event);
    });
  }
}
