import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import 'crisis_supply_payload.dart';

/// Operational roles controlling package status transitions and camp actions.
enum ReliefUserRole {
  admin,
  warehouseManager,
  deliveryVolunteer,
  reliefCampManager;

  String get label {
    switch (this) {
      case ReliefUserRole.admin:
        return 'Admin';
      case ReliefUserRole.warehouseManager:
        return 'Warehouse';
      case ReliefUserRole.deliveryVolunteer:
        return 'Volunteer';
      case ReliefUserRole.reliefCampManager:
        return 'Camp Mgr';
    }
  }

  static ReliefUserRole fromString(String? value) {
    if (value == null) return ReliefUserRole.admin;
    return ReliefUserRole.values.firstWhere(
      (r) => r.name.toLowerCase() == value.toLowerCase(),
      orElse: () => ReliefUserRole.admin,
    );
  }
}

/// Package delivery priority levels.
enum PackagePriority {
  normal,
  high,
  emergency;

  String get label {
    switch (this) {
      case PackagePriority.normal:
        return 'Normal';
      case PackagePriority.high:
        return 'High';
      case PackagePriority.emergency:
        return 'Emergency';
    }
  }

  Color get color {
    switch (this) {
      case PackagePriority.normal:
        return const Color(0xFF475569);
      case PackagePriority.high:
        return const Color(0xFF92400E);
      case PackagePriority.emergency:
        return const Color(0xFFB91C1C);
    }
  }

  static PackagePriority fromString(String? value) {
    if (value == null) return PackagePriority.normal;
    return PackagePriority.values.firstWhere(
      (p) => p.name.toLowerCase() == value.toLowerCase(),
      orElse: () => PackagePriority.normal,
    );
  }
}

/// Full delivery lifecycle + exception statuses for relief packages.
enum PackageStatus {
  registered('Registered'),
  readyForPickup('Ready for Pickup'),
  pickedUp('Picked Up'),
  inTransit('In Transit'),
  reachedDestination('Reached Destination'),
  delivered('Delivered'),
  distributionCompleted('Distribution Completed'),
  deliveryDelayed('Delivery Delayed'),
  damaged('Damaged'),
  missing('Missing'),
  deliveryFailed('Delivery Failed'),
  returnedToWarehouse('Returned to Warehouse');

  final String label;
  const PackageStatus(this.label);

  bool get isException =>
      this == PackageStatus.deliveryDelayed ||
      this == PackageStatus.damaged ||
      this == PackageStatus.missing ||
      this == PackageStatus.deliveryFailed ||
      this == PackageStatus.returnedToWarehouse;

  Color get color {
    switch (this) {
      case PackageStatus.registered:
      case PackageStatus.reachedDestination:
        return const Color(0xFF0369A1);
      case PackageStatus.readyForPickup:
      case PackageStatus.pickedUp:
      case PackageStatus.inTransit:
      case PackageStatus.deliveryDelayed:
        return const Color(0xFF92400E);
      case PackageStatus.delivered:
      case PackageStatus.distributionCompleted:
        return const Color(0xFF047857);
      case PackageStatus.damaged:
      case PackageStatus.missing:
      case PackageStatus.deliveryFailed:
        return const Color(0xFFB91C1C);
      case PackageStatus.returnedToWarehouse:
        return const Color(0xFF6D28D9);
    }
  }

  static PackageStatus fromString(String? value) {
    if (value == null) return PackageStatus.registered;
    return PackageStatus.values.firstWhere(
      (s) =>
          s.name.toLowerCase() == value.toLowerCase() ||
          s.label.toLowerCase() == value.toLowerCase(),
      orElse: () => PackageStatus.registered,
    );
  }
}

/// Enforces valid status lifecycle transitions and role permissions.
class PackageLifecycle {
  static const List<PackageStatus> primarySteps = [
    PackageStatus.registered,
    PackageStatus.readyForPickup,
    PackageStatus.pickedUp,
    PackageStatus.inTransit,
    PackageStatus.reachedDestination,
    PackageStatus.delivered,
    PackageStatus.distributionCompleted,
  ];

