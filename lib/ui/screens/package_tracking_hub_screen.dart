import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../protocol/models/relief_package.dart';
import '../../services/mesh_service.dart';
import '../../services/package_qr_service.dart';
import '../theme/app_theme.dart';
import '../widgets/mesh_ui_components.dart';
import '../widgets/package_route_graphic.dart';
import 'package_detail_screen.dart';
import 'register_package_screen.dart';

class PackageTrackingHubScreen extends StatefulWidget {
  final MeshService meshService;
  final PackageQrService? qrService;

  const PackageTrackingHubScreen({
    super.key,
    required this.meshService,
    this.qrService,
  });

  @override
  State<PackageTrackingHubScreen> createState() =>
      _PackageTrackingHubScreenState();
}

class _PackageTrackingHubScreenState extends State<PackageTrackingHubScreen> {
  List<ReliefPackage> _packages = [];
  bool _loading = true;
  bool _loadingInFlight = false;
  bool _reloadPending = false;
  String _searchQuery = '';
  int _filterIndex = 0; // 0: All, 1: Active, 2: Delivered, 3: Alerts
  final TextEditingController _searchController = TextEditingController();
  late final PackageQrService _qrService;

  @override
  void initState() {
    super.initState();
    _qrService = widget.qrService ?? const PackageQrService();
    _loadPackages();
    widget.meshService.addListener(_onServiceUpdate);
  }

  @override
  void dispose() {
    _searchController.dispose();
    widget.meshService.removeListener(_onServiceUpdate);
    super.dispose();
  }

  void _onServiceUpdate() {
    if (mounted) setState(() {});
    _loadPackages();
  }

  Future<void> _loadPackages() async {
    if (_loadingInFlight) {
      _reloadPending = true;
      return;
    }
    _loadingInFlight = true;
    try {
      final list = await widget.meshService.packageRepo.getAllPackages();
      if (mounted) {
        setState(() {
          _packages = list;
          _loading = false;
        });
      }
    } finally {
      _loadingInFlight = false;
      if (_reloadPending && mounted) {
        _reloadPending = false;
        _loadPackages();
      }
    }
  }

  List<ReliefPackage> get _filteredPackages {
    return _packages.where((p) {
      if (_filterIndex == 1) {
        if (p.currentStatus == PackageStatus.delivered ||
            p.currentStatus == PackageStatus.distributionCompleted ||
            p.currentStatus.isException) {
          return false;
        }
      } else if (_filterIndex == 2) {
        if (p.currentStatus != PackageStatus.delivered &&
            p.currentStatus != PackageStatus.distributionCompleted) {
          return false;
        }
      } else if (_filterIndex == 3) {
        if (!p.currentStatus.isException) return false;
      }

      if (_searchQuery.trim().isNotEmpty) {
        final q = _searchQuery.trim().toLowerCase();
        return p.trackingId.toLowerCase().contains(q) ||
            p.itemName.toLowerCase().contains(q) ||
            p.destinationCamp.toLowerCase().contains(q);
      }
      return true;
    }).toList();
  }

