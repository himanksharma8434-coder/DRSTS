import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:cryptography/cryptography.dart';
import '../protocol/cache/dedup_cache.dart';
import '../protocol/crypto/mesh_crypto.dart';
import '../protocol/identity/identity_storage.dart';
import '../protocol/identity/mesh_identity.dart';
import '../protocol/models/crisis_supply_payload.dart';
import '../protocol/models/message_envelope.dart';
import '../protocol/models/relief_package.dart';
import '../protocol/relay/relay_engine.dart';
import '../protocol/serialization/envelope_serializer.dart';
import '../protocol/transport/chunk_model.dart';
import '../protocol/transport/chunker.dart';
import '../protocol/transport/reassembler.dart';
import '../storage/database_helper.dart';
import '../storage/models/peer.dart';
import '../storage/models/pending_message.dart';
import '../storage/models/stored_message.dart';
import '../storage/repositories/message_repository.dart';
import '../storage/repositories/package_repository.dart';
import '../storage/repositories/peer_repository.dart';
import '../storage/repositories/pending_message_repository.dart';
import '../transport/android/android_ble_transport.dart';
import '../transport/ios/ios_ble_transport.dart';
import '../transport/mock_transport.dart';
import '../transport/transport_interface.dart';
import 'package_api_client.dart';

/// Single entry point connecting UI ↔ Protocol ↔ Storage ↔ BLE Transport.
class MeshService extends ChangeNotifier {
  final IdentityStorageInterface identityStorage;
  final DatabaseHelper dbHelper;

  late MessageRepository messageRepo;
  late PackageRepository packageRepo;
  late PeerRepository peerRepo;
  late PendingMessageRepository pendingRepo;

  ReliefUserRole _activeReliefRole = ReliefUserRole.admin;

  late Transport transport;
  late DedupCache _dedupCache;
  late RelayEngine _relayEngine;
  late Reassembler _reassembler;

  MeshIdentity? _currentIdentity;
  bool _isInitialized = false;

  // Real-time streams
  final StreamController<StoredMessage> _messageReceivedCtrl =
      StreamController.broadcast();
  final StreamController<List<DiscoveredPeer>> _nearbyPeersCtrl =
      StreamController.broadcast();

  final Map<String, DiscoveredPeer> _activePeers = {};

  // Diagnostics & backend sync state
  int _totalRelayedCount = 0;
  int _totalSentCount = 0;
  int _totalReceivedCount = 0;
  late PackageApiClient packageApi;
  final bool _backendSyncEnabled;
  bool _backendReachable = false;
  bool _syncInFlight = false;
  int _pendingBackendSyncCount = 0;
  int? _lastBackendSyncAt;
  final Duration _autoSyncInterval;
  Timer? _autoSyncTimer;
  bool _disposed = false;

  MeshService({
    IdentityStorageInterface? identityStorage,
    DatabaseHelper? dbHelper,
    Transport? customTransport,
    PackageApiClient? packageApiClient,
    bool? enableBackendSync,
    Duration autoSyncInterval = const Duration(seconds: 15),
  })  : identityStorage = identityStorage ?? SecureIdentityStorage(),
        dbHelper = dbHelper ?? DatabaseHelper(),
        packageApi = packageApiClient ?? PackageApiClient(),
        _backendSyncEnabled = enableBackendSync ?? (customTransport == null),
        _autoSyncInterval = autoSyncInterval {
    messageRepo = MessageRepository(this.dbHelper);
    packageRepo = PackageRepository(this.dbHelper);
    peerRepo = PeerRepository(this.dbHelper);
    pendingRepo = PendingMessageRepository(this.dbHelper);

    if (customTransport != null) {
      transport = customTransport;
    } else if (!kIsWeb && Platform.isAndroid) {
      transport = AndroidBleTransport();
    } else if (!kIsWeb && Platform.isIOS) {
      transport = IosBleTransport();
    } else {
      transport = MockTransport();
    }
  }