  static final Map<PackageStatus, Set<PackageStatus>> validTransitions = {
    PackageStatus.registered: {
      PackageStatus.readyForPickup,
      PackageStatus.damaged,
      PackageStatus.missing,
    },
    PackageStatus.readyForPickup: {
      PackageStatus.pickedUp,
      PackageStatus.deliveryDelayed,
      PackageStatus.damaged,
      PackageStatus.missing,
    },
    PackageStatus.pickedUp: {
      PackageStatus.inTransit,
      PackageStatus.deliveryDelayed,
      PackageStatus.damaged,
      PackageStatus.missing,
      PackageStatus.deliveryFailed,
      PackageStatus.returnedToWarehouse,
    },
    PackageStatus.inTransit: {
      PackageStatus.reachedDestination,
      PackageStatus.deliveryDelayed,
      PackageStatus.damaged,
      PackageStatus.missing,
      PackageStatus.deliveryFailed,
      PackageStatus.returnedToWarehouse,
    },
    PackageStatus.deliveryDelayed: {
      PackageStatus.inTransit,
      PackageStatus.reachedDestination,
      PackageStatus.deliveryFailed,
      PackageStatus.returnedToWarehouse,
      PackageStatus.damaged,
      PackageStatus.missing,
    },
    PackageStatus.deliveryFailed: {
      PackageStatus.inTransit,
      PackageStatus.returnedToWarehouse,
      PackageStatus.damaged,
      PackageStatus.missing,
    },
    PackageStatus.reachedDestination: {
      PackageStatus.delivered,
      PackageStatus.damaged,
      PackageStatus.missing,
      PackageStatus.deliveryFailed,
      PackageStatus.returnedToWarehouse,
    },
    PackageStatus.delivered: {
      PackageStatus.distributionCompleted,
      PackageStatus.damaged,
    },
    PackageStatus.returnedToWarehouse: {
      PackageStatus.readyForPickup,
      PackageStatus.damaged,
    },
    PackageStatus.damaged: {
      PackageStatus.readyForPickup,
      PackageStatus.returnedToWarehouse,
    },
    PackageStatus.missing: {
      PackageStatus.readyForPickup,
      PackageStatus.returnedToWarehouse,
    },
    PackageStatus.distributionCompleted: {},
  };

  static final Map<ReliefUserRole, Set<PackageStatus>> roleAllowedTargets = {
    ReliefUserRole.admin: PackageStatus.values.toSet(),
    ReliefUserRole.warehouseManager: {
      PackageStatus.registered,
      PackageStatus.readyForPickup,
      PackageStatus.returnedToWarehouse,
      PackageStatus.damaged,
      PackageStatus.missing,
    },
    ReliefUserRole.deliveryVolunteer: {
      PackageStatus.pickedUp,
      PackageStatus.inTransit,
      PackageStatus.reachedDestination,
      PackageStatus.deliveryDelayed,
      PackageStatus.damaged,
      PackageStatus.missing,
      PackageStatus.deliveryFailed,
      PackageStatus.returnedToWarehouse,
    },
    ReliefUserRole.reliefCampManager: {
      PackageStatus.reachedDestination,
      PackageStatus.delivered,
      PackageStatus.distributionCompleted,
      PackageStatus.damaged,
      PackageStatus.missing,
    },
  };

  /// Returns allowed manual status transitions (excludes Delivered, which requires confirmation).
  static List<PackageStatus> allowedManualTransitions({
    required PackageStatus current,
    required ReliefUserRole role,
    bool hasConfirmation = false,
  }) {
    final nextSet = validTransitions[current] ?? const {};
    final roleSet = roleAllowedTargets[role] ?? const {};
    return nextSet
        .where((target) => roleSet.contains(target))
        .where((target) =>
            target != PackageStatus.delivered || hasConfirmation)
        .toList();
  }

  static String? validateTransition({
    required PackageStatus current,
    required PackageStatus next,
    required ReliefUserRole role,
    bool hasConfirmation = false,
  }) {
    if (current == next) {
      return 'Package is already in "${next.label}" status.';
    }
    if (!(validTransitions[current]?.contains(next) ?? false)) {
      return 'Invalid transition from "${current.label}" to "${next.label}".';
    }
    if (!(roleAllowedTargets[role]?.contains(next) ?? false)) {
      return 'Role "${role.label}" is not permitted to set status "${next.label}".';
    }
    if (next == PackageStatus.delivered && !hasConfirmation) {
      return 'Use Delivery Confirmation to verify received quantity before marking Delivered.';
    }
    return null;
  }
}

