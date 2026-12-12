import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../protocol/models/crisis_supply_payload.dart';
import '../../protocol/models/relief_package.dart';
import '../../services/mesh_service.dart';
import '../theme/app_theme.dart';
import '../widgets/crisis_beacon_card.dart';
import '../widgets/crisis_supply_dialog.dart';
import '../widgets/mesh_ui_components.dart';

class CrisisHubScreen extends StatefulWidget {
  final MeshService meshService;

  const CrisisHubScreen({super.key, required this.meshService});

  @override
  State<CrisisHubScreen> createState() => _CrisisHubScreenState();
}

class _CrisisHubScreenState extends State<CrisisHubScreen>
    with SingleTickerProviderStateMixin {
  List<CrisisSupplyPayload> _beacons = [];
  Map<String, List<ReliefPackage>> _packagesByBeacon = {};
  bool _isLoading = true;
  bool _loadingInFlight = false;
  bool _reloadPending = false;
  CrisisRequestType? _selectedType;
  bool _criticalOnly = false;

  late AnimationController _pulseController;
  StreamSubscription? _msgSubscription;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    )..repeat(reverse: true);

    _loadBeacons();

    _msgSubscription = widget.meshService.onMessageReceived.listen((_) {
      _loadBeacons();
    });

    widget.meshService.addListener(_onServiceUpdate);
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _msgSubscription?.cancel();
    widget.meshService.removeListener(_onServiceUpdate);
    super.dispose();
  }

  void _onServiceUpdate() {
    _loadBeacons();
  }

  Future<void> _loadBeacons() async {
    if (_loadingInFlight) {
      _reloadPending = true;
      return;
    }
    _loadingInFlight = true;
    try {
      final list = await widget.meshService.getCrisisBeacons();
      final packages = await widget.meshService.packageRepo.getAllPackages();
      final byBeacon = <String, List<ReliefPackage>>{};
      for (final pkg in packages) {
        final bid = pkg.linkedBeaconId;
        if (bid != null && bid.isNotEmpty) {
          byBeacon.putIfAbsent(bid, () => []).add(pkg);
        }
      }
      if (mounted) {
        setState(() {
          _beacons = list;
          _packagesByBeacon = byBeacon;
          _isLoading = false;
        });
      }
    } finally {
      _loadingInFlight = false;
      if (_reloadPending && mounted) {
        _reloadPending = false;
        _loadBeacons();
      }
    }
  }

  List<CrisisSupplyPayload> get _filteredBeacons {
    return _beacons.where((b) {
      if (_selectedType != null && b.type != _selectedType) return false;
      if (_criticalOnly && b.urgency != CrisisUrgency.critical) return false;
      return true;
    }).toList();
  }

  int get _criticalCount =>
      _beacons.where((b) => b.urgency == CrisisUrgency.critical).length;
  int get _needsCount =>
      _beacons.where((b) => b.type == CrisisRequestType.request).length;
  int get _offersCount =>
      _beacons.where((b) => b.type == CrisisRequestType.offer).length;

  void _showQuickSosDialog() {
    final locationController = TextEditingController();
    final detailsController = TextEditingController();
    int peopleCount = 1;
    int injuredCount = 0;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: AppTheme.sheetSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusCardLg),
            side: BorderSide(color: AppTheme.sosRed.withValues(alpha: 0.7)),
          ),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: const BoxDecoration(
                  gradient: AppTheme.sosGradient,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.emergency_rounded,
                  color: AppTheme.onSosRed,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'QUICK SOS BEACON',
                  style: AppTheme.titleSm.copyWith(color: AppTheme.sosRed),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Broadcasts an immediate CRITICAL Search & Rescue beacon across the Bluetooth mesh without internet.',
                  style: AppTheme.bodySm,
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: locationController,
                  autofocus: true,
                  style: AppTheme.bodyMd,
                  decoration: const InputDecoration(
                    labelText: 'Current Location / Landmark',
                    hintText: 'e.g. 3rd Floor Rooftop, Near Water Tank',
                    prefixIcon:
                        Icon(Icons.place_rounded, color: AppTheme.sosRed),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: detailsController,
                  style: AppTheme.bodyMd,
                  decoration: const InputDecoration(
                    labelText: 'Emergency Details',
                    hintText: 'e.g. Water rising, 1 elderly with asthma',
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.glassBase,
                    borderRadius:
                        BorderRadius.circular(AppTheme.radiusDefault),
                    border: Border.all(color: AppTheme.glassBorder),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          const Text('People Count', style: AppTheme.labelLg),
                          const Spacer(),
                          IconButton(
                            icon: const Icon(Icons.remove_circle_outline),
                            onPressed: () {
                              if (peopleCount > 1) {
                                setDialogState(() => peopleCount--);
                              }
                            },
                          ),
                          Text(
                            '$peopleCount',
                            style: AppTheme.titleSm.copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.add_circle_outline),
                            onPressed: () =>
                                setDialogState(() => peopleCount++),
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          Text(
                            'Injured',
                            style: AppTheme.labelLg
                                .copyWith(color: AppTheme.sosRed),
                          ),
                          const Spacer(),
                          IconButton(
                            icon: const Icon(
                              Icons.remove_circle_outline,
                              color: AppTheme.sosRed,
                            ),
                            onPressed: () {
                              if (injuredCount > 0) {
                                setDialogState(() => injuredCount--);
                              }
                            },
                          ),
                          Text(
                            '$injuredCount',
                            style: AppTheme.titleSm.copyWith(
                              color: AppTheme.sosRed,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(
                              Icons.add_circle_outline,
                              color: AppTheme.sosRed,
                            ),
                            onPressed: () =>
                                setDialogState(() => injuredCount++),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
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
                backgroundColor: AppTheme.sosRed,
                foregroundColor: AppTheme.onSosRed,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                ),
              ),
              onPressed: () async {
                final loc = locationController.text.trim();
                final details = detailsController.text.trim();
                Navigator.pop(ctx);

                await widget.meshService.broadcastQuickSos(
                  location: loc,
                  details: details,
                  adultsCount: peopleCount,
                  injuredCount: injuredCount,
                );

                await _loadBeacons();

                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      backgroundColor: AppTheme.sosRed,
                      content: Text(
                        'CRITICAL SOS BEACON BROADCASTED TO MESH!',
                        style: AppTheme.labelMd.copyWith(
                          color: AppTheme.onSosRed,
                        ),
                      ),
                    ),
                  );
                }
              },
              child: const Text('BROADCAST SOS NOW'),
            ),
          ],
        ),
      ),
    );
  }

  void _openSupplyDialog({CrisisRequestType type = CrisisRequestType.request}) {
    HapticFeedback.selectionClick();
    showDialog(
      context: context,
      builder: (_) => CrisisSupplyDialog(
        meshService: widget.meshService,
        initialType: type,
      ),
    ).then((val) {
      if (val == true) _loadBeacons();
    });
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredBeacons;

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
              gradient: AppTheme.sosGradient,
              child: const SizedBox(
                width: 40,
                height: 40,
                child: Icon(
                  Icons.shield_rounded,
                  color: AppTheme.onSosRed,
                  size: 20,
                ),
              ),
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Disaster & SOS Hub',
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.headlineMd,
                  ),
                  Text(
                    'Offline Crisis Supply Coordination',
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.bodySm,
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          MeshCircleIconButton(
            icon: Icons.refresh_rounded,
            tooltip: 'Refresh SOS beacons',
            onPressed: _loadBeacons,
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: LiquidMeshBackground(
        child: SafeArea(
          child: RefreshIndicator(
            color: AppTheme.sosRed,
            backgroundColor: AppTheme.sheetSurface,
            onRefresh: _loadBeacons,
            child: ListView(
              padding: const EdgeInsets.only(bottom: 96),
              children: [
                // 4-Column Compact Telemetry Tiles
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: _buildMetricTile(
                          label: 'Total Beacons',
                          count: '${_beacons.length}',
                          color: AppTheme.primary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildMetricTile(
                          label: 'Critical SOS',
                          count: '$_criticalCount',
                          color: AppTheme.sosRed,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildMetricTile(
                          label: 'Supply Needs',
                          count: '$_needsCount',
                          color: AppTheme.amber,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildMetricTile(
                          label: 'Offers',
                          count: '$_offersCount',
                          color: AppTheme.mint,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Pulsing Emergency SOS Pill Banner
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: LiquidGlass(
                    borderRadius: AppTheme.radiusCard,
                    tintColor: AppTheme.sosContainer,
                    borderColor: AppTheme.sosRed.withValues(alpha: 0.4),
                    padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
                    child: Row(
                      children: [
                        AnimatedBuilder(
                          animation: _pulseController,
                          child: RepaintBoundary(
                            child: LiquidGlass(
                              borderRadius: AppTheme.radiusPill,
                              tintColor: AppTheme.surfaceCard,
                              borderColor:
                                  AppTheme.sosRed.withValues(alpha: 0.5),
                              child: const SizedBox(
                                width: 38,
                                height: 38,
                                child: Icon(
                                  Icons.sos_rounded,
                                  color: AppTheme.sosRed,
                                  size: 20,
                                ),
                              ),
                            ),
                          ),
                          builder: (context, child) => Transform.scale(
                            scale: 0.94 + (_pulseController.value * 0.08),
                            child: child,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Life-Threatening Emergency?',
                            style: AppTheme.titleSm.copyWith(
                              color: AppTheme.onSosContainer,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        LiquidGlass(
                          borderRadius: AppTheme.radiusPill,
                          gradient: AppTheme.sosGradient,
                          onTap: _showQuickSosDialog,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          child: Text(
                            '1-TAP SOS',
                            style: AppTheme.labelMd.copyWith(
                              color: AppTheme.onSosRed,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // Streamlined Segmented Pill Tabs
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: LiquidGlass(
                    borderRadius: AppTheme.radiusPill,
                    tintColor: AppTheme.surfaceCardAlt,
                    borderColor: AppTheme.borderSubtle,
                    padding: const EdgeInsets.all(4),
                    child: Row(
                      children: [
                        _buildTypeTab(label: 'All Beacons', type: null),
                        const SizedBox(width: 4),
                        _buildTypeTab(
                          label: 'Supply Needs',
                          type: CrisisRequestType.request,
                        ),
                        const SizedBox(width: 4),
                        _buildTypeTab(
                          label: 'Supply Offers',
                          type: CrisisRequestType.offer,
                        ),
                      ],
                    ),
                  ),
                ),

                if (_criticalCount > 0) ...[
                  const SizedBox(height: 10),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: LiquidGlass(
                        borderRadius: AppTheme.radiusPill,
                        tintColor: _criticalOnly
                            ? AppTheme.sosRed
                            : AppTheme.sosContainer,
                        borderColor: AppTheme.sosRed.withValues(alpha: 0.55),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                        onTap: () =>
                            setState(() => _criticalOnly = !_criticalOnly),
                        child: Text(
                          'Critical Only ($_criticalCount)',
                          style: AppTheme.labelMd.copyWith(
                            color: _criticalOnly
                                ? AppTheme.onSosRed
                                : AppTheme.sosRed,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],

                const SizedBox(height: 8),

                // Beacons Feed
                if (_isLoading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 48),
                    child: Center(
                      child: CircularProgressIndicator(color: AppTheme.sosRed),
                    ),
                  )
                else if (filtered.isEmpty)
                  _buildEmptyState()
                else
                  ...filtered.map(
                    (beacon) => CrisisBeaconCard(
                      beacon: beacon,
                      meshService: widget.meshService,
                      linkedPackages: _packagesByBeacon[beacon.id] ?? const [],
                      onUpdated: _loadBeacons,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      floatingActionButton: LiquidGlass(
        borderRadius: AppTheme.radiusPill,
        gradient: AppTheme.sosGradient,
        onTap: () => _openSupplyDialog(),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.add_alert_rounded,
              size: 20,
              color: AppTheme.onSosRed,
            ),
            const SizedBox(width: 8),
            Text(
              'Request / Offer Supplies',
              style: AppTheme.labelMd.copyWith(
                color: AppTheme.onSosRed,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMetricTile({
    required String label,
    required String count,
    required Color color,
  }) {
    return LiquidGlass(
      borderRadius: AppTheme.radiusDefault,
      borderColor: color.withValues(alpha: 0.35),
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
      child: Column(
        children: [
          Text(
            count,
            style: AppTheme.headlineMd.copyWith(
              color: color,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.microLabel.copyWith(height: 1.2),
          ),
        ],
      ),
    );
  }

  Widget _buildTypeTab({
    required String label,
    required CrisisRequestType? type,
  }) {
    final isSelected = _selectedType == type;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _selectedType = type),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: isSelected ? AppTheme.surfaceElevated : Colors.transparent,
            borderRadius: BorderRadius.circular(AppTheme.radiusPill),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.labelMd.copyWith(
              color: isSelected ? AppTheme.primary : AppTheme.onSurfaceMuted,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Padding(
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
              child: const SizedBox(
                width: 68,
                height: 68,
                child: Icon(
                  Icons.satellite_alt_rounded,
                  size: 32,
                  color: AppTheme.primary,
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'No Crisis Beacons Active in Range',
              textAlign: TextAlign.center,
              style: AppTheme.headlineMd,
            ),
            const SizedBox(height: 8),
            Text(
              'You are monitoring the offline Bluetooth mesh channel.\nTap below to broadcast emergency needs or offer relief supplies.',
              textAlign: TextAlign.center,
              style: AppTheme.bodyMd.copyWith(color: AppTheme.onSurfaceMuted),
            ),
            const SizedBox(height: 18),
            LiquidGlass(
              borderRadius: AppTheme.radiusPill,
              tintColor: AppTheme.primaryContainer,
              borderColor: AppTheme.primary.withValues(alpha: 0.5),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              onTap: () => _openSupplyDialog(type: CrisisRequestType.offer),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.volunteer_activism_rounded,
                    size: 18,
                    color: AppTheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Offer Relief Supplies to Mesh',
                    style: AppTheme.labelMd.copyWith(color: AppTheme.primary),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