  bool get isInitialized => _isInitialized;
  MeshIdentity? get currentIdentity => _currentIdentity;
  Stream<StoredMessage> get onMessageReceived => _messageReceivedCtrl.stream;
  Stream<List<DiscoveredPeer>> get nearbyPeersStream => _nearbyPeersCtrl.stream;
  List<DiscoveredPeer> get nearbyPeers => _activePeers.values.toList();
  int get totalRelayedCount => _totalRelayedCount;
  ReliefUserRole get activeReliefRole => _activeReliefRole;
  bool get isBackendSyncEnabled => _backendSyncEnabled;
  bool get isBackendReachable => _backendReachable;
  int get pendingBackendSyncCount => _pendingBackendSyncCount;
  int? get lastBackendSyncAt => _lastBackendSyncAt;
  String get backendBaseUrl => packageApi.baseUrl;

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  void setActiveReliefRole(ReliefUserRole role) {
    if (_activeReliefRole == role) return;
    _activeReliefRole = role;
    _safeNotify();
  }

  Future<void> setBackendBaseUrl(String rawUrl) async {
    packageApi.setBaseUrl(rawUrl);
    _safeNotify();
    if (_backendSyncEnabled) {
      await syncWithBackend();
    }
  }

  /// Initializes identity, protocol engines, storage, and BLE transport.
  Future<bool> initialize() async {
    _currentIdentity = await identityStorage.loadIdentity();
    if (_currentIdentity == null) {
      return false; // Requires onboarding identity creation
    }

    _setupProtocolEngines();
    // One-time migration: clean up legacy MAC-address peer entries
    await _cleanupLegacyPeers();
    await _startMeshTransport();
    _pendingBackendSyncCount = await packageRepo.pendingSyncCount();
    _isInitialized = true;
    _safeNotify();
    if (_backendSyncEnabled) {
      _startAutoSyncTimer();
      unawaited(syncWithBackend());
    }
    return true;
  }

  void _startAutoSyncTimer() {
    _autoSyncTimer?.cancel();
    if (!_backendSyncEnabled || _disposed) return;
    _autoSyncTimer = Timer.periodic(_autoSyncInterval, (_) {
      if (!_disposed && _isInitialized && _backendSyncEnabled && !_syncInFlight) {
        unawaited(syncWithBackend());
      }
    });
  }

  /// Called after onboarding generates a new identity.
  Future<void> setIdentity(MeshIdentity identity) async {
    await identityStorage.saveIdentity(identity);
    _currentIdentity = identity;
    _setupProtocolEngines();
    await _startMeshTransport();
    _isInitialized = true;
    notifyListeners();
    if (_backendSyncEnabled) {
      _startAutoSyncTimer();
      unawaited(syncWithBackend());
    }
  }

  /// Updates the local user's display nickname.
  Future<void> updateNickname(String nickname) async {
    if (_currentIdentity == null) return;
    _currentIdentity = _currentIdentity!.copyWith(nickname: nickname);
    await identityStorage.saveIdentity(_currentIdentity!);
    notifyListeners();
  }

  void _setupProtocolEngines() {
    _dedupCache = DedupCache();
    _reassembler = Reassembler();
    _relayEngine = RelayEngine(
      myDeviceId: _currentIdentity!.deviceId,
      dedupCache: _dedupCache,
      signatureVerifier: _verifyMessageSignature,
    );
  }

  bool _transportStarted = false;
  final List<StreamSubscription> _transportSubs = [];

  Future<void> _startMeshTransport() async {
    if (_transportStarted) {
      // Already listening — just restart scan/advertise
      await transport.stopScanning();
      await transport.startAdvertising();
      await transport.startScanning();
      return;
    }
    _transportStarted = true;

    // Transport incoming data listener
    _transportSubs.add(transport.incomingData.listen(_handleIncomingBleData));

    // Peer discovered listener
    _transportSubs.add(transport.peerDiscovered.listen((peer) {
      _activePeers[peer.peerId] = peer;
      _nearbyPeersCtrl.add(_activePeers.values.toList());

      // Attempt store-and-forward outbox delivery
      _flushPendingMessagesForPeer(peer.peerId);
      _flushBroadcastPendingMessages();
      notifyListeners();
    }));

    // Peer lost listener
    _transportSubs.add(transport.peerLost.listen((peerId) {
      _activePeers.remove(peerId);
      _nearbyPeersCtrl.add(_activePeers.values.toList());
      notifyListeners();
    }));

    // Start BLE scanning and advertising
    await transport.startAdvertising();
    await transport.startScanning();
  }

