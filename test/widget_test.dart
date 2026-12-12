import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:bitmsg/main.dart';
import 'package:bitmsg/protocol/identity/identity_storage.dart';
import 'package:bitmsg/protocol/identity/mesh_identity.dart';
import 'package:bitmsg/protocol/models/crisis_supply_payload.dart';
import 'package:bitmsg/protocol/models/relief_package.dart';
import 'package:bitmsg/services/mesh_service.dart';
import 'package:bitmsg/services/offline_gps_service.dart';
import 'package:bitmsg/services/package_qr_service.dart';
import 'package:bitmsg/storage/database_helper.dart';
import 'package:bitmsg/transport/mock_transport.dart';
import 'package:bitmsg/ui/screens/chat_screen.dart';
import 'package:bitmsg/ui/screens/crisis_hub_screen.dart';
import 'package:bitmsg/ui/screens/diagnostics_screen.dart';
import 'package:bitmsg/ui/screens/nearby_peers_screen.dart';
import 'package:bitmsg/ui/screens/package_detail_screen.dart';
import 'package:bitmsg/ui/screens/package_tracking_hub_screen.dart';
import 'package:bitmsg/ui/screens/register_package_screen.dart';
import 'package:bitmsg/ui/theme/app_theme.dart';
import 'package:bitmsg/ui/widgets/mesh_ui_components.dart';
import 'package:qr_flutter/qr_flutter.dart';