class ReliefPackage {
  final String trackingId;
  final String qrToken;
  final String itemName;
  final DisasterSupplyCategory category;
  final int quantity;
  final String unit;
  final double? weightKg;
  final String sourceWarehouse;
  final String destinationCamp;
  final String donorName;
  final String assignedVolunteer;
  final PackagePriority priority;
  final PackageStatus currentStatus;
  final String instructions;
  final int registeredAt;
  final int updatedAt;
  final double? latestLat;
  final double? latestLng;
  final int? latestLocationAt;
  final int? receivedQuantity;
  final int damagedQuantity;
  final int missingQuantity;
  final String? confirmedBy;
  final int? confirmedAt;
  final String? confirmationRemarks;
  final int distributedQuantity;
  final String? linkedBeaconId;

  const ReliefPackage({
    required this.trackingId,
    required this.qrToken,
    required this.itemName,
    required this.category,
    required this.quantity,
    required this.unit,
    this.weightKg,
    required this.sourceWarehouse,
    required this.destinationCamp,
    required this.donorName,
    this.assignedVolunteer = 'Unassigned',
    this.priority = PackagePriority.normal,
    this.currentStatus = PackageStatus.registered,
    this.instructions = '',
    required this.registeredAt,
    required this.updatedAt,
    this.latestLat,
    this.latestLng,
    this.latestLocationAt,
    this.receivedQuantity,
    this.damagedQuantity = 0,
    this.missingQuantity = 0,
    this.confirmedBy,
    this.confirmedAt,
    this.confirmationRemarks,
    this.distributedQuantity = 0,
    this.linkedBeaconId,
  });

  bool get isConfirmed => confirmedAt != null && receivedQuantity != null;

  int get remainingStock =>
      isConfirmed ? (receivedQuantity! - distributedQuantity).clamp(0, receivedQuantity!) : 0;

  /// Non-PII QR code payload encoding tracking ID and opaque verification token.
  String get qrPayloadUrl => 'relieftrack://pkg/$trackingId?t=$qrToken';

  /// Self-contained offline QR payload containing non-PII shipment manifest
  /// fields so another camera phone can auto-import this package even without
  /// prior BLE mesh or internet sync.
  String get qrScanPayload {
    return Uri(
      scheme: 'relieftrack',
      host: 'pkg',
      pathSegments: [trackingId],
      queryParameters: {
        't': qrToken,
        'i': itemName,
        'c': category.name,
        'q': '$quantity',
        'u': unit,
        'w': sourceWarehouse,
        'd': destinationCamp,
        'p': priority.name,
        's': currentStatus.name,
        if (linkedBeaconId != null && linkedBeaconId!.isNotEmpty)
          'b': linkedBeaconId!,
      },
    ).toString();
  }