  /// Process incoming raw BLE bytes chunk from a peer.
  Future<void> _handleIncomingBleData(
      ({String peerId, Uint8List data}) incoming) async {
    try {
      final chunk = MessageChunk.fromBytes(incoming.data);
      final completeEnvelopeBytes = _reassembler.addChunk(chunk);

      if (completeEnvelopeBytes == null) return; // Still buffering chunks

      final envelope = EnvelopeSerializer.decode(completeEnvelopeBytes);
      final decision = await _relayEngine.evaluate(envelope);

      if (decision.isDropped) return;

      // 1. Local display decision
      if (decision.shouldDisplayLocally) {
        _totalReceivedCount++;
        await _processIncomingMessage(envelope);
      }

      // 2. Rebroadcast decision (mesh relay hop)
      if (decision.envelopeToRebroadcast != null) {
        _totalRelayedCount++;
        final rebroadcastBytes =
            EnvelopeSerializer.encode(decision.envelopeToRebroadcast!);
        final chunks = Chunker.chunkEnvelope(
          messageId: decision.envelopeToRebroadcast!.messageId,
          payloadBytes: rebroadcastBytes,
        );
        for (final c in chunks) {
          await transport.broadcast(c.toBytes());
        }
      }
    } catch (e) {
      debugPrint('Error processing incoming mesh chunk: $e');
    }
  }

  /// Process fully verified and assembled envelope for local display & storage.
  Future<void> _processIncomingMessage(MessageEnvelope envelope) async {

    final existingPeer = await peerRepo.getPeerById(envelope.senderId);

    final updatedPublicKeyBase64 = envelope.senderPublicKey != null
        ? base64Encode(envelope.senderPublicKey!)
        : (existingPeer?.publicKeyBase64 ?? '');

    final updatedEncKeyBase64 = envelope.senderEncryptionKey != null
        ? base64Encode(envelope.senderEncryptionKey!)
        : existingPeer?.encryptionKeyBase64;

    final updatedNickname = (envelope.senderNickname != null && envelope.senderNickname!.isNotEmpty)
        ? envelope.senderNickname
        : existingPeer?.nickname;

    await peerRepo.upsertPeer(Peer(
      deviceId: envelope.senderId,
      publicKeyBase64: updatedPublicKeyBase64,
      encryptionKeyBase64: updatedEncKeyBase64,
      nickname: updatedNickname,
      lastSeen: DateTime.now().millisecondsSinceEpoch,
    ));

    String decryptedBody;

    if (envelope.recipientId == null) {
      // Broadcast message — cleartext UTF-8 string
      decryptedBody = utf8.decode(envelope.payload);
    } else {
      // Direct message — decrypt via X25519 / ChaCha20-Poly1305
      try {
        final senderEncKeyBytes = envelope.senderEncryptionKey ??
            (await peerRepo.getPeerById(envelope.senderId))?.encryptionKeyBytes;

        if (senderEncKeyBytes != null && senderEncKeyBytes.length >= 32) {
          final senderXKey = SimplePublicKey(
            senderEncKeyBytes,
            type: KeyPairType.x25519,
          );
          final decryptedBytes = await MeshCrypto.decryptDirectMessage(
            encryptedPayload: envelope.payload,
            recipientX25519KeyPair: _currentIdentity!.x25519KeyPair,
            senderX25519PublicKey: senderXKey,
          );
          decryptedBody = utf8.decode(decryptedBytes);
        } else {
          decryptedBody = utf8.decode(envelope.payload); // Cleartext fallback
        }
      } catch (e) {
        // Fallback to UTF-8 if unencrypted or error
        try {
          decryptedBody = utf8.decode(envelope.payload);
        } catch (_) {
          decryptedBody = '[Encrypted Message]';
        }
      }
    }

    final conversationId = envelope.recipientId == null
        ? 'broadcast'
        : envelope.senderId;

    final storedMsg = StoredMessage(
      id: envelope.messageId,
      conversationId: conversationId,
      senderId: envelope.senderId,
      recipientId: envelope.recipientId,
      body: decryptedBody,
      timestamp: envelope.timestamp,
      status: DeliveryStatus.delivered,
      direction: MessageDirection.incoming,
    );

    await messageRepo.insertMessage(storedMsg);

    final pkgSync = PackageMeshSyncPayload.tryParse(decryptedBody);
    if (pkgSync != null) {
      await packageRepo.applyRemoteSync(pkgSync);
      await _queueAndPushPackage(pkgSync.package.trackingId);
    }

    _messageReceivedCtrl.add(storedMsg);
    _safeNotify();
  }