void main() {
  sqfliteFfiInit();

  Future<({
    DatabaseHelper dbHelper,
    MockTransport transport,
    MeshService meshService,
  })> createInitializedMesh({bool withIdentity = true}) async {
    final dbHelper = DatabaseHelper(
      factory: databaseFactoryFfi,
      dbPath: inMemoryDatabasePath,
    );
    final identityStorage = InMemoryIdentityStorage();
    final transport = MockTransport();

    if (withIdentity) {
      final identity = await MeshIdentity.generate(nickname: 'Alice');
      await identityStorage.saveIdentity(identity);
    }

    final meshService = MeshService(
      identityStorage: identityStorage,
      dbHelper: dbHelper,
      customTransport: transport,
    );

    if (withIdentity) {
      await meshService.initialize();
    }

    return (
      dbHelper: dbHelper,
      transport: transport,
      meshService: meshService,
    );
  }

  void configureMobileViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  Future<void> pumpUntilFound(
    WidgetTester tester,
    Finder finder, {
    int maxSteps = 30,
  }) async {
    for (var i = 0; i < maxSteps; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (finder.evaluate().isNotEmpty) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();
      if (finder.evaluate().isNotEmpty) return;
    }
  }

  testWidgets('BitmsgApp renders Liquid Glass onboarding when no identity exists', (
    WidgetTester tester,
  ) async {
    configureMobileViewport(tester);
    final env = await tester.runAsync(
      () => createInitializedMesh(withIdentity: false),
    );
    addTearDown(() async {
      await tester.runAsync(() async {
        env!.meshService.dispose();
        await env.dbHelper.close();
      });
    });

    await tester.pumpWidget(BitmsgApp(
      meshService: env!.meshService,
      hasIdentity: false,
    ));

    await tester.pumpAndSettle();

    expect(find.byType(LiquidGlass), findsWidgets);
    expect(find.text('Welcome to bitmsg'), findsOneWidget);
    expect(find.text('CHOOSE YOUR DISPLAY NAME'), findsOneWidget);
    expect(find.text('Join Mesh Network'), findsOneWidget);
    expect(
      find.text('Ed25519 Signatures · X25519 Key Exchange Active'),
      findsOneWidget,
    );
  });

  testWidgets('ConversationListScreen renders decluttered Liquid Glass home and alert', (
    WidgetTester tester,
  ) async {
    configureMobileViewport(tester);
    final env = await tester.runAsync(() async {
      final setup = await createInitializedMesh();
      setup.transport.simulatePeerDiscovered(
        'peer-marcus-1',
        name: 'Marcus K.',
        rssi: -58,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await setup.meshService.broadcastQuickSos(
        location: 'North Sector Shelter',
        details: 'Generator failure',
        adultsCount: 4,
        injuredCount: 2,
      );
      return setup;
    });
    addTearDown(() async {
      await tester.runAsync(() async {
        env!.meshService.dispose();
        await env.dbHelper.close();
      });
    });

    await tester.pumpWidget(BitmsgApp(
      meshService: env!.meshService,
      hasIdentity: true,
    ));
    await pumpUntilFound(tester, find.text('Public Broadcast Room'));

    expect(find.byType(LiquidGlass), findsWidgets);
    expect(find.text('Alice'), findsOneWidget);
    expect(find.text('OPEN HUB'), findsNothing);
    expect(find.text('BLE Mesh Active'), findsOneWidget);
    expect(find.text('1 nearby'), findsOneWidget);
    expect(find.text('Marcus K.'), findsOneWidget);
    expect(find.text('Public Broadcast Room'), findsOneWidget);
    expect(find.text('DIRECT MESSAGES'), findsOneWidget);
    expect(find.text('Discover Peers'), findsOneWidget);
    expect(
      find.text('1 CRITICAL SOS BEACON(S) IN MESH! Tap to open Disaster & SOS Hub'),
      findsOneWidget,
    );
  });

  testWidgets('NearbyPeersScreen renders BLE radar when empty and nodes when discovered', (
    WidgetTester tester,
  ) async {
    configureMobileViewport(tester);
    final env = await tester.runAsync(() => createInitializedMesh());
    addTearDown(() async {
      await tester.runAsync(() async {
        env!.meshService.dispose();
        await env.dbHelper.close();
      });
    });

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: NearbyPeersScreen(meshService: env!.meshService),
    ));
    await pumpUntilFound(
      tester,
      find.text('Scanning for nearby BLE mesh nodes...'),
    );

    expect(find.text('Discovered Mesh Nodes'), findsOneWidget);
    expect(find.text('Scanning for nearby BLE mesh nodes...'), findsOneWidget);

    await tester.runAsync(() async {
      env.transport.simulatePeerDiscovered(
        '4a:91:c2:08:ef:31',
        name: 'Marcus K.',
        rssi: -58,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await pumpUntilFound(tester, find.text('IN DIRECT BLE RANGE (1)'));

    expect(find.text('IN DIRECT BLE RANGE (1)'), findsOneWidget);
    expect(find.text('2.4 GHz ADV'), findsOneWidget);
    expect(find.text('Marcus K.'), findsOneWidget);
    expect(find.text('-58 dBm'), findsOneWidget);
    expect(find.text('Chat'), findsOneWidget);
  });

  testWidgets('ChatScreen renders decluttered Liquid Glass composer and sends messages', (
    WidgetTester tester,
  ) async {
    configureMobileViewport(tester);
    final env = await tester.runAsync(() async {
      final setup = await createInitializedMesh();
      setup.transport.simulatePeerDiscovered(
        'peer-hana',
        name: 'Dr. Hana',
        rssi: -64,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      return setup;
    });
    addTearDown(() async {
      await tester.runAsync(() async {
        env!.meshService.dispose();
        await env.dbHelper.close();
      });
    });

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: ChatScreen(
        meshService: env!.meshService,
        conversationId: 'peer-hana',
        peerNickname: 'Dr. Hana',
      ),
    ));
    await pumpUntilFound(tester, find.text('Connected in BLE Range'));

    expect(find.text('Dr. Hana'), findsOneWidget);
    expect(find.text('Connected in BLE Range'), findsOneWidget);
    expect(
      find.text('End-to-End Encrypted via X25519 + ChaCha20-Poly1305'),
      findsOneWidget,
    );
    expect(find.text('Need Medic'), findsNothing);

    await tester.enterText(find.byType(TextField), 'Dispatching trauma kit');
    await tester.tap(find.byIcon(Icons.send_rounded));
    await pumpUntilFound(tester, find.text('Dispatching trauma kit'));

    expect(find.text('Dispatching trauma kit'), findsOneWidget);
  });

  testWidgets('CrisisHubScreen renders Liquid Glass telemetry, cards, and supply dialog', (
    WidgetTester tester,
  ) async {
    configureMobileViewport(tester);
    final env = await tester.runAsync(() async {
      final setup = await createInitializedMesh();
      await setup.meshService.broadcastCrisisSupply(
        CrisisSupplyPayload.create(
          type: CrisisRequestType.offer,
          category: DisasterSupplyCategory.water,
          title: '40L Potable Water & Filters',
          details: 'Gravity filtration station running.',
          urgency: CrisisUrgency.standard,
          locationDescription: 'Bridge 4 Checkpoint',
          contactName: 'Marcus K.',
          senderId: 'peer-marcus',
        ),
      );
      return setup;
    });
    addTearDown(() async {
      await tester.runAsync(() async {
        env!.meshService.dispose();
        await env.dbHelper.close();
      });
    });

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: CrisisHubScreen(meshService: env!.meshService),
    ));
    await pumpUntilFound(tester, find.text('40L Potable Water & Filters'));

    expect(find.text('Disaster & SOS Hub'), findsOneWidget);
    expect(find.text('Total Beacons'), findsOneWidget);
    expect(find.text('1-TAP SOS'), findsOneWidget);
    expect(find.text('All Beacons'), findsOneWidget);
    expect(find.text('All Supplies'), findsNothing);
    expect(find.text('40L Potable Water & Filters'), findsOneWidget);
    expect(find.text('Message Peer'), findsOneWidget);

    await tester.tap(find.text('Request / Offer Supplies'));
    await pumpUntilFound(tester, find.text('BROADCAST SUPPLY NEED / SOS'));

    expect(find.text('BROADCAST SUPPLY NEED / SOS'), findsOneWidget);
    expect(find.text('PEOPLE INVOLVED'), findsOneWidget);
    expect(find.text('BROADCAST OVER MESH'), findsOneWidget);
  });

  testWidgets('DiagnosticsScreen renders Liquid Glass identity and 2x2 metrics', (
    WidgetTester tester,
  ) async {
    configureMobileViewport(tester);
    final env = await tester.runAsync(() => createInitializedMesh());
    addTearDown(() async {
      await tester.runAsync(() async {
        env!.meshService.dispose();
        await env.dbHelper.close();
      });
    });

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: DiagnosticsScreen(meshService: env!.meshService),
    ));
    await pumpUntilFound(tester, find.text('Cryptographic Node Identity'));

    expect(find.byType(LiquidGlass), findsWidgets);
    expect(find.text('Mesh Diagnostics & Telemetry'), findsOneWidget);
    expect(find.text('Cryptographic Node Identity'), findsOneWidget);
    expect(find.text('ACTIVE'), findsOneWidget);
    expect(find.text('Connected Peers'), findsOneWidget);
    expect(find.text('Pending Outbox'), findsOneWidget);
    expect(find.text('Sent Messages'), findsOneWidget);
    expect(find.text('Relayed Hops'), findsOneWidget);
    expect(find.text('Flooding Relay Mesh Active'), findsOneWidget);
    expect(find.text('Purge Expired Outbox Messages'), findsOneWidget);
  });

  testWidgets('PackageTrackingHubScreen renders Liquid Glass tracker, roles & packages', (
    WidgetTester tester,
  ) async {
    configureMobileViewport(tester);
    final env = await tester.runAsync(() async {
      final setup = await createInitializedMesh();
      await setup.meshService.registerReliefPackage(
        itemName: 'Cholera Medical Kits',
        category: DisasterSupplyCategory.medical,
        quantity: 60,
        unit: 'kits',
        sourceWarehouse: 'Central Hub',
        destinationCamp: 'Delta Camp',
        donorName: 'MedAid Org',
        priority: PackagePriority.emergency,
      );
      return setup;
    });
    addTearDown(() async {
      await tester.runAsync(() async {
        env!.meshService.dispose();
        await env.dbHelper.close();
      });
    });

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: PackageTrackingHubScreen(meshService: env!.meshService),
    ));
    await pumpUntilFound(tester, find.text('Cholera Medical Kits — 60 kits'));

    expect(find.text('Relief Package Tracker'), findsOneWidget);
    expect(find.text('Total'), findsOneWidget);
    expect(find.text('In Transit'), findsOneWidget);
    expect(find.text('Delivered'), findsNWidgets(2));
    expect(find.text('Alerts'), findsNWidgets(2));
    expect(find.text('Cholera Medical Kits — 60 kits'), findsOneWidget);
    expect(find.text('Register Package'), findsOneWidget);

    // Switch role to Volunteer: Register Package FAB animates out over ~200ms
    await tester.tap(find.text('Volunteer'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Register Package'), findsNothing);
  });

  testWidgets('RegisterPackageScreen & PackageDetailScreen support QR, transitions & delivery', (
    WidgetTester tester,
  ) async {
    configureMobileViewport(tester);
    final env = await tester.runAsync(() async {
      final setup = await createInitializedMesh();
      final pkg = await setup.meshService.registerReliefPackage(
        itemName: 'Emergency Water Tanks',
        category: DisasterSupplyCategory.water,
        quantity: 20,
        unit: 'tanks',
        sourceWarehouse: 'Depot West',
        destinationCamp: 'Camp Horizon',
        donorName: 'WaterAid',
      );
      await setup.meshService.updatePackageStatus(
        trackingId: pkg.trackingId,
        newStatus: PackageStatus.readyForPickup,
      );
      await setup.meshService.updatePackageStatus(
        trackingId: pkg.trackingId,
        newStatus: PackageStatus.pickedUp,
      );
      await setup.meshService.updatePackageStatus(
        trackingId: pkg.trackingId,
        newStatus: PackageStatus.inTransit,
        latitude: 28.6139,
        longitude: 77.2090,
      );
      return (setup: setup, pkg: pkg);
    });
    addTearDown(() async {
      await tester.runAsync(() async {
        env!.setup.meshService.dispose();
        await env.setup.dbHelper.close();
      });
    });

    // Render RegisterPackageScreen standalone and test live registration
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: RegisterPackageScreen(meshService: env!.setup.meshService),
    ));
    await tester.pump();
    await tester.enterText(find.byType(TextField).first, 'Solar Med Fridges');
    await tester.scrollUntilVisible(
      find.text('Register Package & Generate QR'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Register Package & Generate QR'));
    await tester.pump();
    expect(find.text('Register Package & Generate QR'), findsOneWidget);
    await tester.tap(find.text('Register Package & Generate QR'));
    var createdFromUi = false;
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      final pkgs = await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        return env.setup.meshService.packageRepo.getAllPackages();
      });
      if (pkgs != null && pkgs.any((p) => p.itemName == 'Solar Med Fridges')) {
        createdFromUi = true;
        break;
      }
    }
    expect(createdFromUi, isTrue);

    // Render PackageDetailScreen for active In Transit package
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: PackageDetailScreen(
        meshService: env.setup.meshService,
        trackingId: env.pkg.trackingId,
      ),
    ));
    await pumpUntilFound(tester, find.text('Emergency Water Tanks (20 tanks)'));

    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.text('DELIVERY LIFECYCLE'), findsOneWidget);
    expect(find.text('Emergency Water Tanks (20 tanks)'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Confirm Receipt'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Confirm Receipt'));
    await tester.pump();
    expect(find.text('Confirm Receipt'), findsOneWidget);

    await tester.tap(find.text('Confirm Receipt'));
    await pumpUntilFound(tester, find.text('CAMP DISTRIBUTION'));

    expect(find.text('CAMP DISTRIBUTION'), findsOneWidget);
    expect(find.text('Remaining: 20 / 20 tanks'), findsOneWidget);
  });

  testWidgets('Home AppBar shows Package Tracker button & ChatScreen renders package sync card', (
    WidgetTester tester,
  ) async {
    configureMobileViewport(tester);
    final env = await tester.runAsync(() async {
      final setup = await createInitializedMesh();
      await setup.meshService.registerReliefPackage(
        itemName: 'Blanket Bales',
        category: DisasterSupplyCategory.shelter,
        quantity: 30,
        unit: 'bales',
        sourceWarehouse: 'North Depot',
        destinationCamp: 'Meadow Camp',
        donorName: 'ShelterAid',
      );
      return setup;
    });
    addTearDown(() async {
      await tester.runAsync(() async {
        env!.meshService.dispose();
        await env.dbHelper.close();
      });
    });

    final meshService = env!.meshService;
    await tester.pumpWidget(
      BitmsgApp(meshService: meshService, hasIdentity: true),
    );
    await pumpUntilFound(tester, find.textContaining('Blanket Bales'));
    expect(find.byIcon(Icons.inventory_2_rounded), findsOneWidget);
    // Home preview formats [PACKAGE_TRACK_V1]: sync message nicely instead of raw prefix
    expect(find.textContaining('[PACKAGE_TRACK_V1]:'), findsNothing);
    expect(find.textContaining('Blanket Bales'), findsOneWidget);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: ChatScreen(
        meshService: meshService,
        conversationId: 'broadcast',
        peerNickname: 'Public Mesh Broadcast',
      ),
    ));
    await pumpUntilFound(
      tester,
      find.text('Tap to open package tracker & QR details'),
    );
    expect(find.text('Blanket Bales • 30 bales'), findsOneWidget);
    expect(find.text('North Depot → Meadow Camp'), findsOneWidget);
  });

  testWidgets('CrisisHubScreen Dispatch Package pre-fills RegisterPackageScreen & links SOS', (
    WidgetTester tester,
  ) async {
    configureMobileViewport(tester);
    final env = await tester.runAsync(() async {
      final setup = await createInitializedMesh();
      await setup.meshService.broadcastCrisisSupply(
        CrisisSupplyPayload.create(
          type: CrisisRequestType.request,
          category: DisasterSupplyCategory.medical,
          title: 'Need Cold Insulin',
          details: 'Generator out at clinic',
          urgency: CrisisUrgency.critical,
          adultsCount: 3,
          injuredCount: 1,
          locationDescription: 'St. Jude Shelter',
          contactName: 'Dr. Nina',
          senderId: 'peer-nina',
          neededItems: ['Insulin', 'Gauze'],
        ),
      );
      return setup;
    });
    addTearDown(() async {
      await tester.runAsync(() async {
        env!.meshService.dispose();
        await env.dbHelper.close();
      });
    });

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: CrisisHubScreen(meshService: env!.meshService),
    ));
    await pumpUntilFound(tester, find.text('Need Cold Insulin'));

    expect(find.text('Dispatch Package'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Dispatch Package'),
      150,
      scrollable: find
          .descendant(
            of: find.byType(CrisisHubScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(find.text('Dispatch Package'));
    await tester.pump();
    await tester.tap(find.text('Dispatch Package'));
    await pumpUntilFound(
      tester,
      find.text('Linked to SOS Request • Victims & mesh peers automatically see this dispatch.'),
    );

    expect(
      find.descendant(
        of: find.byType(RegisterPackageScreen),
        matching: find.text('Insulin, Gauze'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(RegisterPackageScreen),
        matching: find.text('St. Jude Shelter'),
      ),
      findsOneWidget,
    );

    await tester.scrollUntilVisible(
      find.text('Register Package & Generate QR'),
      250,
      scrollable: find
          .descendant(
            of: find.byType(RegisterPackageScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(find.text('Register Package & Generate QR'));
    await tester.pump();
    await tester.tap(find.text('Register Package & Generate QR'));

    final expectedPill = 'PKG-${DateTime.now().year}-001 • Registered';
    await pumpUntilFound(tester, find.text(expectedPill));
    expect(find.text(expectedPill), findsOneWidget);

    await tester.tap(find.text(expectedPill));
    await pumpUntilFound(tester, find.text('LINKED SOS REQUEST'));
    expect(find.text('LINKED SOS REQUEST'), findsOneWidget);
  });

  testWidgets('PackageDetailScreen captures offline satellite GPS & attaches to checkpoints', (
    WidgetTester tester,
  ) async {
    configureMobileViewport(tester);
    final env = await tester.runAsync(() async {
      final setup = await createInitializedMesh();
      final pkg = await setup.meshService.registerReliefPackage(
        itemName: 'Emergency Blood Plasma',
        category: DisasterSupplyCategory.medical,
        quantity: 12,
        unit: 'units',
        sourceWarehouse: 'Main Blood Bank',
        destinationCamp: 'River Hospital Tent',
        donorName: 'Red Cross',
      );
      return (setup: setup, pkg: pkg);
    });
    addTearDown(() async {
      await tester.runAsync(() async {
        env!.setup.meshService.dispose();
        await env.setup.dbHelper.close();
      });
    });

    final mockGps = OfflineGpsService(
      customCapture: () async => OfflineGpsFix(
        latitude: 28.6139,
        longitude: 77.2090,
        accuracyMeters: 6.4,
        provider: 'satellite_gps',
        timestampMs: DateTime.now().millisecondsSinceEpoch,
        isFresh: true,
      ),
    );

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: PackageDetailScreen(
        meshService: env!.setup.meshService,
        trackingId: env.pkg.trackingId,
        gpsService: mockGps,
      ),
    ));
    await pumpUntilFound(tester, find.text('Capture Satellite GPS'));

    await tester.scrollUntilVisible(
      find.text('Ready for Pickup'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Capture Satellite GPS'));
    await tester.pump();
    await tester.tap(find.text('Capture Satellite GPS'));
    await tester.pump();

    expect(
      find.text('Satellite GNSS (Live) • 28.61390, 77.20900 (±6m) • Works Offline'),
      findsOneWidget,
    );

    ScaffoldMessenger.of(
      tester.element(find.byType(PackageDetailScreen)),
    ).clearSnackBars();
    await tester.scrollUntilVisible(
      find.text('Ready for Pickup'),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Ready for Pickup'));
    await tester.pump();
    await tester.tap(find.text('Ready for Pickup'));
    await pumpUntilFound(tester, find.text('Picked Up'));

    await tester.scrollUntilVisible(
      find.text('GPS: 28.61390, 77.20900'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('GPS: 28.61390, 77.20900'), findsOneWidget);

    final updated = await tester.runAsync(
      () => env.setup.meshService.packageRepo.getByTrackingId(env.pkg.trackingId),
    );
    expect(updated?.latestLat, closeTo(28.6139, 0.0001));
    expect(updated?.latestLng, closeTo(77.2090, 0.0001));
  });

  testWidgets('PackageRouteJourneyCard renders origin, stops in between & destination', (
    WidgetTester tester,
  ) async {
    configureMobileViewport(tester);
    final env = await tester.runAsync(() async {
      final setup = await createInitializedMesh();
      final pkg = await setup.meshService.registerReliefPackage(
        itemName: 'Emergency Solar Lamps',
        category: DisasterSupplyCategory.power,
        quantity: 25,
        unit: 'units',
        sourceWarehouse: 'Warehouse Alpha',
        destinationCamp: 'Camp Omega',
        donorName: 'ReliefNet',
        assignedVolunteer: 'Driver Vikram',
      );
      await setup.meshService.updatePackageStatus(
        trackingId: pkg.trackingId,
        newStatus: PackageStatus.readyForPickup,
        notes: 'Bay 3 Loading Dock',
        latitude: 28.6139,
        longitude: 77.2090,
      );
      await setup.meshService.updatePackageStatus(
        trackingId: pkg.trackingId,
        newStatus: PackageStatus.pickedUp,
        notes: 'Loaded onto Jeep',
      );
      await setup.meshService.updatePackageStatus(
        trackingId: pkg.trackingId,
        newStatus: PackageStatus.inTransit,
        notes: 'Bridge 4 Checkpost',
        latitude: 28.7041,
        longitude: 77.1025,
      );
      return (setup: setup, pkg: pkg);
    });
    addTearDown(() async {
      await tester.runAsync(() async {
        env!.setup.meshService.dispose();
        await env.setup.dbHelper.close();
      });
    });

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: PackageDetailScreen(
        meshService: env!.setup.meshService,
        trackingId: env.pkg.trackingId,
      ),
    ));
    await pumpUntilFound(tester, find.text('ROUTE JOURNEY & STOPS'));

    expect(find.text('ROUTE JOURNEY & STOPS'), findsOneWidget);
    expect(find.text('3 Stops In Between'), findsOneWidget);
    expect(find.text('OFFLINE GPS SPATIAL PLOT'), findsOneWidget);
    expect(find.textContaining('2 GPS pins'), findsOneWidget);
    expect(find.text('Full-Screen QR'), findsOneWidget);
    expect(find.text('Save QR PNG'), findsOneWidget);
    expect(find.text('Origin • Warehouse Alpha'), findsOneWidget);
    expect(find.text('Stop 3: Bridge 4 Checkpost'), findsOneWidget);
    expect(find.text('Pin: 28.70410, 77.10250'), findsOneWidget);
    expect(find.text('Destination • Camp Omega'), findsOneWidget);
  });

  testWidgets('PackageTrackingHubScreen camera QR scan auto-adds offline package & opens detail', (
    WidgetTester tester,
  ) async {
    configureMobileViewport(tester);
    final env = await tester.runAsync(() async => await createInitializedMesh());
    addTearDown(() async {
      await tester.runAsync(() async {
        env!.meshService.dispose();
        await env.dbHelper.close();
      });
    });

    const scannedQr =
        'relieftrack://pkg/PKG-2026-777?t=RT-CAM777&i=Trauma%20Kits&c=medical&q=15&u=boxes&w=Sector%20Depot&d=Hill%20Camp&p=emergency&s=inTransit';

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: PackageTrackingHubScreen(
        meshService: env!.meshService,
        qrService: PackageQrService(
          customCameraScan: () async => scannedQr,
        ),
      ),
    ));
    await pumpUntilFound(tester, find.byIcon(Icons.qr_code_scanner_rounded));

    await tester.tap(find.byIcon(Icons.qr_code_scanner_rounded));
    await pumpUntilFound(tester, find.text('Camera QR Scan (Auto-Add)'));

    await tester.tap(find.text('Camera QR Scan (Auto-Add)'));
    await pumpUntilFound(tester, find.text('Trauma Kits (15 boxes)'));

    expect(find.text('PKG-2026-777'), findsWidgets);
    expect(find.text('Trauma Kits (15 boxes)'), findsOneWidget);
    expect(find.text('Origin • Sector Depot'), findsOneWidget);
    expect(find.text('Destination • Hill Camp'), findsOneWidget);

    final stored = await tester.runAsync(
      () => env.meshService.packageRepo.getByTrackingId('PKG-2026-777'),
    );
    expect(stored?.itemName, 'Trauma Kits');
    expect(stored?.quantity, 15);
  });
}
