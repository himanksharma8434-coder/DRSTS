import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/mesh_service.dart';
import '../theme/app_theme.dart';
import '../widgets/mesh_ui_components.dart';

class DiagnosticsScreen extends StatefulWidget {
  final MeshService meshService;

  const DiagnosticsScreen({super.key, required this.meshService});

  @override
  State<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends State<DiagnosticsScreen> {
  Map<String, dynamic> _stats = {};
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadStats();
  }

  Future<void> _loadStats() async {
    final data = await widget.meshService.getMeshDiagnostics();
    if (mounted) {
      setState(() {
        _stats = data;
        _isLoading = false;
      });
    }
  }

  Future<void> _purgeOutbox() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.sheetSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusCardLg),
          side: BorderSide(color: AppTheme.sosRed.withValues(alpha: 0.6)),
        ),
        title: const Row(
          children: [
            Icon(
              Icons.cleaning_services_rounded,
              color: AppTheme.sosRed,
              size: 20,
            ),
            SizedBox(width: 8),
            Text('Purge Outbox?', style: AppTheme.headlineMd),
          ],
        ),
        content: Text(
          'This will remove all expired pending messages that could not be delivered to nearby devices.',
          style: AppTheme.bodyMd.copyWith(color: AppTheme.onSurfaceMuted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              'Cancel',
              style: AppTheme.labelLg.copyWith(color: AppTheme.onSurfaceMuted),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.sosRed,
              foregroundColor: AppTheme.onSosRed,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusPill),
              ),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Purge'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      HapticFeedback.mediumImpact();
      final count = await widget.meshService.pendingRepo.purgeExpired();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Purged $count expired pending messages from outbox.',
            ),
          ),
        );
        _loadStats();
      }
    }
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
              tooltip: 'Back',
              onPressed: () => Navigator.of(context).pop(),
            ),
            const SizedBox(width: 10),
            LiquidGlass(
              borderRadius: AppTheme.radiusDefault,
              tintColor: AppTheme.primaryContainer,
              borderColor: AppTheme.primary.withValues(alpha: 0.35),
              child: const SizedBox(
                width: 40,
                height: 40,
                child: Icon(
                  Icons.tune_rounded,
                  color: AppTheme.primary,
                  size: 20,
                ),
              ),
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'Mesh Diagnostics & Telemetry',
                overflow: TextOverflow.ellipsis,
                style: AppTheme.headlineMd,
              ),
            ),
          ],
        ),
        actions: [
          MeshCircleIconButton(
            icon: Icons.refresh_rounded,
            tooltip: 'Refresh mesh telemetry',
            onPressed: _loadStats,
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: LiquidMeshBackground(
        child: SafeArea(
          child: _isLoading
              ? const Center(
                  child: CircularProgressIndicator(color: AppTheme.primary),
                )
              : Column(
                  children: [
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          _buildIdentityCard(),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              Expanded(
                                child: _buildStatCard(
                                  title: 'Connected Peers',
                                  value:
                                      '${_stats['connectedPeersCount'] ?? 0}',
                                  subtitle: 'Direct BLE links',
                                  icon: Icons.bluetooth_connected_rounded,
                                  accentColor: AppTheme.mint,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _buildStatCard(
                                  title: 'Pending Outbox',
                                  value: '${_stats['pendingOutboxCount'] ?? 0}',
                                  subtitle: 'Store & forward',
                                  icon: Icons.outbox_rounded,
                                  accentColor: AppTheme.amber,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: _buildStatCard(
                                  title: 'Sent Messages',
                                  value: '${_stats['totalSent'] ?? 0}',
                                  subtitle: 'E2EE packets',
                                  icon: Icons.send_rounded,
                                  accentColor: AppTheme.primary,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _buildStatCard(
                                  title: 'Relayed Hops',
                                  value: '${_stats['totalRelayed'] ?? 0}',
                                  subtitle: 'Mesh forwards',
                                  icon: Icons.alt_route_rounded,
                                  accentColor: AppTheme.secondary,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),

                          // Protocol Health Card
                          LiquidGlass(
                            borderRadius: AppTheme.radiusCard,
                            borderColor: AppTheme.mint.withValues(alpha: 0.4),
                            padding: const EdgeInsets.all(16),
                            child: Row(
                              children: [
                                LiquidGlass(
                                  borderRadius: AppTheme.radiusPill,
                                  tintColor: AppTheme.mintContainer,
                                  child: const SizedBox(
                                    width: 44,
                                    height: 44,
                                    child: Icon(
                                      Icons.verified_rounded,
                                      color: AppTheme.mint,
                                      size: 24,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Flooding Relay Mesh Active',
                                        style: AppTheme.titleSm.copyWith(
                                          color: AppTheme.mint,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      const Text(
                                        'CBOR Envelope Encoding · LRU Cache Deduplication',
                                        style: AppTheme.monoSm,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Bottom Liquid Glass Pill Action Button
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                      child: LiquidGlass(
                        borderRadius: AppTheme.radiusPill,
                        tintColor: AppTheme.sosContainer,
                        borderColor: AppTheme.sosRed.withValues(alpha: 0.65),
                        onTap: _purgeOutbox,
                        child: SizedBox(
                          width: double.infinity,
                          height: 50,
                          child: Center(
                            child: Text(
                              'Purge Expired Outbox Messages',
                              style: AppTheme.labelLg.copyWith(
                                color: AppTheme.onSosContainer,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _buildIdentityCard() {
    final devId = _stats['deviceId']?.toString() ?? 'Unknown';
    return LiquidGlass(
      borderRadius: AppTheme.radiusCard,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Text(
                  'Cryptographic Node Identity',
                  style: AppTheme.titleSm,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: AppTheme.mintContainer,
                  borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                  border: Border.all(
                    color: AppTheme.mint.withValues(alpha: 0.45),
                  ),
                ),
                child: Text(
                  'ACTIVE',
                  style: AppTheme.microLabel.copyWith(
                    color: AppTheme.onMintContainer,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          MeshDeviceIdRow(
            deviceId: devId,
            showFingerprintIcon: false,
            textColor: AppTheme.primary,
          ),
          const SizedBox(height: 12),
          Text(
            'Ed25519 Signatures + X25519 Key Exchange Active',
            style: AppTheme.monoSm.copyWith(color: AppTheme.mint),
          ),
        ],
      ),
    );
  }

  Widget _buildStatCard({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color accentColor,
  }) {
    return LiquidGlass(
      borderRadius: AppTheme.radiusCard,
      borderColor: accentColor.withValues(alpha: 0.4),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LiquidGlass(
            borderRadius: AppTheme.radiusSm,
            tintColor: accentColor.withValues(alpha: 0.14),
            borderColor: accentColor.withValues(alpha: 0.25),
            child: SizedBox(
              width: 36,
              height: 36,
              child: Icon(icon, color: accentColor, size: 19),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            value,
            style: AppTheme.displayLgMobile.copyWith(
              color: accentColor,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.titleSm,
          ),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.bodySm,
          ),
        ],
      ),
    );
  }
}