  /// Signature verification callback used by RelayEngine.
  ///
  /// Uses Trust-On-First-Use (TOFU): unknown peers are accepted to allow
  /// initial key exchange, but known peers with stored keys must pass
  /// Ed25519 signature verification. Crypto errors reject the message.
  Future<bool> _verifyMessageSignature({
    required String senderId,
    required Uint8List signableBytes,
    required Uint8List signature,
  }) async {
    final peer = await peerRepo.getPeerById(senderId);
    if (peer == null || peer.publicKeyBytes.length < 32) {
      // TOFU: Accept first message from unknown peers to allow key exchange
      debugPrint('Signature: TOFU accept for unknown/incomplete peer $senderId');
      return true;
    }

    try {
      final publicKey = SimplePublicKey(
        peer.publicKeyBytes,
        type: KeyPairType.ed25519,
      );
      return await MeshCrypto.verifySignature(
        bytes: signableBytes,
        signatureBytes: signature,
        publicKey: publicKey,
      );
    } catch (e) {
      debugPrint('Signature verification error for $senderId: $e');
      return false; // Reject messages with invalid/corrupt signatures
    }
  }

  /// Sends a new message (direct 1-on-1 or broadcast).
  Future<StoredMessage> sendMessage({
    required String? recipientId,
    required String body,
  }) async {
    if (_currentIdentity == null) {
      throw StateError('Identity not initialized');
    }

    final conversationId = recipientId ?? 'broadcast';
    final payloadBytes = Uint8List.fromList(utf8.encode(body));

    Uint8List envelopePayload;

    if (recipientId == null) {
      // Broadcast cleartext payload
      envelopePayload = payloadBytes;
    } else {
      // Direct message E2E encryption
      final peer = await peerRepo.getPeerById(recipientId);
      if (peer != null && peer.encryptionKeyBytes != null && peer.encryptionKeyBytes!.length >= 32) {
        final recipientXKey = SimplePublicKey(
          peer.encryptionKeyBytes!,
          type: KeyPairType.x25519,
        );
        envelopePayload = await MeshCrypto.encryptDirectMessage(
          plaintextPayload: payloadBytes,
          senderX25519KeyPair: _currentIdentity!.x25519KeyPair,
          recipientX25519PublicKey: recipientXKey,
        );
      } else {
        envelopePayload = payloadBytes; // Cleartext fallback until key exchange completes
      }
    }

    final edPubBytes = Uint8List.fromList(_currentIdentity!.ed25519PublicKey.bytes);
    final xPubBytes = Uint8List.fromList(_currentIdentity!.x25519PublicKey.bytes);

    final tempEnvelope = MessageEnvelope.create(
      senderId: _currentIdentity!.deviceId,
      senderNickname: _currentIdentity!.nickname,
      senderPublicKey: edPubBytes,
      senderEncryptionKey: xPubBytes,
      recipientId: recipientId,
      ttl: 6,
      payload: envelopePayload,
      signature: Uint8List(64), // Signature placeholder
    );

    final signature = await MeshCrypto.signBytes(
      bytes: tempEnvelope.getSignableBytes(),
      keyPair: _currentIdentity!.ed25519KeyPair,
    );

    final finalEnvelope = MessageEnvelope.create(
      messageId: tempEnvelope.messageId,
      senderId: _currentIdentity!.deviceId,
      senderNickname: _currentIdentity!.nickname,
      senderPublicKey: edPubBytes,
      senderEncryptionKey: xPubBytes,
      recipientId: recipientId,
      ttl: 6,
      timestamp: tempEnvelope.timestamp,
      payload: envelopePayload,
      signature: signature,
    );

    // Register our own message in dedup cache so we don't process rebroadcasted loops of it
    _dedupCache.add(finalEnvelope.messageId);

    final storedMsg = StoredMessage(
      id: finalEnvelope.messageId,
      conversationId: conversationId,
      senderId: _currentIdentity!.deviceId,
      recipientId: recipientId,
      body: body,
      timestamp: finalEnvelope.timestamp,
      status: DeliveryStatus.pending,
      direction: MessageDirection.outgoing,
    );

    await messageRepo.insertMessage(storedMsg);
    _totalSentCount++;

    final serializedEnvelope = EnvelopeSerializer.encode(finalEnvelope);
    final chunks = Chunker.chunkEnvelope(
      messageId: finalEnvelope.messageId,
      payloadBytes: serializedEnvelope,
    );

    // Try sending over active transport if any connected peer/relay is available
    final hasActiveConnections = transport.connectedPeers.isNotEmpty;

    if (hasActiveConnections) {
      for (final chunk in chunks) {
        if (recipientId != null) {
          await transport.send(recipientId, chunk.toBytes());
        } else {
          await transport.broadcast(chunk.toBytes());
        }
        await Future.delayed(const Duration(milliseconds: 12));
      }
      await messageRepo.updateStatus(finalEnvelope.messageId, DeliveryStatus.sent);
    } else {
      // Store and forward outbox queue
      await pendingRepo.enqueue(PendingMessage(
        messageId: finalEnvelope.messageId,
        recipientId: recipientId ?? 'broadcast',
        envelopeBytes: serializedEnvelope,
        createdAt: DateTime.now().millisecondsSinceEpoch,
        expiresAt: DateTime.now()
            .add(PendingMessageRepository.defaultExpiry)
            .millisecondsSinceEpoch,
      ));
    }

    notifyListeners();
    return storedMsg;
  }

