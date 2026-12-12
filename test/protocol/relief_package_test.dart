import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:bitmsg/protocol/crypto/mesh_crypto.dart';
import 'package:bitmsg/protocol/identity/identity_storage.dart';
import 'package:bitmsg/protocol/identity/mesh_identity.dart';
import 'package:bitmsg/protocol/models/crisis_supply_payload.dart';
import 'package:bitmsg/protocol/models/message_envelope.dart';
import 'package:bitmsg/protocol/models/relief_package.dart';
import 'package:bitmsg/protocol/serialization/envelope_serializer.dart';
import 'package:bitmsg/protocol/transport/chunker.dart';
import 'package:bitmsg/services/mesh_service.dart';
import 'package:bitmsg/services/package_api_client.dart';
import 'package:bitmsg/storage/database_helper.dart';
import 'package:bitmsg/storage/repositories/package_repository.dart';
import 'package:bitmsg/transport/mock_transport.dart';

void main() {
  sqfliteFfiInit();

  group('ReliefPackage & Lifecycle Model Tests', () {
    test('parseQrCode extracts trackingId and token from deep link or ID', () {
      final full = PackageMeshSyncPayload.parseQrCode(
        'relieftrack://pkg/PKG-2026-007?t=RT-ABC999XYZ',
      );
      expect(full.trackingId, 'PKG-2026-007');
      expect(full.token, 'RT-ABC999XYZ');

      final httpsLink = PackageMeshSyncPayload.parseQrCode(
        'https://relieftrack.local/track/pkg-2026-012?t=RT-9999',
      );
      expect(httpsLink.trackingId, 'PKG-2026-012');
      expect(httpsLink.token, 'RT-9999');

      final bareId = PackageMeshSyncPayload.parseQrCode('pkg-2026-003');
      expect(bareId.trackingId, 'PKG-2026-003');
      expect(bareId.token, isNull);

      final empty = PackageMeshSyncPayload.parseQrCode('   ');
      expect(empty.trackingId, isNull);
      expect(empty.token, isNull);
    });

    test('PackageMeshSyncPayload round-trips package, history, and distribution', () {
      const pkg = ReliefPackage(
        trackingId: 'PKG-2026-001',
        qrToken: 'RT-112233445566',
        itemName: 'Insulin Cold Kits',
        category: DisasterSupplyCategory.medical,
        quantity: 40,
        unit: 'kits',
        weightKg: 12.5,
        sourceWarehouse: 'Central Med Depot',
        destinationCamp: 'North Shelter Camp A',
        donorName: 'Red Cross Alliance',
        assignedVolunteer: 'Maya Lin',
        priority: PackagePriority.emergency,
        currentStatus: PackageStatus.inTransit,
        instructions: 'Keep between 2C and 8C',
        registeredAt: 1700000000000,
        updatedAt: 1700000050000,
        latestLat: 28.6139,
        latestLng: 77.2090,
        latestLocationAt: 1700000050000,
      );
      final hist = PackageTrackingEvent.create(
        trackingId: pkg.trackingId,
        previousStatus: PackageStatus.pickedUp.label,
        newStatus: PackageStatus.inTransit.label,
        updatedBy: 'Maya Lin',
        updatedRole: ReliefUserRole.deliveryVolunteer.label,
        latitude: 28.6139,
        longitude: 77.2090,
        notes: 'Passed Yamuna checkpoint',
        timestamp: 1700000050000,
      );
      final dist = PackageDistributionEvent.create(
        trackingId: pkg.trackingId,
        quantityDistributed: 10,
        remainingStock: 30,
        beneficiariesCount: 10,
        campName: pkg.destinationCamp,
        recordedBy: 'Camp Lead',
        remarks: 'Morning ward allocation',
        timestamp: 1700000060000,
      );

      final encoded = PackageMeshSyncPayload(
        package: pkg,
        historyEvent: hist,
        distributionEvent: dist,
      ).toEncodedMessage();

      expect(encoded.startsWith(PackageMeshSyncPayload.protocolPrefix), isTrue);

      final decoded = PackageMeshSyncPayload.tryParse(encoded);
      expect(decoded, isNotNull);
      expect(decoded!.package.trackingId, 'PKG-2026-001');
      expect(decoded.package.currentStatus, PackageStatus.inTransit);
      expect(decoded.package.latestLat, 28.6139);
      expect(decoded.historyEvent?.notes, 'Passed Yamuna checkpoint');
      expect(decoded.distributionEvent?.quantityDistributed, 10);

      expect(PackageMeshSyncPayload.tryParse('plain chat'), isNull);
      expect(
        PackageMeshSyncPayload.tryParse('${PackageMeshSyncPayload.protocolPrefix}{bad'),
        isNull,
      );
    });

    test('PackageLifecycle rejects invalid jumps and unauthorized roles', () {
      // Cannot jump directly from Registered -> Delivered
      expect(
        PackageLifecycle.validateTransition(
          current: PackageStatus.registered,
          next: PackageStatus.delivered,
          role: ReliefUserRole.admin,
          hasConfirmation: true,
        ),
        isNotNull,
      );

      // Warehouse cannot mark Picked Up (even from Ready for Pickup)
      expect(
        PackageLifecycle.validateTransition(
          current: PackageStatus.readyForPickup,
          next: PackageStatus.pickedUp,
          role: ReliefUserRole.warehouseManager,
        ),
        contains('not permitted'),
      );

      // Delivery Volunteer can mark Picked Up from Ready for Pickup
      expect(
        PackageLifecycle.validateTransition(
          current: PackageStatus.readyForPickup,
          next: PackageStatus.pickedUp,
          role: ReliefUserRole.deliveryVolunteer,
        ),
        isNull,
      );

      // Manual transition to Delivered blocked without confirmation record
      expect(
        PackageLifecycle.validateTransition(
          current: PackageStatus.reachedDestination,
          next: PackageStatus.delivered,
          role: ReliefUserRole.reliefCampManager,
          hasConfirmation: false,
        ),
        contains('Delivery Confirmation'),
      );
    });
  });

  group('PackageRepository Offline SQLite Transaction Tests', () {
    late DatabaseHelper dbHelper;
    late PackageRepository repo;

    setUp(() {
      dbHelper = DatabaseHelper(
        factory: databaseFactoryFfi,
        dbPath: inMemoryDatabasePath,
      );
      repo = PackageRepository(dbHelper);
    });

    tearDown(() async {
      await dbHelper.close();
    });

    test('createPackage generates sequential PKG-YYYY-NNN IDs & opaque non-PII QR', () async {
      final first = await repo.createPackage(
        itemName: 'ORS Hydration Packs',
        category: DisasterSupplyCategory.water,
        quantity: 200,
        unit: 'boxes',
        sourceWarehouse: 'South Depot',
        destinationCamp: 'Riverbend Camp',
        donorName: 'Private Donor John',
        assignedVolunteer: 'Volunteer Bob',
        priority: PackagePriority.high,
        registeredBy: 'Warehouse Alice',
        registeredRole: ReliefUserRole.warehouseManager,
      );

      final second = await repo.createPackage(
        itemName: 'Thermal Blankets',
        category: DisasterSupplyCategory.shelter,
        quantity: 50,
        unit: 'bales',
        sourceWarehouse: 'South Depot',
        destinationCamp: 'Hilltop Camp',
        donorName: 'Relief Aid Org',
        registeredBy: 'Warehouse Alice',
        registeredRole: ReliefUserRole.warehouseManager,
      );

      final year = DateTime.now().year;
      expect(first.package.trackingId, 'PKG-$year-001');
      expect(second.package.trackingId, 'PKG-$year-002');
      expect(first.package.qrToken, startsWith('RT-'));

      // Non-PII check: QR URL must not expose donor or volunteer names
      expect(first.package.qrPayloadUrl, contains(first.package.trackingId));
      expect(first.package.qrPayloadUrl, contains(first.package.qrToken));
      expect(first.package.qrPayloadUrl, isNot(contains('Private Donor John')));
      expect(first.package.qrPayloadUrl, isNot(contains('Volunteer Bob')));

      // Lookup via QR payload & bare tracking ID succeeds; mismatched token throws
      final viaQr = await repo.lookupByQr(first.package.qrPayloadUrl);
      expect(viaQr?.trackingId, first.package.trackingId);

      final viaId = await repo.lookupByQr(first.package.trackingId);
      expect(viaId?.trackingId, first.package.trackingId);

      expect(
        () => repo.lookupByQr(
          'relieftrack://pkg/${first.package.trackingId}?t=RT-TAMPERED',
        ),
        throwsStateError,
      );
    });

    test('Full lifecycle, duplicate confirmation block, and stock-safe distribution', () async {
      final created = await repo.createPackage(
        itemName: 'Emergency Rice Bags',
        category: DisasterSupplyCategory.food,
        quantity: 100,
        unit: 'bags',
        sourceWarehouse: 'Main Hub',
        destinationCamp: 'Valley Camp',
        donorName: 'Global Food Aid',
        registeredBy: 'WH Mgr',
        registeredRole: ReliefUserRole.warehouseManager,
      );
      final id = created.package.trackingId;

      await repo.transitionStatus(
        trackingId: id,
        newStatus: PackageStatus.readyForPickup,
        role: ReliefUserRole.warehouseManager,
        updatedBy: 'WH Mgr',
      );
      await repo.transitionStatus(
        trackingId: id,
        newStatus: PackageStatus.pickedUp,
        role: ReliefUserRole.deliveryVolunteer,
        updatedBy: 'Driver Sam',
      );
      final transit = await repo.transitionStatus(
        trackingId: id,
        newStatus: PackageStatus.inTransit,
        role: ReliefUserRole.deliveryVolunteer,
        updatedBy: 'Driver Sam',
        latitude: 19.0760,
        longitude: 72.8777,
        notes: 'Highway checkpost',
      );
      expect(transit.package.latestLat, 19.0760);
      expect(transit.package.latestLng, 72.8777);

      await repo.transitionStatus(
        trackingId: id,
        newStatus: PackageStatus.reachedDestination,
        role: ReliefUserRole.deliveryVolunteer,
        updatedBy: 'Driver Sam',
      );

      // Delivery Volunteer cannot confirm delivery
      await expectLater(
        () => repo.confirmDelivery(
          trackingId: id,
          role: ReliefUserRole.deliveryVolunteer,
          confirmedBy: 'Driver Sam',
          receivedQuantity: 100,
        ),
        throwsStateError,
      );

      // Camp manager confirms 90 received, 5 damaged -> remaining 5 auto-marked missing
      final confirmed = await repo.confirmDelivery(
        trackingId: id,
        role: ReliefUserRole.reliefCampManager,
        confirmedBy: 'Camp Chief Priya',
        receivedQuantity: 90,
        damagedQuantity: 5,
        remarks: '5 waterlogged bags',
      );
      expect(confirmed.package.currentStatus, PackageStatus.delivered);
      expect(confirmed.package.receivedQuantity, 90);
      expect(confirmed.package.damagedQuantity, 5);
      expect(confirmed.package.missingQuantity, 5);
      expect(confirmed.package.remainingStock, 90);

      // Duplicate delivery confirmation must be blocked
      await expectLater(
        () => repo.confirmDelivery(
          trackingId: id,
          role: ReliefUserRole.reliefCampManager,
          confirmedBy: 'Camp Chief Priya',
          receivedQuantity: 90,
        ),
        throwsStateError,
      );

      // Partial distribution succeeds
      final dist1 = await repo.recordDistribution(
        trackingId: id,
        role: ReliefUserRole.reliefCampManager,
        recordedBy: 'Camp Chief Priya',
        quantityDistributed: 60,
        beneficiariesCount: 30,
        remarks: 'Family rations block A',
      );
      expect(dist1.package.remainingStock, 30);
      expect(dist1.package.currentStatus, PackageStatus.delivered);

      // Over-distribution must throw and leave stock untouched
      await expectLater(
        () => repo.recordDistribution(
          trackingId: id,
          role: ReliefUserRole.reliefCampManager,
          recordedBy: 'Camp Chief Priya',
          quantityDistributed: 40,
        ),
        throwsStateError,
      );
      final stillLoaded = await repo.getByTrackingId(id);
      expect(stillLoaded?.remainingStock, 30);

      // Final 30 distribution completes lifecycle automatically
      final dist2 = await repo.recordDistribution(
        trackingId: id,
        role: ReliefUserRole.reliefCampManager,
        recordedBy: 'Camp Chief Priya',
        quantityDistributed: 30,
        beneficiariesCount: 15,
      );
      expect(dist2.package.remainingStock, 0);
      expect(dist2.package.currentStatus, PackageStatus.distributionCompleted);

      final history = await repo.getHistory(id);
      expect(history.length, 7);
      final distributions = await repo.getDistributions(id);
      expect(distributions.length, 2);
    });
  });

  group('MeshService Relief Package BLE Sync Tests', () {
    late DatabaseHelper senderDb;
    late DatabaseHelper receiverDb;
    late MeshService senderService;
    late MeshService receiverService;
    late MockTransport senderTransport;
    late MockTransport receiverTransport;
    late MeshIdentity senderIdentity;
    late MeshIdentity receiverIdentity;

    setUp(() async {
      senderDb = DatabaseHelper(
        factory: databaseFactoryFfi,
        dbPath: inMemoryDatabasePath,
      );
      receiverDb = DatabaseHelper(
        factory: databaseFactoryFfi,
        dbPath: inMemoryDatabasePath,
      );
      senderTransport = MockTransport();
      receiverTransport = MockTransport();

      final senderIdStore = InMemoryIdentityStorage();
      final receiverIdStore = InMemoryIdentityStorage();
      senderIdentity = await MeshIdentity.generate(nickname: 'WarehouseNode');
      receiverIdentity = await MeshIdentity.generate(nickname: 'CampNode');
      await senderIdStore.saveIdentity(senderIdentity);
      await receiverIdStore.saveIdentity(receiverIdentity);

      senderService = MeshService(
        identityStorage: senderIdStore,
        dbHelper: senderDb,
        customTransport: senderTransport,
      );
      receiverService = MeshService(
        identityStorage: receiverIdStore,
        dbHelper: receiverDb,
        customTransport: receiverTransport,
      );

      await senderService.initialize();
      await receiverService.initialize();
    });

    tearDown(() async {
      senderService.dispose();
      receiverService.dispose();
      await senderDb.close();
      await receiverDb.close();
    });

    test('Unauthorized role cannot register package via MeshService', () async {
      senderService.setActiveReliefRole(ReliefUserRole.deliveryVolunteer);
      await expectLater(
        () => senderService.registerReliefPackage(
          itemName: 'Trauma Kits',
          category: DisasterSupplyCategory.medical,
          quantity: 10,
          unit: 'kits',
          sourceWarehouse: 'Hub 1',
          destinationCamp: 'Camp 1',
          donorName: 'Donor',
        ),
        throwsStateError,
      );
    });

    test('Incoming BLE [PACKAGE_TRACK_V1]: sync envelope updates peer SQLite repository', () async {
      senderService.setActiveReliefRole(ReliefUserRole.warehouseManager);
      final pkg = await senderService.registerReliefPackage(
        itemName: 'Solar Lanterns',
        category: DisasterSupplyCategory.power,
        quantity: 25,
        unit: 'units',
        sourceWarehouse: 'Central Hub',
        destinationCamp: 'Ridge Camp',
        donorName: 'LightAid',
        priority: PackagePriority.high,
        linkedBeaconId: 'sos-beacon-ridge-01',
      );
      expect(pkg.linkedBeaconId, 'sos-beacon-ridge-01');

      final events = await senderService.packageRepo.getHistory(pkg.trackingId);
      final encodedSync = PackageMeshSyncPayload(
        package: pkg,
        historyEvent: events.first,
      ).toEncodedMessage();

      // Build signed mesh broadcast envelope from senderIdentity -> receiverService
      final payloadBytes = Uint8List.fromList(utf8.encode(encodedSync));
      final unsigned = MessageEnvelope.create(
        senderId: senderIdentity.deviceId,
        recipientId: null,
        ttl: 5,
        payload: payloadBytes,
        signature: Uint8List(64),
      );
      final sig = await MeshCrypto.signBytes(
        bytes: unsigned.getSignableBytes(),
        keyPair: senderIdentity.ed25519KeyPair,
      );
      final signed = MessageEnvelope.create(
        messageId: unsigned.messageId,
        senderId: senderIdentity.deviceId,
        recipientId: null,
        ttl: 5,
        timestamp: unsigned.timestamp,
        payload: payloadBytes,
        signature: sig,
      );

      final chunks = Chunker.chunkEnvelope(
        messageId: signed.messageId,
        payloadBytes: EnvelopeSerializer.encode(signed),
      );
      for (final chunk in chunks) {
        receiverTransport.simulateIncomingData(
          senderIdentity.deviceId,
          chunk.toBytes(),
        );
      }

      await Future.delayed(const Duration(milliseconds: 200));

      final syncedPkg =
          await receiverService.packageRepo.getByTrackingId(pkg.trackingId);
      expect(syncedPkg, isNotNull);
      expect(syncedPkg!.itemName, 'Solar Lanterns');
      expect(syncedPkg.destinationCamp, 'Ridge Camp');
      expect(syncedPkg.currentStatus, PackageStatus.registered);
      expect(syncedPkg.linkedBeaconId, 'sos-beacon-ridge-01');

      final byBeacon = await receiverService.packageRepo
          .getPackagesForBeacon('sos-beacon-ridge-01');
      expect(byBeacon.length, 1);
      expect(byBeacon.first.trackingId, pkg.trackingId);

      final syncedHist =
          await receiverService.packageRepo.getHistory(pkg.trackingId);
      expect(syncedHist.length, 1);
    });

    test('MeshService queues offline packages and syncs bidirectionally with HTTP backend', () async {
      final serverRecords = <String, Map<String, dynamic>>{};
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((req) async {
        final path = req.uri.path;
        if (path == '/health' && req.method == 'GET') {
          req.response
            ..statusCode = 200
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({'status': 'ok', 'total_packages': serverRecords.length}));
        } else if (path == '/api/packages/sync' && req.method == 'POST') {
          final bodyText = await utf8.decoder.bind(req).join();
          final decoded = jsonDecode(bodyText) as Map<String, dynamic>;
          final pkg = decoded['package'] as Map<String, dynamic>;
          final tid = pkg['trackingId'] as String;
          serverRecords[tid] = {
            'package': pkg,
            'history': decoded['historyEvents'] ?? const [],
            'distributions': decoded['distributionEvents'] ?? const [],
          };
          req.response
            ..statusCode = 200
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({'synced': true, ...serverRecords[tid]!}));
        } else if (path == '/api/packages' && req.method == 'GET') {
          req.response
            ..statusCode = 200
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({'packages': serverRecords.values.toList()}));
        } else if (path == '/api/packages/scan' && req.method == 'GET') {
          final code = req.uri.queryParameters['code'] ?? '';
          final parsed = PackageMeshSyncPayload.parseQrCode(code);
          final rec = parsed.trackingId != null ? serverRecords[parsed.trackingId] : null;
          if (rec == null) {
            req.response
              ..statusCode = 404
              ..headers.contentType = ContentType.json
              ..write(jsonEncode({'error': 'Not found'}));
          } else {
            final pkg = rec['package'] as Map<String, dynamic>;
            if (parsed.token != null && parsed.token != pkg['qrToken']) {
              req.response
                ..statusCode = 403
                ..headers.contentType = ContentType.json
                ..write(jsonEncode({'error': 'QR verification token mismatch.'}));
            } else {
              req.response
                ..statusCode = 200
                ..headers.contentType = ContentType.json
                ..write(jsonEncode(rec));
            }
          }
        } else {
          req.response.statusCode = 404;
        }
        await req.response.close();
      });

      final clientDbA = DatabaseHelper(
        factory: databaseFactoryFfi,
        dbPath: inMemoryDatabasePath,
      );
      final clientDbB = DatabaseHelper(
        factory: databaseFactoryFfi,
        dbPath: inMemoryDatabasePath,
      );
      final storeA = InMemoryIdentityStorage();
      final storeB = InMemoryIdentityStorage();
      await storeA.saveIdentity(await MeshIdentity.generate(nickname: 'NodeA'));
      await storeB.saveIdentity(await MeshIdentity.generate(nickname: 'NodeB'));

      final apiUrl = 'http://127.0.0.1:${server.port}';
      final nodeA = MeshService(
        identityStorage: storeA,
        dbHelper: clientDbA,
        customTransport: MockTransport(),
        packageApiClient: PackageApiClient(baseUrl: apiUrl),
        enableBackendSync: false,
      );
      final nodeB = MeshService(
        identityStorage: storeB,
        dbHelper: clientDbB,
        customTransport: MockTransport(),
        packageApiClient: PackageApiClient(baseUrl: apiUrl),
        enableBackendSync: true,
      );
      addTearDown(() async {
        nodeA.dispose();
        nodeB.dispose();
        await clientDbA.close();
        await clientDbB.close();
      });

      await nodeA.initialize();
      await nodeB.initialize();

      // Register while backend sync is disabled -> stays queued in SQLite outbox
      final created = await nodeA.registerReliefPackage(
        itemName: 'Offline-Queued Plasma',
        category: DisasterSupplyCategory.medical,
        quantity: 12,
        unit: 'units',
        sourceWarehouse: 'South Depot',
        destinationCamp: 'North Field Hospital',
        donorName: 'MedAid',
      );
      expect(await nodeA.packageRepo.pendingSyncCount(), 1);
      expect(serverRecords.containsKey(created.trackingId), isFalse);

      // Explicit sync pushes queued package to HTTP backend & clears queue
      final syncA = await nodeA.syncWithBackend();
      expect(syncA.reachable, isTrue);
      expect(syncA.pushed, 1);
      expect(syncA.pendingCount, 0);
      expect(serverRecords.containsKey(created.trackingId), isTrue);

      // Node B pulls server package via sync & verifies QR fallback + tamper 403
      final syncB = await nodeB.syncWithBackend();
      expect(syncB.reachable, isTrue);
      expect(syncB.pulled, 1);

      final pulled = await nodeB.packageRepo.getByTrackingId(created.trackingId);
      expect(pulled?.itemName, 'Offline-Queued Plasma');

      // Seed a server-only package and scan its QR via Node B fallback lookup
      serverRecords['PKG-2026-888'] = {
        'package': {
          'trackingId': 'PKG-2026-888',
          'qrToken': 'RT-SERVER888888',
          'itemName': 'Field Oxygen Concentrators',
          'category': 'medical',
          'quantity': 6,
          'unit': 'units',
          'sourceWarehouse': 'Airport Cargo',
          'destinationCamp': 'East Trauma Tent',
          'donorName': 'UN Relief',
          'assignedVolunteer': 'Unassigned',
          'priority': 'emergency',
          'currentStatus': 'Ready for Pickup',
          'instructions': '',
          'registeredAt': 1700000000000,
          'updatedAt': 1700000001000,
        },
        'history': const [],
        'distributions': const [],
      };
      final scanned = await nodeB.lookupPackageByQr(
        'relieftrack://pkg/PKG-2026-888?t=RT-SERVER888888',
      );
      expect(scanned?.itemName, 'Field Oxygen Concentrators');
      await expectLater(
        () => nodeB.lookupPackageByQr('relieftrack://pkg/PKG-2026-888?t=RT-WRONG'),
        throwsStateError,
      );
    });

    test('Offline QR manifest auto-imports unknown package & rejects PII in QR', () async {
      final dbHelper = DatabaseHelper(
        factory: databaseFactoryFfi,
        dbPath: inMemoryDatabasePath,
      );
      final storage = InMemoryIdentityStorage();
      final identity = await MeshIdentity.generate(nickname: 'ReceiverPhone');
      await storage.saveIdentity(identity);
      final transport = MockTransport();
      final receiverService = MeshService(
        identityStorage: storage,
        dbHelper: dbHelper,
        customTransport: transport,
      );
      await receiverService.initialize();

      try {
        const remotePkg = ReliefPackage(
          trackingId: 'PKG-2026-905',
          qrToken: 'RT-QR905TOKEN',
          itemName: 'Emergency Insulin Coolers',
          category: DisasterSupplyCategory.medical,
          quantity: 18,
          unit: 'coolers',
          sourceWarehouse: 'State Pharma Hub',
          destinationCamp: 'Riverbank Camp B',
          donorName: 'Private Donor Name',
          assignedVolunteer: 'Private Driver Phone',
          priority: PackagePriority.emergency,
          currentStatus: PackageStatus.pickedUp,
          registeredAt: 1700000000000,
          updatedAt: 1700000000000,
        );

        final scanUri = remotePkg.qrScanPayload;
        expect(scanUri, isNot(contains('Private Donor Name')));
        expect(scanUri, isNot(contains('Private Driver Phone')));

        final firstScan = await receiverService.scanAndAutoImportPackage(scanUri);
        expect(firstScan.autoAdded, isTrue);
        expect(firstScan.package?.trackingId, 'PKG-2026-905');
        expect(firstScan.package?.itemName, 'Emergency Insulin Coolers');
        expect(firstScan.package?.quantity, 18);
        expect(firstScan.package?.sourceWarehouse, 'State Pharma Hub');
        expect(firstScan.package?.destinationCamp, 'Riverbank Camp B');
        expect(firstScan.package?.currentStatus, PackageStatus.pickedUp);

        final secondScan = await receiverService.scanAndAutoImportPackage(scanUri);
        expect(secondScan.autoAdded, isFalse);
        expect(secondScan.package?.trackingId, 'PKG-2026-905');

        final invalidScan = await receiverService.scanAndAutoImportPackage('not-a-qr');
        expect(invalidScan.package, isNull);
        expect(invalidScan.autoAdded, isFalse);
      } finally {
        receiverService.dispose();
        await dbHelper.close();
      }
    });

    test('Edge Gateway Bridge pulls 4G driver GPS and relays over BLE to offline survivor', () async {
      final serverRecords = <String, Map<String, dynamic>>{};
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((req) async {
        final path = req.uri.path;
        if (path == '/health' && req.method == 'GET') {
          req.response
            ..statusCode = 200
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({'status': 'ok', 'total_packages': serverRecords.length}));
        } else if (path == '/api/packages/sync' && req.method == 'POST') {
          final bodyText = await utf8.decoder.bind(req).join();
          final decoded = jsonDecode(bodyText) as Map<String, dynamic>;
          final pkg = decoded['package'] as Map<String, dynamic>;
          serverRecords[pkg['trackingId'] as String] = {
            'package': pkg,
            'history': decoded['historyEvents'] ?? const [],
            'distributions': decoded['distributionEvents'] ?? const [],
          };
          req.response
            ..statusCode = 200
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({'synced': true, ...serverRecords[pkg['trackingId']]!}));
        } else if (path == '/api/packages' && req.method == 'GET') {
          req.response
            ..statusCode = 200
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({
              'packages': serverRecords.values.toList(),
              'stats': {'total': serverRecords.length},
            }));
        } else {
          req.response.statusCode = 404;
        }
        await req.response.close();
      });

      final tmpDir = Directory.systemTemp.createTempSync('bitmsg_gateway_test_');
      addTearDown(() async {
        try {
          tmpDir.deleteSync(recursive: true);
        } catch (_) {}
      });

      final driverDb = DatabaseHelper(
        factory: databaseFactoryFfi,
        dbPath: '${tmpDir.path}${Platform.pathSeparator}driver.db',
      );
      final gatewayDb = DatabaseHelper(
        factory: databaseFactoryFfi,
        dbPath: '${tmpDir.path}${Platform.pathSeparator}gateway.db',
      );
      final victimDb = DatabaseHelper(
        factory: databaseFactoryFfi,
        dbPath: '${tmpDir.path}${Platform.pathSeparator}victim.db',
      );

      final driverStore = InMemoryIdentityStorage();
      final gatewayStore = InMemoryIdentityStorage();
      final victimStore = InMemoryIdentityStorage();
      final gatewayIdentity = await MeshIdentity.generate(nickname: 'GatewayPhone');
      await driverStore.saveIdentity(await MeshIdentity.generate(nickname: 'TruckDriver'));
      await gatewayStore.saveIdentity(gatewayIdentity);
      await victimStore.saveIdentity(await MeshIdentity.generate(nickname: 'OfflineVictim'));

      final apiUrl = 'http://127.0.0.1:${server.port}';
      final victimTransport = MockTransport();
      final gatewayTransport = _ForwardingMockTransport(
        onBroadcast: (bytes) {
          victimTransport.simulateIncomingData(gatewayIdentity.deviceId, bytes);
        },
      );

      final driver = MeshService(
        identityStorage: driverStore,
        dbHelper: driverDb,
        customTransport: MockTransport(),
        packageApiClient: PackageApiClient(baseUrl: apiUrl),
        enableBackendSync: false,
      );
      final gateway = MeshService(
        identityStorage: gatewayStore,
        dbHelper: gatewayDb,
        customTransport: gatewayTransport,
        packageApiClient: PackageApiClient(baseUrl: apiUrl),
        enableBackendSync: false,
      );
      final victim = MeshService(
        identityStorage: victimStore,
        dbHelper: victimDb,
        customTransport: victimTransport,
        enableBackendSync: false,
      );

      addTearDown(() async {
        driver.dispose();
        gateway.dispose();
        victim.dispose();
        await driverDb.close();
        await gatewayDb.close();
        await victimDb.close();
      });

      await driver.initialize();
      await gateway.initialize();
      await victim.initialize();

      // 1. Driver registers & logs satellite GPS offline, then catches 4G briefly to upload
      final pkg = await driver.registerReliefPackage(
        itemName: 'Emergency Blood Kits',
        category: DisasterSupplyCategory.medical,
        quantity: 20,
        unit: 'kits',
        sourceWarehouse: 'Central Bank',
        destinationCamp: 'Valley Shelter',
        donorName: 'ReliefNet',
      );
      await driver.updatePackageStatus(
        trackingId: pkg.trackingId,
        newStatus: PackageStatus.readyForPickup,
      );
      await driver.updatePackageStatus(
        trackingId: pkg.trackingId,
        newStatus: PackageStatus.pickedUp,
        notes: 'Highway Mile 12',
        latitude: 28.7041,
        longitude: 77.1025,
      );
      final driverPush = await driver.syncWithBackend();
      expect(driverPush.pushed, 1);

      // 2. Gateway at camp perimeter pulls from server while still out of victim BLE range
      final gwSync = await gateway.syncWithBackend();
      expect(gwSync.pulled, 1);
      expect(gwSync.relayedToMesh, 1);

      // Re-syncing unchanged server data does not spam BLE mesh again
      final gwRepeat = await gateway.syncWithBackend();
      expect(gwRepeat.relayedToMesh, 0);

      // 3. Victim is still offline; when gateway walks into BLE range, pending outbox flushes
      expect(await victim.packageRepo.getByTrackingId(pkg.trackingId), isNull);
      gatewayTransport.simulatePeerDiscovered('victim-ble-node', name: 'OfflineVictim');

      await Future.delayed(const Duration(milliseconds: 250));

      final victimPkg = await victim.packageRepo.getByTrackingId(pkg.trackingId);
      expect(victimPkg, isNotNull);
      expect(victimPkg!.currentStatus, PackageStatus.pickedUp);
      expect(victimPkg.latestLat, closeTo(28.7041, 0.0001));
      expect(victimPkg.latestLng, closeTo(77.1025, 0.0001));
    });
  });
}

class _ForwardingMockTransport extends MockTransport {
  final void Function(Uint8List data) onBroadcast;
  _ForwardingMockTransport({required this.onBroadcast});

  @override
  Future<void> broadcast(Uint8List data) async {
    onBroadcast(data);
  }
}
