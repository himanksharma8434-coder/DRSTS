import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../protocol/models/relief_package.dart';
import '../../services/mesh_service.dart';
import '../../services/offline_gps_service.dart';
import '../../services/package_qr_service.dart';
import '../theme/app_theme.dart';
import '../widgets/mesh_ui_components.dart';
import '../widgets/package_route_graphic.dart';

class PackageDetailScreen extends StatefulWidget {
  final MeshService meshService;
  final String trackingId;
  final OfflineGpsService? gpsService;
  final PackageQrService? qrService;

  const PackageDetailScreen({
    super.key,
    required this.meshService,
    required this.trackingId,
    this.gpsService,
    this.qrService,
  });

  @override
  State<PackageDetailScreen> createState() => _PackageDetailScreenState();
}

class _PackageDetailScreenState extends State<PackageDetailScreen> {
  ReliefPackage? _pkg;
  List<PackageTrackingEvent> _history = [];
  List<PackageDistributionEvent> _distributions = [];
  bool _loading = true;
  bool _loadingInFlight = false;
  bool _reloadPending = false;
  bool _acquiringGps = false;
  bool _autoCaptureGps = false;
  bool _manualCoordsEdited = false;
  bool _showManualCoords = false;
  bool _savingQr = false;
  OfflineGpsFix? _lastCapturedFix;
  late final OfflineGpsService _gpsService;
  late final PackageQrService _qrService;

  final _notesController = TextEditingController();
  final _latController = TextEditingController();
  final _lngController = TextEditingController();

  final _receivedController = TextEditingController();
  final _damagedController = TextEditingController(text: '0');
  final _missingController = TextEditingController(text: '0');
  final _confirmRemarksController = TextEditingController();