  /// Flushes pending outbox messages when a target peer comes into range.
  Future<void> _flushPendingMessagesForPeer(String peerId) async {
    final pendingList = await pendingRepo.getForRecipient(peerId);
    for (final pending in pendingList) {
      try {
        final chunks = Chunker.chunkEnvelope(
          messageId: pending.messageId,
          payloadBytes: pending.envelopeBytes,
        );
        for (final c in chunks) {
          await transport.send(peerId, c.toBytes());
        }
        await pendingRepo.remove(pending.messageId);
        await messageRepo.updateStatus(pending.messageId, DeliveryStatus.sent);
      } catch (_) {
        await pendingRepo.markAttempt(pending.messageId);
      }
    }
  }

  /// Flushes pending broadcast messages when any peer becomes available.
  Future<void> _flushBroadcastPendingMessages() async {
    if (transport.connectedPeers.isEmpty) return;

    final pendingList = await pendingRepo.getForRecipient('broadcast');
    for (final pending in pendingList) {
      try {
        final chunks = Chunker.chunkEnvelope(
          messageId: pending.messageId,
          payloadBytes: pending.envelopeBytes,
        );
        for (final c in chunks) {
          await transport.broadcast(c.toBytes());
        }
        await pendingRepo.remove(pending.messageId);
        await messageRepo.updateStatus(pending.messageId, DeliveryStatus.sent);
      } catch (_) {
        await pendingRepo.markAttempt(pending.messageId);
      }
    }
  }

  /// One-time migration: remove MAC-address-based peer entries from earlier versions.
  Future<void> _cleanupLegacyPeers() async {
    try {
      final legacyPeers = await peerRepo.getAllPeers();
      for (final p in legacyPeers) {
        if (p.deviceId.contains(':')) {
          await peerRepo.deletePeer(p.deviceId);
        }
      }
    } catch (e) {
      debugPrint('Legacy peer cleanup error: $e');
    }
  }

  /// Broadcasts a structured natural crisis supply request or offer over the mesh.
  Future<StoredMessage> broadcastCrisisSupply(CrisisSupplyPayload payload) async {
    final body = payload.toEncodedMessage();
    return await sendMessage(
      recipientId: null, // Broadcast to all nearby mesh devices
      body: body,
    );
  }

  /// Broadcasts an immediate Critical SOS Beacon over the mesh.
  Future<StoredMessage> broadcastQuickSos({
    required String location,
    required String details,
    int adultsCount = 1,
    int childrenCount = 0,
    int injuredCount = 0,
    List<String> neededItems = const [],
  }) async {
    if (_currentIdentity == null) {
      throw StateError('Identity not initialized');
    }

    final payload = CrisisSupplyPayload.create(
      type: CrisisRequestType.request,
      category: DisasterSupplyCategory.rescue,
      title: 'EMERGENCY SOS: Immediate Rescue & Assistance Needed',
      details: details.isNotEmpty ? details : 'Immediate emergency assistance required.',
      urgency: CrisisUrgency.critical,
      adultsCount: adultsCount,
      childrenCount: childrenCount,
      injuredCount: injuredCount,
      locationDescription: location,
      contactName: _currentIdentity!.nickname ?? 'Survivor-${_currentIdentity!.deviceId.substring(0, 4)}',
      senderId: _currentIdentity!.deviceId,
      neededItems: neededItems.isNotEmpty ? neededItems : ['Emergency Rescue', 'Medical Aid'],
    );

    return await broadcastCrisisSupply(payload);
  }