  ReliefPackage copyWith({
    PackageStatus? currentStatus,
    String? assignedVolunteer,
    int? updatedAt,
    double? latestLat,
    double? latestLng,
    int? latestLocationAt,
    int? receivedQuantity,
    int? damagedQuantity,
    int? missingQuantity,
    String? confirmedBy,
    int? confirmedAt,
    String? confirmationRemarks,
    int? distributedQuantity,
  }) {
    return ReliefPackage(
      trackingId: trackingId,
      qrToken: qrToken,
      itemName: itemName,
      category: category,
      quantity: quantity,
      unit: unit,
      weightKg: weightKg,
      sourceWarehouse: sourceWarehouse,
      destinationCamp: destinationCamp,
      donorName: donorName,
      assignedVolunteer: assignedVolunteer ?? this.assignedVolunteer,
      priority: priority,
      currentStatus: currentStatus ?? this.currentStatus,
      instructions: instructions,
      registeredAt: registeredAt,
      updatedAt: updatedAt ?? this.updatedAt,
      latestLat: latestLat ?? this.latestLat,
      latestLng: latestLng ?? this.latestLng,
      latestLocationAt: latestLocationAt ?? this.latestLocationAt,
      receivedQuantity: receivedQuantity ?? this.receivedQuantity,
      damagedQuantity: damagedQuantity ?? this.damagedQuantity,
      missingQuantity: missingQuantity ?? this.missingQuantity,
      confirmedBy: confirmedBy ?? this.confirmedBy,
      confirmedAt: confirmedAt ?? this.confirmedAt,
      confirmationRemarks: confirmationRemarks ?? this.confirmationRemarks,
      distributedQuantity: distributedQuantity ?? this.distributedQuantity,
      linkedBeaconId: linkedBeaconId,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'trackingId': trackingId,
      'qrToken': qrToken,
      'itemName': itemName,
      'category': category.name,
      'quantity': quantity,
      'unit': unit,
      'weightKg': weightKg,
      'sourceWarehouse': sourceWarehouse,
      'destinationCamp': destinationCamp,
      'donorName': donorName,
      'assignedVolunteer': assignedVolunteer,
      'priority': priority.name,
      'currentStatus': currentStatus.label,
      'instructions': instructions,
      'registeredAt': registeredAt,
      'updatedAt': updatedAt,
      'latestLat': latestLat,
      'latestLng': latestLng,
      'latestLocationAt': latestLocationAt,
      'receivedQuantity': receivedQuantity,
      'damagedQuantity': damagedQuantity,
      'missingQuantity': missingQuantity,
      'confirmedBy': confirmedBy,
      'confirmedAt': confirmedAt,
      'confirmationRemarks': confirmationRemarks,
      'distributedQuantity': distributedQuantity,
      'linkedBeaconId': linkedBeaconId,
    };
  }

  factory ReliefPackage.fromMap(Map<String, dynamic> map) {
    return ReliefPackage(
      trackingId: map['trackingId'] as String,
      qrToken: map['qrToken'] as String,
      itemName: map['itemName'] as String,
      category: DisasterSupplyCategory.fromString(map['category'] as String?),
      quantity: (map['quantity'] as num).toInt(),
      unit: map['unit'] as String,
      weightKg: (map['weightKg'] as num?)?.toDouble(),
      sourceWarehouse: map['sourceWarehouse'] as String,
      destinationCamp: map['destinationCamp'] as String,
      donorName: map['donorName'] as String,
      assignedVolunteer: (map['assignedVolunteer'] as String?) ?? 'Unassigned',
      priority: PackagePriority.fromString(map['priority'] as String?),
      currentStatus: PackageStatus.fromString(map['currentStatus'] as String?),
      instructions: (map['instructions'] as String?) ?? '',
      registeredAt: (map['registeredAt'] as num).toInt(),
      updatedAt: (map['updatedAt'] as num).toInt(),
      latestLat: (map['latestLat'] as num?)?.toDouble(),
      latestLng: (map['latestLng'] as num?)?.toDouble(),
      latestLocationAt: (map['latestLocationAt'] as num?)?.toInt(),
      receivedQuantity: (map['receivedQuantity'] as num?)?.toInt(),
      damagedQuantity: (map['damagedQuantity'] as num?)?.toInt() ?? 0,
      missingQuantity: (map['missingQuantity'] as num?)?.toInt() ?? 0,
      confirmedBy: map['confirmedBy'] as String?,
      confirmedAt: (map['confirmedAt'] as num?)?.toInt(),
      confirmationRemarks: map['confirmationRemarks'] as String?,
      distributedQuantity: (map['distributedQuantity'] as num?)?.toInt() ?? 0,
      linkedBeaconId: map['linkedBeaconId'] as String?,
    );
  }
}

class PackageTrackingEvent {
  final String id;
  final String trackingId;
  final String? previousStatus;
  final String newStatus;
  final String updatedBy;
  final String updatedRole;
  final double? latitude;
  final double? longitude;
  final String notes;
  final int timestamp;

  const PackageTrackingEvent({
    required this.id,
    required this.trackingId,
    this.previousStatus,
    required this.newStatus,
    required this.updatedBy,
    required this.updatedRole,
    this.latitude,
    this.longitude,
    this.notes = '',
    required this.timestamp,
  });