  Future<void> _openQrLookupDialog() async {
    final controller = TextEditingController();
    final scanOutcome = await showDialog<({ReliefPackage package, bool autoAdded})>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.sheetSurface,
        title: const Row(
          children: [
            Icon(Icons.qr_code_scanner_rounded, color: AppTheme.primary, size: 20),
            SizedBox(width: 8),
            Expanded(
              child: Text('Scan or Verify Package QR', style: AppTheme.headlineMd),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primary,
                  foregroundColor: AppTheme.onPrimary,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                  ),
                ),
                onPressed: () async {
                  try {
                    final raw = await _qrService.scanWithCamera();
                    if (raw == null || raw.trim().isEmpty || !ctx.mounted) return;
                    final res = await widget.meshService.scanAndAutoImportPackage(raw);
                    if (!ctx.mounted) return;
                    if (res.package == null) {
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        const SnackBar(
                          backgroundColor: AppTheme.sosRed,
                          content: Text('Scanned QR is not a valid relief package.'),
                        ),
                      );
                    } else {
                      Navigator.pop(
                        ctx,
                        (package: res.package!, autoAdded: res.autoAdded),
                      );
                    }
                  } catch (e) {
                    if (ctx.mounted) {
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        SnackBar(
                          backgroundColor: AppTheme.sosRed,
                          content: Text('$e'),
                        ),
                      );
                    }
                  }
                },
                icon: const Icon(Icons.camera_alt_rounded, size: 18),
                label: const Text('Camera QR Scan (Auto-Add)'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.mint,
                  side: BorderSide(color: AppTheme.mint.withValues(alpha: 0.5)),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                  ),
                ),
                onPressed: () async {
                  try {
                    final raw = await _qrService.scanFromGallery();
                    if (raw == null || raw.trim().isEmpty || !ctx.mounted) return;
                    final res = await widget.meshService.scanAndAutoImportPackage(raw);
                    if (!ctx.mounted) return;
                    if (res.package == null) {
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        const SnackBar(
                          backgroundColor: AppTheme.sosRed,
                          content: Text('Image QR is not a valid relief package.'),
                        ),
                      );
                    } else {
                      Navigator.pop(
                        ctx,
                        (package: res.package!, autoAdded: res.autoAdded),
                      );
                    }
                  } catch (e) {
                    if (ctx.mounted) {
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        SnackBar(
                          backgroundColor: AppTheme.sosRed,
                          content: Text('$e'),
                        ),
                      );
                    }
                  }
                },
                icon: const Icon(Icons.photo_library_rounded, size: 18),
                label: const Text('Scan Saved QR Image'),
              ),
              const SizedBox(height: 14),
              const Text(
                'OR ENTER TRACKING ID / QR LINK',
                style: AppTheme.microLabel,
              ),
              const SizedBox(height: 6),
              TextField(
                controller: controller,
                style: AppTheme.bodyMd,
                decoration: const InputDecoration(
                  hintText: 'PKG-2026-001 or relieftrack://pkg/...',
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
              backgroundColor: AppTheme.primary,
              foregroundColor: AppTheme.onPrimary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusPill),
              ),
            ),
            onPressed: () async {
              final raw = controller.text.trim();
              if (raw.isEmpty) return;
              try {
                final res = await widget.meshService.scanAndAutoImportPackage(raw);
                if (!ctx.mounted) return;
                if (res.package == null) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    const SnackBar(
                      backgroundColor: AppTheme.sosRed,
                      content: Text('Invalid QR code or package not found.'),
                    ),
                  );
                } else {
                  Navigator.pop(
                    ctx,
                    (package: res.package!, autoAdded: res.autoAdded),
                  );
                }
              } catch (e) {
                if (ctx.mounted) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    SnackBar(backgroundColor: AppTheme.sosRed, content: Text('$e')),
                  );
                }
              }
            },
            child: const Text('Verify / Add'),
          ),
        ],
      ),
    );

    if (scanOutcome != null && mounted) {
      await _loadPackages();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppTheme.mint,
          content: Text(
            scanOutcome.autoAdded
                ? 'Scanned & auto-added ${scanOutcome.package.trackingId} offline!'
                : 'Verified ${scanOutcome.package.trackingId}',
            style: AppTheme.labelMd.copyWith(color: AppTheme.onMint),
          ),
        ),
      );
      _openDetail(scanOutcome.package.trackingId);
    }
  }

  void _openDetail(String trackingId) {
    HapticFeedback.selectionClick();
    Navigator.of(context)
        .push(
          AppTheme.smoothRoute(
            PackageDetailScreen(
              meshService: widget.meshService,
              trackingId: trackingId,
            ),
          ),
        )
        .then((_) => _loadPackages());
  }

  Future<void> _syncNow() async {
    HapticFeedback.selectionClick();
    final res = await widget.meshService.syncWithBackend();
    await _loadPackages();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: res.reachable ? AppTheme.mint : AppTheme.amber,
        content: Text(
          res.reachable
              ? (res.relayedToMesh > 0
                  ? 'Synced (${res.pushed} sent, ${res.pulled} pulled • ${res.relayedToMesh} bridged to BLE mesh).'
                  : 'Synced (${res.pushed} sent, ${res.pulled} updated).')
              : 'Offline (${res.pendingCount} queued) — changes will sync automatically when connected.',
          style: AppTheme.labelMd.copyWith(color: AppTheme.onPrimary),
        ),
        action: SnackBarAction(
          label: 'Server',
          textColor: AppTheme.onPrimary,
          onPressed: _openBackendConfigDialog,
        ),
      ),
    );
  }

  Future<void> _openBackendConfigDialog() async {
    final urlCtrl = TextEditingController(
      text: widget.meshService.backendBaseUrl,
    );
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.cloud_sync_rounded, color: AppTheme.primary, size: 20),
            SizedBox(width: 8),
            Expanded(
              child: Text('Package Backend Server', style: AppTheme.headlineMd),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('SERVER URL', style: AppTheme.microLabel),
            const SizedBox(height: 6),
            TextField(
              controller: urlCtrl,
              style: AppTheme.monoMd,
              decoration: const InputDecoration(
                hintText: 'http://127.0.0.1:8000',
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'USB Android: run "adb reverse tcp:8000 tcp:8000" and keep http://127.0.0.1:8000.\nWi-Fi LAN: use your laptop IP (e.g. http://192.168.x.x:8000).',
              style: AppTheme.bodySm,
            ),
          ],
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
              Navigator.pop(ctx);
              await widget.meshService.setBackendBaseUrl(urlCtrl.text);
              await _loadPackages();
            },
            child: const Text('Save & Sync'),
          ),
        ],
      ),
    );
  }

  Future<void> _openRegister() async {
    HapticFeedback.selectionClick();
    final created = await Navigator.of(context).push<ReliefPackage>(
      AppTheme.smoothRoute(
        RegisterPackageScreen(meshService: widget.meshService),
      ),
    );
    await _loadPackages();
    if (created != null && mounted) {
      _openDetail(created.trackingId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final role = widget.meshService.activeReliefRole;
    final canRegister =
        role == ReliefUserRole.admin || role == ReliefUserRole.warehouseManager;

    final inTransitCount = _packages
        .where((p) =>
            p.currentStatus == PackageStatus.pickedUp ||
            p.currentStatus == PackageStatus.inTransit ||
            p.currentStatus == PackageStatus.reachedDestination)
        .length;
    final deliveredCount = _packages
        .where((p) =>
            p.currentStatus == PackageStatus.delivered ||
            p.currentStatus == PackageStatus.distributionCompleted)
        .length;
    final alertCount = _packages.where((p) => p.currentStatus.isException).length;
    final filtered = _filteredPackages;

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
              tintColor: AppTheme.mintContainer,
              borderColor: AppTheme.mint.withValues(alpha: 0.35),
              child: const SizedBox(
                width: 40,
                height: 40,
                child: Icon(
                  Icons.inventory_2_rounded,
                  color: AppTheme.mint,
                  size: 20,
                ),
              ),
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'Relief Package Tracker',
                overflow: TextOverflow.ellipsis,
                style: AppTheme.headlineMd,
              ),
            ),
          ],
        ),
        actions: [
          MeshCircleIconButton(
            icon: Icons.cloud_sync_rounded,
            tooltip: 'Sync with Package Backend',
            tintColor: widget.meshService.isBackendReachable
                ? AppTheme.mintContainer
                : null,
            iconColor: widget.meshService.isBackendReachable
                ? AppTheme.mint
                : (widget.meshService.pendingBackendSyncCount > 0
                    ? AppTheme.amber
                    : AppTheme.onSurface),
            badgeCount: widget.meshService.pendingBackendSyncCount > 0
                ? widget.meshService.pendingBackendSyncCount
                : null,
            onPressed: _syncNow,
          ),
          const SizedBox(width: 8),
          MeshCircleIconButton(
            icon: Icons.qr_code_scanner_rounded,
            tooltip: 'Verify QR / Tracking ID',
            onPressed: _openQrLookupDialog,
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: LiquidMeshBackground(
        child: SafeArea(
          child: RefreshIndicator(
            color: AppTheme.primary,
            backgroundColor: AppTheme.sheetSurface,
            onRefresh: _loadPackages,
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 96),
              children: [
                // Active Role Switcher Pill
                LiquidGlass(
                  borderRadius: AppTheme.radiusPill,
                  tintColor: AppTheme.surfaceCardAlt,
                  padding: const EdgeInsets.all(4),
                  child: Row(
                    children: ReliefUserRole.values.map((r) {
                      final selected = r == role;
                      return Expanded(
                        child: GestureDetector(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            widget.meshService.setActiveReliefRole(r);
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            curve: Curves.easeOutCubic,
                            padding: const EdgeInsets.symmetric(vertical: 7),
                            decoration: BoxDecoration(
                              color: selected
                                  ? AppTheme.surfaceCard
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              r.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTheme.labelMd.copyWith(
                                color: selected
                                    ? AppTheme.primary
                                    : AppTheme.onSurfaceMuted,
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 12),

                // 4-Column KPI Row
                Row(
                  children: [
                    Expanded(
                      child: _metricTile('Total', '${_packages.length}', AppTheme.primary),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _metricTile('In Transit', '$inTransitCount', AppTheme.amber),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _metricTile('Delivered', '$deliveredCount', AppTheme.mint),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _metricTile('Alerts', '$alertCount', AppTheme.sosRed),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Search Pill
                LiquidGlass(
                  borderRadius: AppTheme.radiusPill,
                  tintColor: AppTheme.surfaceCardAlt,
                  child: TextField(
                    controller: _searchController,
                    onChanged: (v) => setState(() => _searchQuery = v),
                    style: AppTheme.bodyMd,
                    decoration: const InputDecoration(
                      hintText: 'Search PKG-2026-xxx or item...',
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      prefixIcon: Icon(
                        Icons.search_rounded,
                        size: 18,
                        color: AppTheme.onSurfaceMuted,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),

                // 4-Tab Filter Pill
                LiquidGlass(
                  borderRadius: AppTheme.radiusPill,
                  tintColor: AppTheme.surfaceCardAlt,
                  padding: const EdgeInsets.all(4),
                  child: Row(
                    children: [
                      _filterTab('All', 0),
                      _filterTab('Active', 1),
                      _filterTab('Delivered', 2),
                      _filterTab('Alerts', 3),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                if (_loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 48),
                    child: Center(
                      child: CircularProgressIndicator(color: AppTheme.primary),
                    ),
                  )
                else if (filtered.isEmpty)
                  LiquidGlass(
                    borderRadius: AppTheme.radiusCard,
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        const Icon(
                          Icons.inventory_2_outlined,
                          size: 36,
                          color: AppTheme.primary,
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'No Relief Packages Yet',
                          style: AppTheme.headlineMd,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Register a supply package or scan a QR label to start.',
                          textAlign: TextAlign.center,
                          style: AppTheme.bodySm,
                        ),
                      ],
                    ),
                  )
                else
                  ...filtered.map(
                    (pkg) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _buildPackageCard(pkg),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      floatingActionButton: canRegister
          ? LiquidGlass(
              borderRadius: AppTheme.radiusPill,
              gradient: AppTheme.primaryGradient,
              onTap: _openRegister,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.add_box_rounded,
                    size: 20,
                    color: AppTheme.onPrimary,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Register Package',
                    style: AppTheme.labelMd.copyWith(
                      color: AppTheme.onPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            )
          : null,
    );
  }

  Widget _metricTile(String label, String value, Color color) {
    return LiquidGlass(
      borderRadius: AppTheme.radiusDefault,
      borderColor: color.withValues(alpha: 0.35),
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
      child: Column(
        children: [
          Text(
            value,
            style: AppTheme.headlineMd.copyWith(
              color: color,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.microLabel,
          ),
        ],
      ),
    );
  }

  Widget _filterTab(String label, int index) {
    final selected = _filterIndex == index;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _filterIndex = index),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(vertical: 7),
          decoration: BoxDecoration(
            color: selected ? AppTheme.surfaceCard : Colors.transparent,
            borderRadius: BorderRadius.circular(AppTheme.radiusPill),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: AppTheme.labelMd.copyWith(
              color: selected ? AppTheme.primary : AppTheme.onSurfaceMuted,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPackageCard(ReliefPackage pkg) {
    return LiquidGlass(
      borderRadius: AppTheme.radiusCard,
      borderColor: pkg.currentStatus.color.withValues(alpha: 0.4),
      padding: const EdgeInsets.all(14),
      onTap: () => _openDetail(pkg.trackingId),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      pkg.trackingId,
                      style: AppTheme.monoMd.copyWith(color: AppTheme.primary),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: pkg.priority.color.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                      ),
                      child: Text(
                        pkg.priority.label,
                        style: AppTheme.microLabel.copyWith(
                          color: pkg.priority.color,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: pkg.currentStatus.color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                  border: Border.all(
                    color: pkg.currentStatus.color.withValues(alpha: 0.45),
                  ),
                ),
                child: Text(
                  pkg.currentStatus.label,
                  style: AppTheme.microLabel.copyWith(color: pkg.currentStatus.color),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${pkg.itemName} — ${pkg.quantity} ${pkg.unit}',
            style: AppTheme.titleSm,
          ),
          const SizedBox(height: 8),
          PackageRouteStrip(package: pkg, dense: true),
          if (pkg.assignedVolunteer != 'Unassigned') ...[
            const SizedBox(height: 6),
            Text(
              'Volunteer: ${pkg.assignedVolunteer}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTheme.bodySm,
            ),
          ],
        ],
      ),
    );
  }
}