  /// Retrieves all crisis beacons from the mesh message history.
  Future<List<CrisisSupplyPayload>> getCrisisBeacons() async {
    final broadcastMessages = await messageRepo.getConversationHistory('broadcast');
    final Map<String, CrisisSupplyPayload> beaconsById = {};

    for (final msg in broadcastMessages) {
      final parsed = CrisisSupplyPayload.tryParse(msg.body);
      if (parsed != null) {
        // Keep the latest beacon state by ID
        beaconsById[parsed.id] = parsed;
      }
    }

    final list = beaconsById.values.toList();
    // Sort: Critical beacons first, then descending by timestamp
    list.sort((a, b) {
      if (a.urgency == CrisisUrgency.critical && b.urgency != CrisisUrgency.critical) {
        return -1;
      }
      if (b.urgency == CrisisUrgency.critical && a.urgency != CrisisUrgency.critical) {
        return 1;
      }
      return b.timestamp.compareTo(a.timestamp);
    });

    return list;
  }

  String get _actorName {
    final id = _currentIdentity;
    if (id == null) return 'Operator';
    return id.nickname ??
        'User-${id.deviceId.length >= 4 ? id.deviceId.substring(0, 4) : id.deviceId}';
  }

  /// Registers a relief package locally and broadcasts sync state across BLE mesh.
  Future<ReliefPackage> registerReliefPackage({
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
  }) async {
    if (_activeReliefRole != ReliefUserRole.admin &&
        _activeReliefRole != ReliefUserRole.warehouseManager) {
      throw StateError(
        'Only Admin or Warehouse Manager roles can register relief packages.',
      );
    }

    final res = await packageRepo.createPackage(
      itemName: itemName,
      category: category,
      quantity: quantity,
      unit: unit,
      weightKg: weightKg,
      sourceWarehouse: sourceWarehouse,
      destinationCamp: destinationCamp,
      donorName: donorName,
      assignedVolunteer: assignedVolunteer,
      priority: priority,
      instructions: instructions,
      linkedBeaconId: linkedBeaconId,
      registeredBy: _actorName,
      registeredRole: _activeReliefRole,
    );

    await _queueAndPushPackage(res.package.trackingId);

    if (_currentIdentity != null) {
      final syncMsg = PackageMeshSyncPayload(
        package: res.package,
        historyEvent: res.event,
      ).toEncodedMessage();
      await sendMessage(recipientId: null, body: syncMsg);
    } else {
      _safeNotify();
    }

    return res.package;
  }

  /// Updates a package's lifecycle status with role/state-machine checks and mesh sync.
  Future<ReliefPackage> updatePackageStatus({
    required String trackingId,
    required PackageStatus newStatus,
    String notes = '',
    double? latitude,
    double? longitude,
    String? assignVolunteer,
  }) async {
    final res = await packageRepo.transitionStatus(
      trackingId: trackingId,
      newStatus: newStatus,
      role: _activeReliefRole,
      updatedBy: _actorName,
      notes: notes,
      latitude: latitude,
      longitude: longitude,
      assignVolunteer: assignVolunteer,
    );

    await _queueAndPushPackage(res.package.trackingId);

    if (_currentIdentity != null) {
      final syncMsg = PackageMeshSyncPayload(
        package: res.package,
        historyEvent: res.event,
      ).toEncodedMessage();
      await sendMessage(recipientId: null, body: syncMsg);
    } else {
      _safeNotify();
    }

    return res.package;
  }

  /// Confirms package arrival & received/damaged/missing counts at the relief camp.
  Future<ReliefPackage> confirmPackageDelivery({
    required String trackingId,
    required int receivedQuantity,
    int damagedQuantity = 0,
    int missingQuantity = 0,
    String remarks = '',
  }) async {
    final res = await packageRepo.confirmDelivery(
      trackingId: trackingId,
      role: _activeReliefRole,
      confirmedBy: _actorName,
      receivedQuantity: receivedQuantity,
      damagedQuantity: damagedQuantity,
      missingQuantity: missingQuantity,
      remarks: remarks,
    );

    await _queueAndPushPackage(res.package.trackingId);

    if (_currentIdentity != null) {
      final syncMsg = PackageMeshSyncPayload(
        package: res.package,
        historyEvent: res.event,
      ).toEncodedMessage();
      await sendMessage(recipientId: null, body: syncMsg);
    } else {
      _safeNotify();
    }

    return res.package;
  }