  factory PackageTrackingEvent.create({
    required String trackingId,
    String? previousStatus,
    required String newStatus,
    required String updatedBy,
    required String updatedRole,
    double? latitude,
    double? longitude,
    String notes = '',
    int? timestamp,
  }) {
    return PackageTrackingEvent(
      id: const Uuid().v4(),
      trackingId: trackingId,
      previousStatus: previousStatus,
      newStatus: newStatus,
      updatedBy: updatedBy,
      updatedRole: updatedRole,
      latitude: latitude,
      longitude: longitude,
      notes: notes,
      timestamp: timestamp ?? DateTime.now().millisecondsSinceEpoch,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'trackingId': trackingId,
        'previousStatus': previousStatus,
        'newStatus': newStatus,
        'updatedBy': updatedBy,
        'updatedRole': updatedRole,
        'latitude': latitude,
        'longitude': longitude,
        'notes': notes,
        'timestamp': timestamp,
      };

  factory PackageTrackingEvent.fromMap(Map<String, dynamic> map) {
    return PackageTrackingEvent(
      id: map['id'] as String,
      trackingId: map['trackingId'] as String,
      previousStatus: map['previousStatus'] as String?,
      newStatus: map['newStatus'] as String,
      updatedBy: map['updatedBy'] as String,
      updatedRole: map['updatedRole'] as String,
      latitude: (map['latitude'] as num?)?.toDouble(),
      longitude: (map['longitude'] as num?)?.toDouble(),
      notes: (map['notes'] as String?) ?? '',
      timestamp: (map['timestamp'] as num).toInt(),
    );
  }
}

class PackageDistributionEvent {
  final String id;
  final String trackingId;
  final int quantityDistributed;
  final int remainingStock;
  final int beneficiariesCount;
  final String campName;
  final String recordedBy;
  final String remarks;
  final int timestamp;

  const PackageDistributionEvent({
    required this.id,
    required this.trackingId,
    required this.quantityDistributed,
    required this.remainingStock,
    required this.beneficiariesCount,
    required this.campName,
    required this.recordedBy,
    this.remarks = '',
    required this.timestamp,
  });

  factory PackageDistributionEvent.create({
    required String trackingId,
    required int quantityDistributed,
    required int remainingStock,
    required int beneficiariesCount,
    required String campName,
    required String recordedBy,
    String remarks = '',
    int? timestamp,
  }) {
    return PackageDistributionEvent(
      id: const Uuid().v4(),
      trackingId: trackingId,
      quantityDistributed: quantityDistributed,
      remainingStock: remainingStock,
      beneficiariesCount: beneficiariesCount,
      campName: campName,
      recordedBy: recordedBy,
      remarks: remarks,
      timestamp: timestamp ?? DateTime.now().millisecondsSinceEpoch,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'trackingId': trackingId,
        'quantityDistributed': quantityDistributed,
        'remainingStock': remainingStock,
        'beneficiariesCount': beneficiariesCount,
        'campName': campName,
        'recordedBy': recordedBy,
        'remarks': remarks,
        'timestamp': timestamp,
      };

  factory PackageDistributionEvent.fromMap(Map<String, dynamic> map) {
    return PackageDistributionEvent(
      id: map['id'] as String,
      trackingId: map['trackingId'] as String,
      quantityDistributed: (map['quantityDistributed'] as num).toInt(),
      remainingStock: (map['remainingStock'] as num).toInt(),
      beneficiariesCount: (map['beneficiariesCount'] as num).toInt(),
      campName: map['campName'] as String,
      recordedBy: map['recordedBy'] as String,
      remarks: (map['remarks'] as String?) ?? '',
      timestamp: (map['timestamp'] as num).toInt(),
    );
  }
}

/// BLE Mesh broadcast synchronization payload for package tracking state.
class PackageMeshSyncPayload {
  static const String protocolPrefix = '[PACKAGE_TRACK_V1]:';

  final ReliefPackage package;
  final PackageTrackingEvent? historyEvent;
  final PackageDistributionEvent? distributionEvent;

  const PackageMeshSyncPayload({
    required this.package,
    this.historyEvent,
    this.distributionEvent,
  });

