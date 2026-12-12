import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/mesh_service.dart';
import '../../transport/android/ble_permission_handler.dart';
import '../../transport/transport_interface.dart';
import '../theme/app_theme.dart';
import '../widgets/mesh_ui_components.dart';
import 'chat_screen.dart';

class NearbyPeersScreen extends StatefulWidget {
  final MeshService meshService;

  const NearbyPeersScreen({super.key, required this.meshService});

  @override
  State<NearbyPeersScreen> createState() => _NearbyPeersScreenState();
}

class _NearbyPeersScreenState extends State<NearbyPeersScreen>
    with SingleTickerProviderStateMixin {
  bool _isLocationEnabled = true;
  bool _hasPermissions = true;

  late AnimationController _radarController;

  @override
  void initState() {
    super.initState();
    _radarController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat();

    _checkSystemRequirements();
  }

  @override
  void dispose() {
    _radarController.dispose();
    super.dispose();
  }

  Future<void> _checkSystemRequirements() async {
    if (Platform.isAndroid) {
      final locationOk = await BlePermissionHandler.isLocationServiceEnabled();
      final permsOk = await BlePermissionHandler.arePermissionsGranted();
      if (mounted) {
        setState(() {
          _isLocationEnabled = locationOk;
          _hasPermissions = permsOk;
        });
      }
    }
  }

  Widget _buildRadarEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: LiquidGlass(
          borderRadius: AppTheme.radiusCardLg,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedBuilder(
                animation: _radarController,
                child: RepaintBoundary(
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Container(
                        width: 184,
                        height: 184,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppTheme.primary.withValues(alpha: 0.16),
                          ),
                        ),
                      ),
                      Container(
                        width: 136,
                        height: 136,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppTheme.primary.withValues(alpha: 0.28),
                          ),
                        ),
                      ),
                      Container(
                        width: 90,
                        height: 90,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppTheme.primary.withValues(alpha: 0.42),
                          ),
                        ),
                      ),
                      LiquidGlass(
                        borderRadius: AppTheme.radiusPill,
                        tintColor: AppTheme.primaryContainer,
                        child: const SizedBox(
                          width: 58,
                          height: 58,
                          child: Icon(
                            Icons.bluetooth_searching_rounded,
                            size: 28,
                            color: AppTheme.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                builder: (context, staticRadarChild) {
                  return SizedBox(
                    width: 184,
                    height: 184,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        RepaintBoundary(
                          child: Transform.rotate(
                            angle: _radarController.value * 2 * math.pi,
                            child: Container(
                              width: 176,
                              height: 176,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: SweepGradient(
                                  colors: [
                                    AppTheme.primary.withValues(alpha: 0.26),
                                    Colors.transparent,
                                  ],
                                  stops: const [0.2, 0.2],
                                ),
                              ),
                            ),
                          ),
                        ),
                        ?staticRadarChild,
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 20),
              Text(
                'Scanning for nearby BLE mesh nodes...',
                textAlign: TextAlign.center,
                style: AppTheme.titleSm.copyWith(color: AppTheme.primary),
              ),
              const SizedBox(height: 8),
              Text(
                'Ensure Bluetooth is active on devices running bitmsg.\nDiscovered nodes within range will connect automatically.',
                textAlign: TextAlign.center,
                style: AppTheme.bodySm,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSignalIndicator(int rssi) {
    int bars = 1;
    Color fgColor = AppTheme.sosRed;
    Color bgColor = AppTheme.sosContainer;

    if (rssi >= -60) {
      bars = 4;
      fgColor = AppTheme.mint;
      bgColor = AppTheme.mintContainer;
    } else if (rssi >= -75) {
      bars = 3;
      fgColor = AppTheme.primary;
      bgColor = AppTheme.primaryContainer;
    } else if (rssi >= -88) {
      bars = 2;
      fgColor = AppTheme.amber;
      bgColor = AppTheme.amberContainer;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(AppTheme.radiusPill),
        border: Border.all(color: fgColor.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: List.generate(4, (index) {
              final active = index < bars;
              return Container(
                width: 3,
                height: 4.0 + (index * 2.0),
                margin: const EdgeInsets.symmetric(horizontal: 1),
                decoration: BoxDecoration(
                  color: active ? fgColor : AppTheme.borderStrong,
                  borderRadius: BorderRadius.circular(AppTheme.radiusXs),
                ),
              );
            }),
          ),
          const SizedBox(width: 6),
          Text(
            '$rssi dBm',
            style: AppTheme.monoSm.copyWith(color: fgColor),
          ),
        ],
      ),
    );
  }

  Widget _buildPeerCard(DiscoveredPeer peer, int index) {
    final displayName = peer.name ?? 'Node-${shortIdPrefix(peer.peerId)}';
    final avatarFg = index.isOdd ? AppTheme.mint : AppTheme.primary;

    return LiquidGlass(
      borderRadius: AppTheme.radiusCard,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Stack(
            children: [
              LiquidGlass(
                borderRadius: AppTheme.radiusPill,
                tintColor: index.isOdd
                    ? AppTheme.mintContainer
                    : AppTheme.primaryContainer,
                borderColor: avatarFg.withValues(alpha: 0.45),
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: Icon(
                    Icons.bluetooth_rounded,
                    color: avatarFg,
                    size: 20,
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
                  displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.titleSm,
                ),
                const SizedBox(height: 2),
                Text(
                  peer.peerId,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.monoSm,
                ),
                const SizedBox(height: 6),
                _buildSignalIndicator(peer.rssi),
              ],
            ),
          ),
          const SizedBox(width: 8),
          LiquidGlass(
            borderRadius: AppTheme.radiusPill,
            tintColor: AppTheme.primaryContainer,
            borderColor: AppTheme.primary,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            onTap: () {
              HapticFeedback.selectionClick();
              Navigator.of(context).push(
                AppTheme.smoothRoute(
                  ChatScreen(
                    meshService: widget.meshService,
                    conversationId: peer.peerId,
                    peerNickname: peer.name ?? peer.peerId,
                  ),
                ),
              );
            },
            child: Text(
              'Chat',
              style: AppTheme.labelMd.copyWith(color: AppTheme.onPrimaryContainer),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.bgTop,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        toolbarHeight: 68,
        titleSpacing: 16,
        title: Row(
          children: [
            MeshCircleIconButton(
              icon: Icons.arrow_back_rounded,
              tooltip: 'Back to conversations',
              onPressed: () => Navigator.of(context).pop(),
            ),
            const SizedBox(width: 10),
            const Icon(
              Icons.radar_rounded,
              color: AppTheme.primary,
              size: 20,
            ),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Discovered Mesh Nodes',
                overflow: TextOverflow.ellipsis,
                style: AppTheme.headlineMd,
              ),
            ),
          ],
        ),
        actions: [
          MeshCircleIconButton(
            icon: Icons.refresh_rounded,
            tooltip: 'Refresh BLE scan',
            onPressed: () {
              _checkSystemRequirements();
              widget.meshService.transport.startScanning();
            },
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: LiquidMeshBackground(
        child: SafeArea(
          child: Column(
            children: [
              if (Platform.isAndroid &&
                  (!_isLocationEnabled || !_hasPermissions))
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: LiquidGlass(
                    borderRadius: AppTheme.radiusDefault,
                    tintColor: AppTheme.amberContainer,
                    borderColor: AppTheme.amber.withValues(alpha: 0.55),
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.warning_amber_rounded,
                              color: AppTheme.amber,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                !_hasPermissions
                                    ? 'Bluetooth permissions are missing.'
                                    : 'Android Location Services (GPS) is turned OFF.\nAndroid OS blocks BLE scanning when Location is OFF.',
                                style: AppTheme.bodySm.copyWith(
                                  color: AppTheme.onSurface,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.amber,
                            foregroundColor: AppTheme.onAmber,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius:
                                  BorderRadius.circular(AppTheme.radiusPill),
                            ),
                          ),
                          onPressed: () async {
                            if (!_hasPermissions) {
                              await BlePermissionHandler.requestAllPermissions();
                            } else {
                              await BlePermissionHandler.openSettings();
                            }
                            _checkSystemRequirements();
                          },
                          child: Text(
                            !_hasPermissions
                                ? 'Grant Permissions'
                                : 'Open Location Settings',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              Expanded(
                child: StreamBuilder<List<DiscoveredPeer>>(
                  stream: widget.meshService.nearbyPeersStream,
                  initialData: widget.meshService.nearbyPeers,
                  builder: (context, snapshot) {
                    final peers = snapshot.data ?? [];

                    if (peers.isEmpty) {
                      return _buildRadarEmptyState();
                    }

                    return ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        LiquidGlass(
                          borderRadius: AppTheme.radiusPill,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.bluetooth_searching_rounded,
                                size: 16,
                                color: AppTheme.primary,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'IN DIRECT BLE RANGE (${peers.length})',
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTheme.microLabel.copyWith(
                                    color: AppTheme.onSurface,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '2.4 GHz ADV',
                                style: AppTheme.monoSm.copyWith(
                                  color: AppTheme.mint,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        ...List.generate(peers.length, (index) {
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: _buildPeerCard(peers[index], index),
                          );
                        }),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
