import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../protocol/models/crisis_supply_payload.dart';
import '../../protocol/models/relief_package.dart';
import '../../services/mesh_service.dart';
import '../../transport/transport_interface.dart';
import '../theme/app_theme.dart';
import '../widgets/mesh_ui_components.dart';
import 'chat_screen.dart';
import 'crisis_hub_screen.dart';
import 'diagnostics_screen.dart';
import 'nearby_peers_screen.dart';
import 'package_tracking_hub_screen.dart';

class ConversationListScreen extends StatefulWidget {
  final MeshService meshService;

  const ConversationListScreen({super.key, required this.meshService});

  @override
  State<ConversationListScreen> createState() => _ConversationListScreenState();
}

class _ConversationListScreenState extends State<ConversationListScreen>
    with SingleTickerProviderStateMixin {
  List<Map<String, dynamic>> _conversations = [];
  List<CrisisSupplyPayload> _crisisBeacons = [];
  List<DiscoveredPeer> _nearbyPeers = [];
  bool _isLoading = true;
  bool _loadingInFlight = false;
  bool _reloadPending = false;
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  late AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);

    _loadConversations();
    widget.meshService.addListener(_onMeshUpdated);
  }

  @override
  void dispose() {
    _searchController.dispose();
    _pulseController.dispose();
    widget.meshService.removeListener(_onMeshUpdated);
    super.dispose();
  }

  void _onMeshUpdated() {
    _loadConversations();
  }

  Future<void> _loadConversations() async {
    if (_loadingInFlight) {
      _reloadPending = true;
      return;
    }
    _loadingInFlight = true;
    try {
      final list = await widget.meshService.messageRepo.getConversationList();
      final beacons = await widget.meshService.getCrisisBeacons();
      final peers = widget.meshService.nearbyPeers;
      if (mounted) {
        setState(() {
          _conversations = list;
          _crisisBeacons = beacons;
          _nearbyPeers = peers;
          _isLoading = false;
        });
      }
    } finally {
      _loadingInFlight = false;
      if (_reloadPending && mounted) {
        _reloadPending = false;
        _loadConversations();
      }
    }
  }

  int get _criticalCount =>
      _crisisBeacons.where((b) => b.urgency == CrisisUrgency.critical).length;

  List<Map<String, dynamic>> get _filteredConversations {
    if (_searchQuery.trim().isEmpty) return _conversations;
    final query = _searchQuery.trim().toLowerCase();
    return _conversations.where((c) {
      final name = (c['peerNickname'] ?? '').toString().toLowerCase();
      final id = (c['conversationId'] ?? '').toString().toLowerCase();
      final last = (c['lastMessage'] ?? '').toString().toLowerCase();
      return name.contains(query) || id.contains(query) || last.contains(query);
    }).toList();
  }

  void _editNicknameDialog() {
    final controller = TextEditingController(
      text: widget.meshService.currentIdentity?.nickname ?? '',
    );
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.edit_rounded, color: AppTheme.primary, size: 20),
            SizedBox(width: 8),
            Text('Edit Display Name', style: AppTheme.headlineMd),
          ],
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          style: AppTheme.bodyMd,
          decoration: const InputDecoration(hintText: 'Enter new display name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              'Cancel',
              style: AppTheme.labelLg.copyWith(color: AppTheme.onSurfaceMuted),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primary,
              foregroundColor: AppTheme.onPrimary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusPill),
              ),
            ),
            onPressed: () async {
              final newName = controller.text.trim();
              if (newName.isNotEmpty) {
                await widget.meshService.updateNickname(newName);
              }
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _navigateToChat(String conversationId, String peerNickname) {
    HapticFeedback.selectionClick();
    Navigator.of(context).push(
      AppTheme.smoothRoute(
        ChatScreen(
          meshService: widget.meshService,
          conversationId: conversationId,
          peerNickname: peerNickname,
        ),
      ),
    );
  }

  void _openCrisisHub() {
    HapticFeedback.selectionClick();
    Navigator.of(context).push(
      AppTheme.smoothRoute(
        CrisisHubScreen(meshService: widget.meshService),
      ),
    );
  }

  void _openNearbyPeers() {
    HapticFeedback.selectionClick();
    Navigator.of(context).push(
      AppTheme.smoothRoute(
        NearbyPeersScreen(meshService: widget.meshService),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final myId = widget.meshService.currentIdentity?.deviceId ?? '----';
    final shortId = myId.length > 17 ? myId.substring(0, 17) : myId;
    final myNickname = widget.meshService.currentIdentity?.nickname ??
        'User-${shortIdPrefix(myId)}';
    final nearbyCount = _nearbyPeers.length;
    final directMessages = _filteredConversations
        .where((c) => c['conversationId'] != 'broadcast')
        .toList();

    return Scaffold(
      backgroundColor: AppTheme.bgTop,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        toolbarHeight: 72,
        titleSpacing: 16,
        title: GestureDetector(
          onTap: _editNicknameDialog,
          behavior: HitTestBehavior.opaque,
          child: Row(
            children: [
              const MeshBrandMark(size: 40, iconSize: 20),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            myNickname,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.headlineMd,
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Icon(
                          Icons.edit_rounded,
                          size: 15,
                          color: AppTheme.onSurfaceMuted,
                        ),
                      ],
                    ),
                    Text(
                      shortId,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.monoSm,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          MeshCircleIconButton(
            icon: Icons.inventory_2_rounded,
            tooltip: 'Relief Package Tracker',
            tintColor: AppTheme.mintContainer,
            borderColor: AppTheme.mint.withValues(alpha: 0.35),
            iconColor: AppTheme.mint,
            onPressed: () {
              Navigator.of(context).push(
                AppTheme.smoothRoute(
                  PackageTrackingHubScreen(
                    meshService: widget.meshService,
                  ),
                ),
              );
            },
          ),
          const SizedBox(width: 8),
          MeshCircleIconButton(
            icon: Icons.shield_rounded,
            tooltip: 'Disaster & SOS Hub',
            tintColor: _criticalCount > 0 ? AppTheme.sosContainer : null,
            borderColor: _criticalCount > 0
                ? AppTheme.sosRed.withValues(alpha: 0.45)
                : null,
            iconColor:
                _criticalCount > 0 ? AppTheme.onSosContainer : AppTheme.onSurface,
            badgeCount: _criticalCount,
            onPressed: _openCrisisHub,
          ),
          const SizedBox(width: 8),
          MeshCircleIconButton(
            icon: Icons.tune_rounded,
            tooltip: 'Mesh Diagnostics',
            onPressed: () {
              Navigator.of(context).push(
                AppTheme.smoothRoute(
                  DiagnosticsScreen(meshService: widget.meshService),
                ),
              );
            },
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: LiquidMeshBackground(
        child: SafeArea(
          child: RefreshIndicator(
            color: AppTheme.primary,
            backgroundColor: AppTheme.sheetSurface,
            onRefresh: _loadConversations,
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
              children: [
                // Conditional Red Alert Banner
                if (_criticalCount > 0) ...[
                  LiquidGlass(
                    borderRadius: AppTheme.radiusDefault,
                    tintColor: AppTheme.sosContainer,
                    borderColor: AppTheme.sosRed.withValues(alpha: 0.4),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    onTap: _openCrisisHub,
                    child: Row(
                      children: [
                        const Icon(
                          Icons.warning_rounded,
                          color: AppTheme.sosRed,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '$_criticalCount CRITICAL SOS BEACON(S) IN MESH! Tap to open Disaster & SOS Hub',
                            style: AppTheme.labelMd.copyWith(
                              color: AppTheme.onSosContainer,
                            ),
                          ),
                        ),
                        const Icon(
                          Icons.chevron_right_rounded,
                          color: AppTheme.sosRed,
                          size: 18,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],

                // Liquid Glass BLE Mesh Status Pill
                LiquidGlass(
                  borderRadius: AppTheme.radiusPill,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      RepaintBoundary(
                        child: AnimatedBuilder(
                          animation: _pulseController,
                          builder: (context, _) => Container(
                            width: 9,
                            height: 9,
                            decoration: BoxDecoration(
                              color: AppTheme.mint,
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: AppTheme.mint.withValues(
                                    alpha: 0.35 + (_pulseController.value * 0.45),
                                  ),
                                  blurRadius: 8,
                                  spreadRadius: 1,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'BLE Mesh Active',
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.labelMd.copyWith(
                            color: AppTheme.mint,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '$nearbyCount nearby',
                        style: AppTheme.monoSm.copyWith(
                          color: AppTheme.primary,
                        ),
                      ),
                    ],
                  ),
                ),

                // Nearby Peers Avatar Row (shown when peers discovered)
                if (_nearbyPeers.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 76,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _nearbyPeers.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 12),
                      itemBuilder: (context, index) {
                        final peer = _nearbyPeers[index];
                        final displayName =
                            peer.name ?? 'Node-${shortIdPrefix(peer.peerId)}';
                        final fgColor = index.isEven
                            ? AppTheme.primary
                            : AppTheme.mint;

                        return GestureDetector(
                          onTap: () =>
                              _navigateToChat(peer.peerId, displayName),
                          child: SizedBox(
                            width: 56,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Stack(
                                  children: [
                                    LiquidGlass(
                                      borderRadius: AppTheme.radiusPill,
                                      tintColor: index.isEven
                                          ? AppTheme.primaryContainer
                                          : AppTheme.mintContainer,
                                      borderColor:
                                          fgColor.withValues(alpha: 0.45),
                                      child: SizedBox(
                                        width: 48,
                                        height: 48,
                                        child: Center(
                                          child: Text(
                                            peerInitials(displayName),
                                            style: AppTheme.titleSm.copyWith(
                                              color: fgColor,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    Positioned(
                                      right: 0,
                                      bottom: 0,
                                      child: Container(
                                        width: 12,
                                        height: 12,
                                        decoration: BoxDecoration(
                                          color: AppTheme.mint,
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: AppTheme.bgMid,
                                            width: 2,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  displayName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: AppTheme.bodySm.copyWith(
                                    color: AppTheme.onSurface,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],

                const SizedBox(height: 12),

                // Pill Search Input
                LiquidGlass(
                  borderRadius: AppTheme.radiusPill,
                  tintColor: AppTheme.surfaceCardAlt,
                  child: TextField(
                    controller: _searchController,
                    onChanged: (val) => setState(() => _searchQuery = val),
                    style: AppTheme.bodyMd,
                    decoration: InputDecoration(
                      hintText: 'Search chats & nodes...',
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      prefixIcon: const Icon(
                        Icons.search_rounded,
                        size: 18,
                        color: AppTheme.onSurfaceMuted,
                      ),
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              icon: const Icon(
                                Icons.clear_rounded,
                                size: 16,
                                color: AppTheme.onSurfaceMuted,
                              ),
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _searchQuery = '');
                              },
                            )
                          : null,
                    ),
                  ),
                ),

                const SizedBox(height: 14),

                if (_isLoading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 48),
                    child: Center(
                      child: CircularProgressIndicator(color: AppTheme.primary),
                    ),
                  )
                else ...[
                  // Featured Public Broadcast Room
                  _buildBroadcastTile(),

                  const SizedBox(height: 16),

                  // Direct Messages Divider
                  const Row(
                    children: [
                      Text('DIRECT MESSAGES', style: AppTheme.microLabel),
                      SizedBox(width: 8),
                      Expanded(child: Divider(height: 1)),
                    ],
                  ),

                  const SizedBox(height: 12),

                  if (directMessages.isEmpty)
                    LiquidGlass(
                      borderRadius: AppTheme.radiusCard,
                      padding: const EdgeInsets.symmetric(
                        vertical: 34,
                        horizontal: 24,
                      ),
                      child: Column(
                        children: [
                          LiquidGlass(
                            borderRadius: AppTheme.radiusPill,
                            tintColor: AppTheme.primaryContainer,
                            child: const SizedBox(
                              width: 56,
                              height: 56,
                              child: Icon(
                                Icons.chat_bubble_outline_rounded,
                                size: 26,
                                color: AppTheme.primary,
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            _searchQuery.isNotEmpty
                                ? 'No conversations match "$_searchQuery"'
                                : 'No direct messages yet.\nTap "Discover Peers" to start a 1-on-1 chat.',
                            textAlign: TextAlign.center,
                            style: AppTheme.bodyMd.copyWith(
                              color: AppTheme.onSurfaceMuted,
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    ...List.generate(directMessages.length, (idx) {
                      final conv = directMessages[idx];
                      final convId = conv['conversationId'] as String;
                      final title =
                          (conv['peerNickname'] as String?) ?? 'Peer: $convId';
                      final rawSubtitle =
                          (conv['lastMessage'] as String?) ?? '';
                      final subtitle = _formatMessagePreview(rawSubtitle);

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _buildPeerTile(
                          conversationId: convId,
                          title: title,
                          subtitle: subtitle,
                          useMintTint: idx.isOdd,
                        ),
                      );
                    }),
                ],
              ],
            ),
          ),
        ),
      ),
      floatingActionButton: LiquidGlass(
        borderRadius: AppTheme.radiusPill,
        gradient: AppTheme.primaryGradient,
        onTap: _openNearbyPeers,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.radar_rounded,
              size: 20,
              color: AppTheme.onPrimary,
            ),
            const SizedBox(width: 8),
            Text(
              'Discover Peers',
              style: AppTheme.labelLg.copyWith(
                color: AppTheme.onPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatMessagePreview(String raw) {
    final parsedPkg = PackageMeshSyncPayload.tryParse(raw);
    if (parsedPkg != null) {
      final pkg = parsedPkg.package;
      return '📦 [${pkg.trackingId}] ${pkg.currentStatus.label} • ${pkg.itemName}';
    }
    final parsedCrisis = CrisisSupplyPayload.tryParse(raw);
    if (parsedCrisis != null) {
      final tag =
          parsedCrisis.type == CrisisRequestType.request ? 'NEED' : 'OFFER';
      return '${parsedCrisis.category.emoji} [$tag] ${parsedCrisis.title}';
    }
    return raw;
  }

  String? _getLastMessageFor(String conversationId) {
    try {
      final conv = _conversations.firstWhere(
        (c) => c['conversationId'] == conversationId,
      );
      final last = conv['lastMessage'] as String?;
      if (last == null) return null;
      return _formatMessagePreview(last);
    } catch (_) {
      return null;
    }
  }

  Widget _buildBroadcastTile() {
    final subtitle = _getLastMessageFor('broadcast') ??
        'Open mesh channel for all nearby devices';
    return LiquidGlass(
      borderRadius: AppTheme.radiusCard,
      tintColor: AppTheme.secondaryContainer,
      borderColor: AppTheme.secondary.withValues(alpha: 0.45),
      padding: const EdgeInsets.all(14),
      onTap: () => _navigateToChat('broadcast', 'Public Broadcast Room'),
      child: Row(
        children: [
          LiquidGlass(
            borderRadius: AppTheme.radiusPill,
            tintColor: AppTheme.secondary.withValues(alpha: 0.18),
            borderColor: AppTheme.secondary,
            child: const SizedBox(
              width: 44,
              height: 44,
              child: Icon(
                Icons.cell_tower_rounded,
                color: AppTheme.onSecondaryContainer,
                size: 22,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Flexible(
                      child: Text(
                        'Public Broadcast Room',
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.titleSm,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.secondary,
                        borderRadius:
                            BorderRadius.circular(AppTheme.radiusPill),
                      ),
                      child: Text(
                        'LIVE',
                        style: AppTheme.microLabel.copyWith(
                          color: AppTheme.onSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.bodySm.copyWith(
                    color: AppTheme.onSecondaryContainer,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          const Icon(
            Icons.chevron_right_rounded,
            color: AppTheme.onSurfaceMuted,
            size: 20,
          ),
        ],
      ),
    );
  }

  Widget _buildPeerTile({
    required String conversationId,
    required String title,
    required String subtitle,
    required bool useMintTint,
  }) {
    final isOnline = widget.meshService.transport.connectedPeers
        .contains(conversationId);
    final avatarFg = useMintTint ? AppTheme.mint : AppTheme.primary;

    return LiquidGlass(
      borderRadius: AppTheme.radiusCard,
      padding: const EdgeInsets.all(14),
      onTap: () => _navigateToChat(conversationId, title),
      child: Row(
        children: [
          Stack(
            children: [
              LiquidGlass(
                borderRadius: AppTheme.radiusPill,
                tintColor: useMintTint
                    ? AppTheme.mintContainer
                    : AppTheme.primaryContainer,
                borderColor: avatarFg.withValues(alpha: 0.4),
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: Center(
                    child: Text(
                      peerInitials(title),
                      style: AppTheme.titleSm.copyWith(color: avatarFg),
                    ),
                  ),
                ),
              ),
              if (isOnline)
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: AppTheme.mint,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppTheme.surfaceCard, width: 2),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.titleSm,
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.bodySm.copyWith(
                    color: AppTheme.onSecondaryContainer,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          const Icon(
            Icons.chevron_right_rounded,
            color: AppTheme.onSurfaceMuted,
            size: 20,
          ),
        ],
      ),
    );
  }
}