  String toEncodedMessage() {
    return '$protocolPrefix${jsonEncode({
          'package': package.toMap(),
          'historyEvent': historyEvent?.toMap(),
          'distributionEvent': distributionEvent?.toMap(),
        })}';
  }

  static PackageMeshSyncPayload? tryParse(String rawBody) {
    final trimmed = rawBody.trim();
    if (!trimmed.startsWith(protocolPrefix)) return null;
    try {
      final decoded = jsonDecode(trimmed.substring(protocolPrefix.length));
      if (decoded is! Map<String, dynamic>) return null;
      final pkgMap = decoded['package'];
      if (pkgMap is! Map<String, dynamic>) return null;
      final histMap = decoded['historyEvent'];
      final distMap = decoded['distributionEvent'];
      return PackageMeshSyncPayload(
        package: ReliefPackage.fromMap(pkgMap),
        historyEvent: histMap is Map<String, dynamic>
            ? PackageTrackingEvent.fromMap(histMap)
            : null,
        distributionEvent: distMap is Map<String, dynamic>
            ? PackageDistributionEvent.fromMap(distMap)
            : null,
      );
    } catch (_) {
      return null;
    }
  }

  /// Parses QR payloads (`relieftrack://pkg/PKG-2026-001?t=RT-...` or `PKG-2026-001`).
  static ({String? trackingId, String? token}) parseQrCode(String rawInput) {
    final clean = rawInput.trim();
    if (clean.isEmpty) return (trackingId: null, token: null);
    final uri = Uri.tryParse(clean);
    if (uri != null &&
        (clean.startsWith('relieftrack://') || clean.contains('/pkg/') || clean.contains('/track/'))) {
      final idMatch = RegExp(r'(PKG-\d{4}-\d{3,})', caseSensitive: false).firstMatch(uri.path);
      return (
        trackingId: idMatch?.group(1)?.toUpperCase(),
        token: uri.queryParameters['t'],
      );
    }
    final idMatch = RegExp(r'(PKG-\d{4}-\d{3,})', caseSensitive: false).firstMatch(clean);
    if (idMatch != null) {
      return (trackingId: idMatch.group(1)!.toUpperCase(), token: null);
    }
    return (trackingId: clean, token: clean);
  }

  /// Parses an offline self-contained QR deep link (`relieftrack://pkg/...?...`)
  /// into a [ReliefPackage] so camera scanners can auto-add unknown packages.
  static ReliefPackage? parseQrManifest(String rawInput) {
    final clean = rawInput.trim();
    if (clean.isEmpty) return null;
    final uri = Uri.tryParse(clean);
    if (uri == null ||
        (!clean.startsWith('relieftrack://') &&
            !clean.contains('/pkg/') &&
            !clean.contains('/track/'))) {
      return null;
    }

    final idMatch =
        RegExp(r'(PKG-\d{4}-\d{3,})', caseSensitive: false).firstMatch(uri.path);
    final trackingId = idMatch?.group(1)?.toUpperCase();
    if (trackingId == null || trackingId.isEmpty) return null;

    final q = uri.queryParameters;
    final token = (q['t']?.trim().isNotEmpty == true)
        ? q['t']!.trim()
        : 'RT-${trackingId.replaceAll('-', '')}';
    final now = DateTime.now().millisecondsSinceEpoch;
    final itemName = (q['i']?.trim().isNotEmpty == true)
        ? q['i']!.trim()
        : 'Relief Package $trackingId';
    final category = DisasterSupplyCategory.fromString(q['c']);
    final quantity = (int.tryParse(q['q'] ?? '') ?? 1).clamp(1, 1000000);
    final unit =
        (q['u']?.trim().isNotEmpty == true) ? q['u']!.trim() : 'units';
    final warehouse = (q['w']?.trim().isNotEmpty == true)
        ? q['w']!.trim()
        : 'Field Depot';
    final camp = (q['d']?.trim().isNotEmpty == true)
        ? q['d']!.trim()
        : 'Relief Camp';
    final priority = PackagePriority.fromString(q['p']);
    final status = PackageStatus.fromString(q['s']);
    final beaconId = q['b']?.trim().isNotEmpty == true ? q['b']!.trim() : null;

    return ReliefPackage(
      trackingId: trackingId,
      qrToken: token,
      itemName: itemName,
      category: category,
      quantity: quantity,
      unit: unit,
      sourceWarehouse: warehouse,
      destinationCamp: camp,
      donorName: 'QR Manifest',
      priority: priority,
      currentStatus: status,
      instructions: 'Auto-imported offline from package QR label.',
      registeredAt: now,
      updatedAt: now,
      linkedBeaconId: beaconId,
    );
  }
}
