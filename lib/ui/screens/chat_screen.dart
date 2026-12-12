import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../protocol/models/crisis_supply_payload.dart';
import '../../protocol/models/relief_package.dart';
import '../../services/mesh_service.dart';
import '../../storage/models/stored_message.dart';
import '../theme/app_theme.dart';
import '../widgets/crisis_beacon_card.dart';
import '../widgets/crisis_supply_dialog.dart';
import '../widgets/mesh_ui_components.dart';
import '../widgets/package_route_graphic.dart';
import 'package_detail_screen.dart';

class ChatScreen extends StatefulWidget {
  final MeshService meshService;
  final String conversationId; // 'broadcast' or peer deviceId
  final String peerNickname;

  const ChatScreen({
    super.key,
    required this.meshService,
    required this.conversationId,
    required this.peerNickname,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  List<StoredMessage> _messages = [];
  Map<String, List<ReliefPackage>> _packagesByBeacon = {};
  bool _isLoading = true;
  bool _loadingInFlight = false;
  bool _reloadPending = false;
  bool _showScrollToBottom = false;
  StreamSubscription? _msgSubscription;
  final Map<String, String> _peerNicknames = {};

  bool get isBroadcast => widget.conversationId == 'broadcast';

  @override
  void initState() {
    super.initState();
    _loadHistory();

    _scrollController.addListener(() {
      if (_scrollController.hasClients) {
        final show = _scrollController.offset > 200;
        if (show != _showScrollToBottom) {
          setState(() => _showScrollToBottom = show);
        }
      }
    });

    _msgSubscription = widget.meshService.onMessageReceived.listen((msg) {
      if (msg.conversationId == widget.conversationId) {
        _loadHistory();
      }
    });

    widget.meshService.addListener(_onServiceUpdate);
  }

  @override
  void dispose() {
    _msgSubscription?.cancel();
    widget.meshService.removeListener(_onServiceUpdate);
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onServiceUpdate() {
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    if (_loadingInFlight) {
      _reloadPending = true;
      return;
    }
    _loadingInFlight = true;
    try {
      final history = await widget.meshService.messageRepo
          .getConversationHistory(widget.conversationId);
      final peers = await widget.meshService.peerRepo.getAllPeers();
      final packages = await widget.meshService.packageRepo.getAllPackages();
      final byBeacon = <String, List<ReliefPackage>>{};
      for (final pkg in packages) {
        final bid = pkg.linkedBeaconId;
        if (bid != null && bid.isNotEmpty) {
          byBeacon.putIfAbsent(bid, () => []).add(pkg);
        }
      }
      final nicknameMap = <String, String>{};
      for (final p in peers) {
        if (p.nickname != null && p.nickname!.isNotEmpty) {
          nicknameMap[p.deviceId] = p.nickname!;
        }
      }

      if (mounted) {
        setState(() {
          _messages = history;
          _packagesByBeacon = byBeacon;
          _peerNicknames
            ..clear()
            ..addAll(nicknameMap);
          _isLoading = false;
        });
      }
    } finally {
      _loadingInFlight = false;
      if (_reloadPending && mounted) {
        _reloadPending = false;
        _loadHistory();
      }
    }
  }

  Future<void> _sendMessage([String? customText]) async {
    final text = (customText ?? _textController.text).trim();
    if (text.isEmpty) return;

    HapticFeedback.lightImpact();
    if (customText == null) {
      _textController.clear();
    }

    await widget.meshService.sendMessage(
      recipientId: isBroadcast ? null : widget.conversationId,
      body: text,
    );

    await _loadHistory();

    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0.0,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _scrollToBottom() {
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0.0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _openCrisisSupplyDialog() {
    HapticFeedback.selectionClick();
    showDialog(
      context: context,
      builder: (_) => CrisisSupplyDialog(meshService: widget.meshService),
    ).then((_) => _loadHistory());
  }

  void _showSecurityDetails() {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.sheetSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTheme.radiusCardLg),
        ),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                LiquidGlass(
                  borderRadius: AppTheme.radiusPill,
                  tintColor: isBroadcast
                      ? AppTheme.secondaryContainer
                      : AppTheme.primaryContainer,
                  child: SizedBox(
                    width: 42,
                    height: 42,
                    child: Icon(
                      isBroadcast
                          ? Icons.public_rounded
                          : Icons.verified_user_rounded,
                      color:
                          isBroadcast ? AppTheme.secondary : AppTheme.primary,
                      size: 22,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    isBroadcast
                        ? 'Public Broadcast Mesh Channel'
                        : 'End-to-End Encrypted Peer',
                    style: AppTheme.headlineMd,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              isBroadcast
                  ? 'Broadcast envelopes are transmitted in cleartext so all relay nodes and observers can read emergency bulletins. Every packet is cryptographically signed using the author\'s Ed25519 private key to guarantee authenticity.'
                  : 'Direct messages between nodes are encrypted end-to-end using X25519 Diffie-Hellman Key Exchange and authenticated ChaCha20-Poly1305 symmetric AEAD encryption. Intermediate mesh relay hops cannot read message content.',
              style: AppTheme.bodyMd.copyWith(color: AppTheme.onSurfaceMuted),
            ),
            const SizedBox(height: 16),
            MeshDeviceIdRow(
              deviceId: 'Peer Device ID: ${widget.conversationId}',
              showFingerprintIcon: false,
            ),
            const SizedBox(height: 16),
            LiquidGlass(
              borderRadius: AppTheme.radiusPill,
              tintColor: AppTheme.primaryContainer,
              onTap: () => Navigator.pop(ctx),
              child: SizedBox(
                width: double.infinity,
                height: 46,
                child: Center(
                  child: Text(
                    'Close',
                    style: AppTheme.labelLg.copyWith(color: AppTheme.primary),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isPeerConnected = isBroadcast ||
        widget.meshService.transport.connectedPeers
            .contains(widget.conversationId);

    return Scaffold(
      backgroundColor: AppTheme.bgTop,
      body: LiquidMeshBackground(
        child: Stack(
          children: [
            Column(
              children: [
                // Frosted Liquid Glass Header + E2EE Pill Strip
                SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                    child: Column(
                      children: [
                        LiquidGlass(
                          borderRadius: AppTheme.radiusCard,
                          frosted: true,
                          tintColor: AppTheme.surfaceCard.withValues(alpha: 0.94),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          child: Row(
                            children: [
                              MeshCircleIconButton(
                                icon: Icons.arrow_back_rounded,
                                tooltip: 'Back to chats',
                                size: 36,
                                onPressed: () => Navigator.of(context).pop(),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: GestureDetector(
                                  onTap: _showSecurityDetails,
                                  behavior: HitTestBehavior.opaque,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Flexible(
                                            child: Text(
                                              widget.peerNickname,
                                              overflow: TextOverflow.ellipsis,
                                              style: AppTheme.titleSm,
                                            ),
                                          ),
                                          const SizedBox(width: 5),
                                          Icon(
                                            isBroadcast
                                                ? Icons.public_rounded
                                                : Icons.lock_outline_rounded,
                                            size: 15,
                                            color: isBroadcast
                                                ? AppTheme.secondary
                                                : AppTheme.primary,
                                          ),
                                        ],
                                      ),
                                      Row(
                                        children: [
                                          Container(
                                            width: 7,
                                            height: 7,
                                            decoration: BoxDecoration(
                                              color: isPeerConnected
                                                  ? AppTheme.mint
                                                  : AppTheme.amber,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Flexible(
                                            child: Text(
                                              isBroadcast
                                                  ? 'Public Broadcast Channel'
                                                  : (isPeerConnected
                                                      ? 'Connected in BLE Range'
                                                      : 'Store & Forward Outbox'),
                                              overflow: TextOverflow.ellipsis,
                                              style: AppTheme.bodySm.copyWith(
                                                color: isPeerConnected
                                                    ? AppTheme.mint
                                                    : AppTheme.amber,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              MeshCircleIconButton(
                                icon: Icons.info_outline_rounded,
                                tooltip: 'Security & Protocol Info',
                                size: 36,
                                iconColor: AppTheme.onSurfaceMuted,
                                onPressed: _showSecurityDetails,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        LiquidGlass(
                          borderRadius: AppTheme.radiusPill,
                          tintColor: isBroadcast
                              ? AppTheme.secondaryContainer
                              : AppTheme.primaryContainer,
                          borderColor: AppTheme.borderSubtle,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 6,
                          ),
                          onTap: _showSecurityDetails,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                isBroadcast
                                    ? Icons.public_rounded
                                    : Icons.verified_user_rounded,
                                size: 13,
                                color: isBroadcast
                                    ? AppTheme.secondary
                                    : AppTheme.primary,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  isBroadcast
                                      ? 'Broadcast messages are cleartext & signed by sender'
                                      : 'End-to-End Encrypted via X25519 + ChaCha20-Poly1305',
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTheme.monoSm.copyWith(
                                    color: isBroadcast
                                        ? AppTheme.onSecondaryContainer
                                        : AppTheme.onPrimaryContainer,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // Message Timeline
                Expanded(
                  child: _isLoading
                      ? const Center(
                          child: CircularProgressIndicator(
                            color: AppTheme.primary,
                          ),
                        )
                      : _messages.isEmpty
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: LiquidGlass(
                                  borderRadius: AppTheme.radiusCard,
                                  padding: const EdgeInsets.all(24),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      LiquidGlass(
                                        borderRadius: AppTheme.radiusPill,
                                        tintColor: AppTheme.primaryContainer,
                                        child: SizedBox(
                                          width: 56,
                                          height: 56,
                                          child: Icon(
                                            isBroadcast
                                                ? Icons.cell_tower_rounded
                                                : Icons.lock_clock_outlined,
                                            size: 28,
                                            color: AppTheme.primary,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 14),
                                      Text(
                                        isBroadcast
                                            ? 'No broadcast messages yet.\nType a message to send to all nearby devices.'
                                            : 'No messages yet.\nSend an encrypted message to start direct chat.',
                                        textAlign: TextAlign.center,
                                        style: AppTheme.bodyMd.copyWith(
                                          color: AppTheme.onSurfaceMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            )
                          : ListView.builder(
                              controller: _scrollController,
                              reverse: true,
                              keyboardDismissBehavior:
                                  ScrollViewKeyboardDismissBehavior.onDrag,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 12,
                              ),
                              itemCount: _messages.length,
                              itemBuilder: (context, index) =>
                                  _buildMessageBubble(_messages[index]),
                            ),
                ),

                // Liquid Glass Pill Composer Bar (border-radius: 100px)
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                    child: LiquidGlass(
                      borderRadius: AppTheme.radiusPill,
                      padding: const EdgeInsets.fromLTRB(6, 5, 6, 5),
                      child: Row(
                        children: [
                          LiquidGlass(
                            borderRadius: AppTheme.radiusPill,
                            gradient: AppTheme.sosGradient,
                            onTap: _openCrisisSupplyDialog,
                            child: const SizedBox(
                              width: 40,
                              height: 40,
                              child: Icon(
                                Icons.sos_rounded,
                                color: AppTheme.onSosRed,
                                size: 19,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _textController,
                              style: AppTheme.bodyMd,
                              decoration: InputDecoration(
                                hintText: isBroadcast
                                    ? 'Broadcast to mesh...'
                                    : 'Send encrypted message...',
                                filled: false,
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 10,
                                ),
                              ),
                              onSubmitted: (_) => _sendMessage(),
                            ),
                          ),
                          const SizedBox(width: 6),
                          LiquidGlass(
                            borderRadius: AppTheme.radiusPill,
                            gradient: AppTheme.primaryGradient,
                            onTap: () => _sendMessage(),
                            child: const SizedBox(
                              width: 40,
                              height: 40,
                              child: Icon(
                                Icons.send_rounded,
                                color: AppTheme.onPrimary,
                                size: 19,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),

            if (_showScrollToBottom)
              Positioned(
                right: 16,
                bottom: 84,
                child: MeshCircleIconButton(
                  icon: Icons.arrow_downward_rounded,
                  tooltip: 'Scroll to latest',
                  size: 40,
                  iconColor: AppTheme.primary,
                  onPressed: _scrollToBottom,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildPackageSyncCard(ReliefPackage pkg) {
    final statusColor = pkg.currentStatus.color;
    return LiquidGlass(
      borderRadius: AppTheme.radiusCard,
      borderColor: statusColor.withValues(alpha: 0.45),
      padding: const EdgeInsets.all(14),
      onTap: () {
        HapticFeedback.selectionClick();
        Navigator.of(context).push(
          AppTheme.smoothRoute(
            PackageDetailScreen(
              meshService: widget.meshService,
              trackingId: pkg.trackingId,
            ),
          ),
        );
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.inventory_2_rounded,
                size: 16,
                color: AppTheme.primary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  pkg.trackingId,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.monoMd.copyWith(color: AppTheme.primary),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                  border: Border.all(
                    color: statusColor.withValues(alpha: 0.5),
                  ),
                ),
                child: Text(
                  pkg.currentStatus.label,
                  style: AppTheme.microLabel.copyWith(color: statusColor),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${pkg.itemName} • ${pkg.quantity} ${pkg.unit}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.titleSm,
          ),
          const SizedBox(height: 4),
          Text(
            '${pkg.sourceWarehouse} → ${pkg.destinationCamp}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.bodySm,
          ),
          const SizedBox(height: 8),
          PackageRouteStrip(package: pkg, dense: true),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Tap to open package tracker & QR details',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.microLabel.copyWith(color: AppTheme.mint),
                ),
              ),
              const Icon(
                Icons.arrow_forward_ios_rounded,
                size: 12,
                color: AppTheme.mint,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMessageBubble(StoredMessage msg) {
    final parsedCrisis = CrisisSupplyPayload.tryParse(msg.body);
    if (parsedCrisis != null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: CrisisBeaconCard(
          beacon: parsedCrisis,
          meshService: widget.meshService,
          linkedPackages: _packagesByBeacon[parsedCrisis.id] ?? const [],
          compact: true,
          onUpdated: _loadHistory,
        ),
      );
    }

    final parsedPkg = PackageMeshSyncPayload.tryParse(msg.body);
    if (parsedPkg != null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: _buildPackageSyncCard(parsedPkg.package),
      );
    }

    final isMe = msg.direction == MessageDirection.outgoing;

    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.80,
        ),
        child: Column(
          crossAxisAlignment:
              isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            LiquidGlass(
              borderRadius: AppTheme.radiusDefault,
              tintColor: isMe ? AppTheme.secondaryContainer : AppTheme.surfaceCard,
              borderColor: isMe
                  ? _outgoingBorderColor(msg.status)
                  : AppTheme.borderSubtle,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!isMe && isBroadcast)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.verified_user_rounded,
                            size: 12,
                            color: AppTheme.secondary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _peerNicknames[msg.senderId] ??
                                'User-${shortIdPrefix(msg.senderId)}',
                            style: AppTheme.labelMd.copyWith(
                              color: AppTheme.secondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  Text(msg.body, style: AppTheme.bodyMd),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _formatTime(msg.timestamp),
                    style: AppTheme.monoSm.copyWith(
                      color: msg.status == DeliveryStatus.pending && isMe
                          ? AppTheme.amber
                          : AppTheme.onSurfaceMuted,
                    ),
                  ),
                  if (isMe) ...[
                    const SizedBox(width: 4),
                    _buildDeliveryIcon(msg.status),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Color _outgoingBorderColor(DeliveryStatus status) {
    switch (status) {
      case DeliveryStatus.relayed:
        return AppTheme.primary.withValues(alpha: 0.6);
      case DeliveryStatus.pending:
        return AppTheme.amber.withValues(alpha: 0.55);
      case DeliveryStatus.failed:
        return AppTheme.sosRed.withValues(alpha: 0.7);
      default:
        return AppTheme.borderStrong;
    }
  }

  Widget _buildDeliveryIcon(DeliveryStatus status) {
    switch (status) {
      case DeliveryStatus.pending:
        return const Icon(
          Icons.schedule_rounded,
          size: 14,
          color: AppTheme.amber,
        );
      case DeliveryStatus.sent:
        return const Icon(
          Icons.check_rounded,
          size: 14,
          color: AppTheme.onSurfaceMuted,
        );
      case DeliveryStatus.relayed:
        return const Icon(
          Icons.alt_route_rounded,
          size: 14,
          color: AppTheme.primary,
        );
      case DeliveryStatus.delivered:
        return const Icon(
          Icons.done_all_rounded,
          size: 14,
          color: AppTheme.mint,
        );
      case DeliveryStatus.read:
        return const Icon(
          Icons.remove_red_eye_rounded,
          size: 14,
          color: AppTheme.primary,
        );
      case DeliveryStatus.failed:
        return const Icon(
          Icons.error_outline_rounded,
          size: 14,
          color: AppTheme.sosRed,
        );
    }
  }

  String _formatTime(int timestamp) {
    final dt = DateTime.fromMillisecondsSinceEpoch(timestamp);
    final hour = dt.hour.toString().padLeft(2, '0');
    final minute = dt.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }
}