  final _distQtyController = TextEditingController();
  final _beneficiariesController = TextEditingController(text: '0');
  final _distRemarksController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _gpsService = widget.gpsService ?? const OfflineGpsService();
    _qrService = widget.qrService ?? const PackageQrService();
    _loadData();
    widget.meshService.addListener(_onServiceUpdated);
  }

  @override
  void dispose() {
    widget.meshService.removeListener(_onServiceUpdated);
    _notesController.dispose();
    _latController.dispose();
    _lngController.dispose();
    _receivedController.dispose();
    _damagedController.dispose();
    _missingController.dispose();
    _confirmRemarksController.dispose();
    _distQtyController.dispose();
    _beneficiariesController.dispose();
    _distRemarksController.dispose();
    super.dispose();
  }

  void _onServiceUpdated() {
    _loadData();
  }

  Future<void> _loadData() async {
    if (_loadingInFlight) {
      _reloadPending = true;
      return;
    }
    _loadingInFlight = true;
    try {
      final pkg = await widget.meshService.packageRepo
          .getByTrackingId(widget.trackingId);
      final history =
          await widget.meshService.packageRepo.getHistory(widget.trackingId);
      final dists = await widget.meshService.packageRepo
          .getDistributions(widget.trackingId);
      if (mounted) {
        setState(() {
          _pkg = pkg;
          _history = history;
          _distributions = dists;
          if (pkg != null && _receivedController.text.isEmpty) {
            _receivedController.text = '${pkg.quantity}';
          }
          _loading = false;
        });
      }
    } finally {
      _loadingInFlight = false;
      if (_reloadPending && mounted) {
        _reloadPending = false;
        _loadData();
      }
    }
  }

  Future<OfflineGpsFix?> _captureSatelliteGps({
    bool showFeedback = true,
  }) async {
    if (_acquiringGps) return null;
    setState(() => _acquiringGps = true);
    try {
      final fix = await _gpsService.captureCurrentFix();
      if (!mounted) return fix;
      setState(() {
        _latController.text = fix.latitude.toStringAsFixed(5);
        _lngController.text = fix.longitude.toStringAsFixed(5);
        _lastCapturedFix = fix;
        _manualCoordsEdited = false;
        _acquiringGps = false;
      });
      if (showFeedback) {
        final accText = fix.accuracyMeters > 0
            ? ' • ±${fix.accuracyMeters.round()}m'
            : '';
        _showSuccess(
          '${fix.providerLabel}: ${fix.latitude.toStringAsFixed(5)}, ${fix.longitude.toStringAsFixed(5)}$accText',
        );
      }
      return fix;
    } catch (e) {
      if (mounted) {
        setState(() => _acquiringGps = false);
        _showError('$e');
      }
      return null;
    }
  }

  Future<void> _transitionTo(PackageStatus nextStatus) async {
    if (_autoCaptureGps &&
        (!_manualCoordsEdited ||
            _latController.text.trim().isEmpty ||
            _lngController.text.trim().isEmpty)) {
      await _captureSatelliteGps(showFeedback: false);
    }

    double? lat;
    double? lng;
    if (_latController.text.trim().isNotEmpty &&
        _lngController.text.trim().isNotEmpty) {
      lat = double.tryParse(_latController.text.trim());
      lng = double.tryParse(_lngController.text.trim());
      if (lat == null || lng == null || lat < -90 || lat > 90 || lng < -180 || lng > 180) {
        _showError('Invalid latitude/longitude coordinates.');
        return;
      }
    }

    try {
      await widget.meshService.updatePackageStatus(
        trackingId: widget.trackingId,
        newStatus: nextStatus,
        notes: _notesController.text.trim(),
        latitude: lat,
        longitude: lng,
      );
      _notesController.clear();
      await _loadData();
      _showSuccess('Status updated to ${nextStatus.label}');
    } catch (e) {
      _showError('$e');
    }
  }

  void _openFullScreenQr(ReliefPackage pkg) {
    HapticFeedback.selectionClick();
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusCard),
        ),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    pkg.trackingId,
                    style: AppTheme.headlineMd.copyWith(color: AppTheme.primary),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '${pkg.itemName} (${pkg.quantity} ${pkg.unit})',
                textAlign: TextAlign.center,
                style: AppTheme.titleSm,
              ),
              Text(
                '${pkg.sourceWarehouse} → ${pkg.destinationCamp}',
                textAlign: TextAlign.center,
                style: AppTheme.bodySm,
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(AppTheme.radiusDefault),
                  border: Border.all(color: AppTheme.borderStrong),
                ),
                child: QrImageView(
                  data: pkg.qrScanPayload,
                  version: QrVersions.auto,
                  size: 230,
                  eyeStyle: const QrEyeStyle(
                    eyeShape: QrEyeShape.square,
                    color: AppTheme.onSurface,
                  ),
                  dataModuleStyle: const QrDataModuleStyle(
                    dataModuleShape: QrDataModuleShape.square,
                    color: AppTheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Scan with bitmsg camera to verify or auto-add offline',
                textAlign: TextAlign.center,
                style: AppTheme.bodySm.copyWith(color: AppTheme.mint),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () => _saveQrImage(pkg),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                    foregroundColor: AppTheme.onPrimary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                    ),
                  ),
                  icon: const Icon(Icons.download_rounded, size: 18),
                  label: const Text('Save QR Image (.PNG)'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _saveQrImage(ReliefPackage pkg) async {
    if (_savingQr) return;
    setState(() => _savingQr = true);
    try {
      final path = await _qrService.savePackageQrPng(pkg);
      if (mounted) {
        _showSuccess('Saved QR PNG: $path');
      }
    } catch (e) {
      if (mounted) {
        _showError('$e');
      }
    } finally {
      if (mounted) {
        setState(() => _savingQr = false);
      }
    }
  }

  Future<void> _confirmDelivery() async {
    final rec = int.tryParse(_receivedController.text.trim()) ?? -1;
    final dmg = int.tryParse(_damagedController.text.trim()) ?? 0;
    final mis = int.tryParse(_missingController.text.trim()) ?? 0;
    try {
      await widget.meshService.confirmPackageDelivery(
        trackingId: widget.trackingId,
        receivedQuantity: rec,
        damagedQuantity: dmg,
        missingQuantity: mis,
        remarks: _confirmRemarksController.text.trim(),
      );
      await _loadData();
      _showSuccess('Delivery confirmed at destination camp.');
    } catch (e) {
      _showError('$e');
    }
  }

  Future<void> _recordDistribution() async {
    final qty = int.tryParse(_distQtyController.text.trim()) ?? 0;
    final ben = int.tryParse(_beneficiariesController.text.trim()) ?? 0;
    try {
      await widget.meshService.recordPackageDistribution(
        trackingId: widget.trackingId,
        quantityDistributed: qty,
        beneficiariesCount: ben,
        remarks: _distRemarksController.text.trim(),
      );
      _distQtyController.clear();
      _distRemarksController.clear();
      await _loadData();
      _showSuccess('Camp distribution recorded.');
    } catch (e) {
      _showError('$e');
    }
  }

  void _showError(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(backgroundColor: AppTheme.sosRed, content: Text(msg)),
    );
  }

  void _showSuccess(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: AppTheme.sheetSurface,
        content: Text(msg, style: AppTheme.labelMd.copyWith(color: AppTheme.mint)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final role = widget.meshService.activeReliefRole;
    final pkg = _pkg;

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
            Expanded(
              child: Text(
                pkg?.trackingId ?? widget.trackingId,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.headlineMd,
              ),
            ),
          ],
        ),
      ),
      body: LiquidMeshBackground(
        child: SafeArea(
          child: _loading
              ? const Center(child: CircularProgressIndicator(color: AppTheme.primary))
              : pkg == null
                  ? Center(
                      child: Text(
                        'Package "${widget.trackingId}" not found.',
                        style: AppTheme.bodyMd,
                      ),
                    )
                  : SingleChildScrollView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildSummaryAndQrCard(pkg),
                          const SizedBox(height: 14),
                          PackageRouteJourneyCard(
                            package: pkg,
                            history: _history,
                          ),
                          const SizedBox(height: 14),
                          _buildLifecycleProgressCard(pkg),
                          const SizedBox(height: 14),
                          _buildTransitionControlsCard(pkg, role),
                          if (_canShowConfirmation(pkg, role)) ...[
                            const SizedBox(height: 14),
                            _buildDeliveryConfirmationCard(pkg),
                          ],
                          if (pkg.isConfirmed) ...[
                            const SizedBox(height: 14),
                            _buildDistributionCard(pkg, role),
                          ],
                          const SizedBox(height: 14),
                          _buildHistoryTimelineCard(),
                        ],
                      ),
                    ),
        ),
      ),
    );
  }

  bool _canShowConfirmation(ReliefPackage pkg, ReliefUserRole role) {
    if (pkg.isConfirmed) return false;
    if (role != ReliefUserRole.admin && role != ReliefUserRole.reliefCampManager) {
      return false;
    }
    return pkg.currentStatus == PackageStatus.pickedUp ||
        pkg.currentStatus == PackageStatus.inTransit ||
        pkg.currentStatus == PackageStatus.deliveryDelayed ||
        pkg.currentStatus == PackageStatus.reachedDestination;
  }

  Widget _buildSummaryAndQrCard(ReliefPackage pkg) {
    return LiquidGlass(
      borderRadius: AppTheme.radiusCard,
      padding: const EdgeInsets.all(18),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(pkg.trackingId, style: AppTheme.monoMd.copyWith(color: AppTheme.primary)),
                    const SizedBox(height: 4),
                    Text('${pkg.itemName} (${pkg.quantity} ${pkg.unit})', style: AppTheme.headlineMd),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: pkg.currentStatus.color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                  border: Border.all(color: pkg.currentStatus.color.withValues(alpha: 0.45)),
                ),
                child: Text(
                  pkg.currentStatus.label,
                  style: AppTheme.labelMd.copyWith(color: pkg.currentStatus.color),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(AppTheme.radiusDefault),
              border: Border.all(color: AppTheme.borderSubtle),
            ),
            child: QrImageView(
              data: pkg.qrScanPayload,
              version: QrVersions.auto,
              size: 136,
              eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: AppTheme.onSurface),
              dataModuleStyle:
                  const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: AppTheme.onSurface),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: LiquidGlass(
                  borderRadius: AppTheme.radiusPill,
                  tintColor: AppTheme.primaryContainer,
                  borderColor: AppTheme.primary.withValues(alpha: 0.35),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  onTap: () => _openFullScreenQr(pkg),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.fullscreen_rounded, size: 16, color: AppTheme.primary),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'Full-Screen QR',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.labelMd.copyWith(color: AppTheme.onPrimaryContainer),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: LiquidGlass(
                  borderRadius: AppTheme.radiusPill,
                  tintColor: AppTheme.mintContainer,
                  borderColor: AppTheme.mint.withValues(alpha: 0.4),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  onTap: _savingQr ? null : () => _saveQrImage(pkg),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        _savingQr ? Icons.hourglass_top_rounded : Icons.download_rounded,
                        size: 16,
                        color: AppTheme.mint,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          _savingQr ? 'Saving PNG...' : 'Save QR PNG',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.labelMd.copyWith(color: AppTheme.onMintContainer),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _metaTile('PRIORITY', pkg.priority.label)),
              const SizedBox(width: 8),
              Expanded(child: _metaTile('VOLUNTEER', pkg.assignedVolunteer)),
            ],
          ),
          if (pkg.linkedBeaconId != null && pkg.linkedBeaconId!.isNotEmpty) ...[
            const SizedBox(height: 8),
            _metaTile(
              'LINKED SOS REQUEST',
              'SOS #${pkg.linkedBeaconId!.length > 8 ? pkg.linkedBeaconId!.substring(0, 8) : pkg.linkedBeaconId}',
            ),
          ],
        ],
      ),
    );
  }

  Widget _metaTile(String label, String value) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.surfaceCardAlt,
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        border: Border.all(color: AppTheme.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppTheme.microLabel),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.labelMd,
          ),
        ],
      ),
    );
  }

  Widget _buildLifecycleProgressCard(ReliefPackage pkg) {
    final activeIdx = PackageLifecycle.primarySteps.indexOf(pkg.currentStatus);
    return LiquidGlass(
      borderRadius: AppTheme.radiusCard,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('DELIVERY LIFECYCLE', style: AppTheme.microLabel),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: List.generate(PackageLifecycle.primarySteps.length, (i) {
              final step = PackageLifecycle.primarySteps[i];
              final done = activeIdx >= i;
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: done ? AppTheme.mintContainer : AppTheme.surfaceCardAlt,
                  borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                  border: Border.all(
                    color: done ? AppTheme.mint : AppTheme.borderSubtle,
                  ),
                ),
                child: Text(
                  '${i + 1}. ${step.label}',
                  style: AppTheme.microLabel.copyWith(
                    color: done ? AppTheme.onMintContainer : AppTheme.onSurfaceMuted,
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }

  Widget _buildTransitionControlsCard(ReliefPackage pkg, ReliefUserRole role) {
    final allowed = PackageLifecycle.allowedManualTransitions(
      current: pkg.currentStatus,
      role: role,
      hasConfirmation: pkg.isConfirmed,
    );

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
                  'UPDATE STATUS',
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.microLabel,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                role.label,
                style: AppTheme.monoSm.copyWith(color: AppTheme.primary),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (allowed.isEmpty)
            Text(
              'No manual status transitions available for "${role.label}" from "${pkg.currentStatus.label}".',
              style: AppTheme.bodySm,
            )
          else ...[
            TextField(
              controller: _notesController,
              style: AppTheme.bodyMd,
              decoration: const InputDecoration(
                hintText: 'Checkpoint note or delay/damage remark...',
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: LiquidGlass(
                    borderRadius: AppTheme.radiusPill,
                    tintColor: AppTheme.primaryContainer,
                    borderColor: AppTheme.primary.withValues(alpha: 0.4),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    onTap: _acquiringGps ? null : _captureSatelliteGps,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (_acquiringGps)
                          const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppTheme.primary,
                            ),
                          )
                        else
                          const Icon(
                            Icons.gps_fixed_rounded,
                            size: 16,
                            color: AppTheme.primary,
                          ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            _acquiringGps
                                ? 'Acquiring GPS...'
                                : 'Capture Satellite GPS',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.labelMd.copyWith(
                              color: AppTheme.onPrimaryContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                LiquidGlass(
                  borderRadius: AppTheme.radiusPill,
                  tintColor: _autoCaptureGps
                      ? AppTheme.mintContainer
                      : AppTheme.surfaceCardAlt,
                  borderColor: _autoCaptureGps
                      ? AppTheme.mint
                      : AppTheme.borderSubtle,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _autoCaptureGps = !_autoCaptureGps);
                  },
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.satellite_alt_rounded,
                        size: 14,
                        color: _autoCaptureGps
                            ? AppTheme.onMintContainer
                            : AppTheme.onSurfaceMuted,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        'Auto-GPS',
                        style: AppTheme.labelMd.copyWith(
                          color: _autoCaptureGps
                              ? AppTheme.onMintContainer
                              : AppTheme.onSurfaceMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (_lastCapturedFix != null) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: AppTheme.mintContainer,
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                  border: Border.all(
                    color: AppTheme.mint.withValues(alpha: 0.4),
                  ),
                ),
                child: Text(
                  '${_lastCapturedFix!.providerLabel} • ${_lastCapturedFix!.latitude.toStringAsFixed(5)}, ${_lastCapturedFix!.longitude.toStringAsFixed(5)}'
                  '${_lastCapturedFix!.accuracyMeters > 0 ? ' (±${_lastCapturedFix!.accuracyMeters.round()}m)' : ''} • Works Offline',
                  style: AppTheme.monoSm.copyWith(
                    color: AppTheme.onMintContainer,
                  ),
                ),
              ),
            ],
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                ),
                onPressed: () =>
                    setState(() => _showManualCoords = !_showManualCoords),
                icon: Icon(
                  _showManualCoords
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.edit_location_alt_outlined,
                  size: 15,
                  color: AppTheme.onSurfaceMuted,
                ),
                label: Text(
                  _showManualCoords ? 'Hide manual coords' : 'Enter manual coords',
                  style: AppTheme.bodySm.copyWith(color: AppTheme.onSurfaceMuted),
                ),
              ),
            ),
            if (_showManualCoords) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _latController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      style: AppTheme.bodySm,
                      decoration: const InputDecoration(hintText: 'Latitude'),
                      onChanged: (_) => _manualCoordsEdited = true,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _lngController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      style: AppTheme.bodySm,
                      decoration: const InputDecoration(hintText: 'Longitude'),
                      onChanged: (_) => _manualCoordsEdited = true,
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: allowed.map((status) {
                return LiquidGlass(
                  borderRadius: AppTheme.radiusPill,
                  tintColor: status.color.withValues(alpha: 0.12),
                  borderColor: status.color.withValues(alpha: 0.45),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    _transitionTo(status);
                  },
                  child: Text(
                    status.label,
                    style: AppTheme.labelMd.copyWith(color: status.color),
                  ),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDeliveryConfirmationCard(ReliefPackage pkg) {
    return LiquidGlass(
      borderRadius: AppTheme.radiusCard,
      tintColor: AppTheme.mintContainer,
      borderColor: AppTheme.mint.withValues(alpha: 0.5),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'CAMP DELIVERY CONFIRMATION (DISPATCHED: ${pkg.quantity} ${pkg.unit})',
            style: AppTheme.microLabel.copyWith(color: AppTheme.mint),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _receivedController,
                  keyboardType: TextInputType.number,
                  style: AppTheme.bodyMd,
                  decoration: const InputDecoration(labelText: 'Received'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _damagedController,
                  keyboardType: TextInputType.number,
                  style: AppTheme.bodyMd,
                  decoration: const InputDecoration(labelText: 'Damaged'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _missingController,
                  keyboardType: TextInputType.number,
                  style: AppTheme.bodyMd,
                  decoration: const InputDecoration(labelText: 'Missing'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _confirmRemarksController,
            style: AppTheme.bodyMd,
            decoration: const InputDecoration(hintText: 'Inspection remarks...'),
          ),
          const SizedBox(height: 12),
          LiquidGlass(
            borderRadius: AppTheme.radiusPill,
            tintColor: AppTheme.mint,
            onTap: _confirmDelivery,
            child: SizedBox(
              width: double.infinity,
              height: 44,
              child: Center(
                child: Text(
                  'Confirm Receipt',
                  style: AppTheme.labelLg.copyWith(color: AppTheme.onMint),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDistributionCard(ReliefPackage pkg, ReliefUserRole role) {
    final canDistribute = (role == ReliefUserRole.admin ||
            role == ReliefUserRole.reliefCampManager) &&
        pkg.remainingStock > 0;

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
                  'CAMP DISTRIBUTION',
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.microLabel,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Remaining: ${pkg.remainingStock} / ${pkg.receivedQuantity} ${pkg.unit}',
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.monoSm.copyWith(color: AppTheme.mint),
                ),
              ),
            ],
          ),
          if (pkg.damagedQuantity > 0 || pkg.missingQuantity > 0) ...[
            const SizedBox(height: 6),
            Text(
              'Discrepancy recorded: ${pkg.damagedQuantity} damaged, ${pkg.missingQuantity} missing',
              style: AppTheme.bodySm.copyWith(color: AppTheme.amber),
            ),
          ],
          if (canDistribute) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _distQtyController,
                    keyboardType: TextInputType.number,
                    style: AppTheme.bodyMd,
                    decoration: const InputDecoration(labelText: 'Qty Distributed'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _beneficiariesController,
                    keyboardType: TextInputType.number,
                    style: AppTheme.bodyMd,
                    decoration: const InputDecoration(labelText: 'Beneficiaries'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _distRemarksController,
              style: AppTheme.bodyMd,
              decoration: const InputDecoration(hintText: 'Camp sector / remarks...'),
            ),
            const SizedBox(height: 12),
            LiquidGlass(
              borderRadius: AppTheme.radiusPill,
              gradient: AppTheme.primaryGradient,
              onTap: _recordDistribution,
              child: SizedBox(
                width: double.infinity,
                height: 44,
                child: Center(
                  child: Text(
                    'Record Distribution',
                    style: AppTheme.labelLg.copyWith(color: AppTheme.onPrimary),
                  ),
                ),
              ),
            ),
          ],
          if (_distributions.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Divider(height: 1),
            const SizedBox(height: 10),
            ..._distributions.map(
              (d) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        '${d.quantityDistributed} ${pkg.unit} (${d.beneficiariesCount} ppl) — ${d.remarks.isEmpty ? d.campName : d.remarks}',
                        style: AppTheme.bodySm.copyWith(color: AppTheme.onSurface),
                      ),
                    ),
                    Text(
                      'Left: ${d.remainingStock}',
                      style: AppTheme.monoSm.copyWith(color: AppTheme.mint),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildHistoryTimelineCard() {
    return LiquidGlass(
      borderRadius: AppTheme.radiusCard,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('TRACKING TIMELINE', style: AppTheme.microLabel),
          const SizedBox(height: 12),
          if (_history.isEmpty)
            const Text('No tracking events yet.', style: AppTheme.bodySm)
          else
            ..._history.map(
              (h) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      margin: const EdgeInsets.only(top: 5),
                      decoration: const BoxDecoration(
                        color: AppTheme.primary,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  h.newStatus,
                                  style: AppTheme.titleSm,
                                ),
                              ),
                              Text(
                                _formatTime(h.timestamp),
                                style: AppTheme.monoSm,
                              ),
                            ],
                          ),
                          Text(
                            '${h.updatedBy} (${h.updatedRole})',
                            style: AppTheme.bodySm,
                          ),
                          if (h.notes.isNotEmpty)
                            Text(
                              h.notes,
                              style: AppTheme.bodySm.copyWith(color: AppTheme.onSurface),
                            ),
                          if (h.latitude != null && h.longitude != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: Text(
                                'GPS: ${h.latitude!.toStringAsFixed(5)}, ${h.longitude!.toStringAsFixed(5)}',
                                style: AppTheme.monoSm.copyWith(color: AppTheme.infoBlue),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _formatTime(int ts) {
    final dt = DateTime.fromMillisecondsSinceEpoch(ts);
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '${dt.month}/${dt.day} $h:$m';
  }
}