  /// Records camp distribution quantities while preventing over-distribution.
  Future<ReliefPackage> recordPackageDistribution({
    required String trackingId,
    required int quantityDistributed,
    int beneficiariesCount = 0,
    String remarks = '',
  }) async {
    final res = await packageRepo.recordDistribution(
      trackingId: trackingId,
      role: _activeReliefRole,
      recordedBy: _actorName,
      quantityDistributed: quantityDistributed,
      beneficiariesCount: beneficiariesCount,
      remarks: remarks,
    );

    await _queueAndPushPackage(res.package.trackingId);

    if (_currentIdentity != null) {
      final syncMsg = PackageMeshSyncPayload(
        package: res.package,
        historyEvent: res.statusEvent,
        distributionEvent: res.distribution,
      ).toEncodedMessage();
      await sendMessage(recipientId: null, body: syncMsg);
    } else {
      _safeNotify();
    }

    return res.package;
  }

  /// Validates and resolves a scanned QR payload or Tracking ID (local SQLite first, backend fallback).
  Future<ReliefPackage?> lookupPackageByQr(String rawCode) async {
    final local = await packageRepo.lookupByQr(rawCode);
    if (local != null) return local;
    if (!_backendSyncEnabled) return null;
    try {
      final remote = await packageApi.scanQr(rawCode);
      if (remote == null) return null;
      await packageRepo.applyFullRemoteRecord(
        package: remote.package,
        history: remote.history,
        distributions: remote.distributions,
      );
      _backendReachable = true;
      _safeNotify();
      return remote.package;
    } on PackageApiException catch (e) {
      if (e.statusCode == 403) {
        throw StateError('QR verification token mismatch.');
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Resolves a scanned QR code locally or remotely, or automatically imports
  /// an unknown offline `relieftrack://pkg/...` QR manifest into SQLite + BLE mesh.
  Future<({ReliefPackage? package, bool autoAdded})> scanAndAutoImportPackage(
    String rawCode,
  ) async {
    final existing = await lookupPackageByQr(rawCode);
    if (existing != null) {
      return (package: existing, autoAdded: false);
    }

    final imported = await packageRepo.importPackageFromQr(
      rawCode,
      importedBy: _actorName,
      importedRole: _activeReliefRole,
    );
    if (imported == null) {
      return (package: null, autoAdded: false);
    }

    await _queueAndPushPackage(imported.package.trackingId);
    if (_currentIdentity != null) {
      final syncMsg = PackageMeshSyncPayload(
        package: imported.package,
        historyEvent: imported.event,
      ).toEncodedMessage();
      await sendMessage(recipientId: null, body: syncMsg);
    } else {
      _safeNotify();
    }
    return (package: imported.package, autoAdded: true);
  }

  Future<void> _queueAndPushPackage(String trackingId) async {
    await packageRepo.markPendingSync(trackingId);
    _pendingBackendSyncCount = await packageRepo.pendingSyncCount();
    if (_backendSyncEnabled && !_disposed) {
      unawaited(_pushSinglePackage(trackingId));
    }
  }

  Future<void> _pushSinglePackage(String trackingId) async {
    try {
      final pkg = await packageRepo.getByTrackingId(trackingId);
      if (pkg == null) return;
      final hist = await packageRepo.getHistory(trackingId);
      final dists = await packageRepo.getDistributions(trackingId);
      await packageApi.syncPackageBundle(
        package: pkg,
        history: hist,
        distributions: dists,
      );
      await packageRepo.clearPendingSync(trackingId);
      _backendReachable = true;
      _lastBackendSyncAt = DateTime.now().millisecondsSinceEpoch;
      _pendingBackendSyncCount = await packageRepo.pendingSyncCount();
      _safeNotify();
    } catch (_) {
      _backendReachable = false;
      _safeNotify();
    }
  }

  /// Synchronizes queued offline packages up to the FastAPI backend, pulls
  /// remote updates, and acts as an Edge Gateway bridging newly pulled updates
  /// out into the offline BLE mesh (or broadcast outbox for nearby shelters).
  Future<({bool reachable, int pushed, int pulled, int relayedToMesh, int pendingCount})>
      syncWithBackend() async {
    if (_syncInFlight) {
      return (
        reachable: _backendReachable,
        pushed: 0,
        pulled: 0,
        relayedToMesh: 0,
        pendingCount: _pendingBackendSyncCount,
      );
    }
    _syncInFlight = true;
    var pushed = 0;
    var pulled = 0;
    var relayedToMesh = 0;
    try {
      final healthy = await packageApi.checkHealth();
      if (!healthy) {
        _backendReachable = false;
        _pendingBackendSyncCount = await packageRepo.pendingSyncCount();
        _safeNotify();
        return (
          reachable: false,
          pushed: 0,
          pulled: 0,
          relayedToMesh: 0,
          pendingCount: _pendingBackendSyncCount,
        );
      }

      final pendingIds = await packageRepo.getPendingSyncTrackingIds();
      for (final id in pendingIds) {
        final pkg = await packageRepo.getByTrackingId(id);
        if (pkg == null) {
          await packageRepo.clearPendingSync(id);
          continue;
        }
        final hist = await packageRepo.getHistory(id);
        final dists = await packageRepo.getDistributions(id);
        await packageApi.syncPackageBundle(
          package: pkg,
          history: hist,
          distributions: dists,
        );
        await packageRepo.clearPendingSync(id);
        pushed++;
      }

      final remoteRecords = await packageApi.fetchAllDetailed();
      for (final rec in remoteRecords) {
        final changed = await packageRepo.applyFullRemoteRecord(
          package: rec.package,
          history: rec.history,
          distributions: rec.distributions,
        );
        pulled++;

        // Gateway BLE Bridge: forward new server updates into the offline BLE mesh
        if (changed && _currentIdentity != null && !_disposed) {
          final latestEvent = rec.history.isNotEmpty ? rec.history.last : null;
          final latestDist =
              rec.distributions.isNotEmpty ? rec.distributions.first : null;
          final syncMsg = PackageMeshSyncPayload(
            package: rec.package,
            historyEvent: latestEvent,
            distributionEvent: latestDist,
          ).toEncodedMessage();
          await sendMessage(recipientId: null, body: syncMsg);
          relayedToMesh++;
        }
      }

      _backendReachable = true;
      _lastBackendSyncAt = DateTime.now().millisecondsSinceEpoch;
      _pendingBackendSyncCount = await packageRepo.pendingSyncCount();
      _safeNotify();
      return (
        reachable: true,
        pushed: pushed,
        pulled: pulled,
        relayedToMesh: relayedToMesh,
        pendingCount: _pendingBackendSyncCount,
      );
    } catch (_) {
      _backendReachable = false;
      _pendingBackendSyncCount = await packageRepo.pendingSyncCount();
      _safeNotify();
      return (
        reachable: false,
        pushed: pushed,
        pulled: pulled,
        relayedToMesh: relayedToMesh,
        pendingCount: _pendingBackendSyncCount,
      );
    } finally {
      _syncInFlight = false;
    }
  }

  /// Diagnostics metadata summary.
  Future<Map<String, dynamic>> getMeshDiagnostics() async {
    final pendingCount = await pendingRepo.count();
    final pendingMessagesCount = await messageRepo.countByStatus(DeliveryStatus.pending);
    final deliveredMessagesCount = await messageRepo.countByStatus(DeliveryStatus.delivered);

    return {
      'deviceId': _currentIdentity?.deviceId ?? 'Unknown',
      'isActive': transport.isActive,
      'connectedPeersCount': transport.connectedPeers.length,
      'connectedPeers': transport.connectedPeers.toList(),
      'pendingOutboxCount': pendingCount,
      'totalSent': _totalSentCount,
      'totalReceived': _totalReceivedCount,
      'totalRelayed': _totalRelayedCount,
      'pendingMessagesCount': pendingMessagesCount,
      'deliveredMessagesCount': deliveredMessagesCount,
    };
  }

  @override
  void dispose() {
    _disposed = true;
    _autoSyncTimer?.cancel();
    _autoSyncTimer = null;
    for (final sub in _transportSubs) {
      sub.cancel();
    }
    _transportSubs.clear();
    transport.dispose();
    _messageReceivedCtrl.close();
    _nearbyPeersCtrl.close();
    super.dispose();
  }
}
