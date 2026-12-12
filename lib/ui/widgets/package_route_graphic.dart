import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../protocol/models/relief_package.dart';
import '../theme/app_theme.dart';
import 'mesh_ui_components.dart';

/// Compact horizontal arrow-based route graphic for package list & chat cards:
/// `[Origin Warehouse] ──► [Current Stop / Pin] ──► [Destination Camp]`.
class PackageRouteStrip extends StatelessWidget {
  final ReliefPackage package;
  final bool dense;

  const PackageRouteStrip({
    super.key,
    required this.package,
    this.dense = false,
  });

  double _progressFraction(PackageStatus status) {
    switch (status) {
      case PackageStatus.registered:
        return 0.12;
      case PackageStatus.readyForPickup:
        return 0.28;
      case PackageStatus.pickedUp:
        return 0.45;
      case PackageStatus.inTransit:
        return 0.65;
      case PackageStatus.deliveryDelayed:
      case PackageStatus.damaged:
      case PackageStatus.missing:
      case PackageStatus.deliveryFailed:
      case PackageStatus.returnedToWarehouse:
        return 0.55;
      case PackageStatus.reachedDestination:
        return 0.85;
      case PackageStatus.delivered:
      case PackageStatus.distributionCompleted:
        return 1.0;
    }
  }

  String _midStopBadge(PackageStatus status) {
    switch (status) {
      case PackageStatus.registered:
      case PackageStatus.readyForPickup:
        return 'At Origin';
      case PackageStatus.pickedUp:
        return 'Picked Up';
      case PackageStatus.inTransit:
        return 'En Route';
      case PackageStatus.deliveryDelayed:
        return 'Delayed';
      case PackageStatus.damaged:
      case PackageStatus.missing:
      case PackageStatus.deliveryFailed:
        return 'Alert';
      case PackageStatus.returnedToWarehouse:
        return 'Returned';
      case PackageStatus.reachedDestination:
        return 'Arrived';
      case PackageStatus.delivered:
      case PackageStatus.distributionCompleted:
        return 'At Camp';
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = package.currentStatus;
    final accent = status.color;
    final hasGps = package.latestLat != null && package.latestLng != null;
    final progress = _progressFraction(status);
    final arrived = status == PackageStatus.reachedDestination ||
        status == PackageStatus.delivered ||
        status == PackageStatus.distributionCompleted;

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: dense ? 10 : 12,
        vertical: dense ? 8 : 10,
      ),
      decoration: BoxDecoration(
        color: AppTheme.surfaceCardAlt,
        borderRadius: BorderRadius.circular(AppTheme.radiusDefault),
        border: Border.all(color: AppTheme.borderSubtle),
      ),
      child: Row(
        children: [
          _EndpointTag(
            icon: Icons.warehouse_rounded,
            caption: 'FROM',
            name: package.sourceWarehouse,
            color: AppTheme.primary,
            filled: true,
          ),
          Expanded(
            flex: 3,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.12),
                      borderRadius:
                          BorderRadius.circular(AppTheme.radiusPill),
                      border: Border.all(
                        color: accent.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          hasGps
                              ? Icons.gps_fixed_rounded
                              : (arrived
                                  ? Icons.check_circle_rounded
                                  : Icons.local_shipping_rounded),
                          size: 11,
                          color: accent,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            _midStopBadge(status),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.microLabel.copyWith(
                              color: accent,
                              fontSize: 9.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 4),
                  RepaintBoundary(
                    child: SizedBox(
                      height: 12,
                      width: double.infinity,
                      child: CustomPaint(
                        painter: _HorizontalRouteArrowPainter(
                          activeColor: accent,
                          trackColor: AppTheme.borderStrong,
                          progress: progress,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          _EndpointTag(
            icon: arrived ? Icons.where_to_vote_rounded : Icons.flag_rounded,
            caption: 'TO',
            name: package.destinationCamp,
            color: arrived ? AppTheme.mint : AppTheme.secondary,
            filled: arrived,
            alignEnd: true,
          ),
        ],
      ),
    );
  }
}

class _EndpointTag extends StatelessWidget {
  final IconData icon;
  final String caption;
  final String name;
  final Color color;
  final bool filled;
  final bool alignEnd;

  const _EndpointTag({
    required this.icon,
    required this.caption,
    required this.name,
    required this.color,
    this.filled = false,
    this.alignEnd = false,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      flex: 3,
      child: Row(
        mainAxisAlignment:
            alignEnd ? MainAxisAlignment.end : MainAxisAlignment.start,
        children: [
          if (!alignEnd) ...[
            _nodeCircle(),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Column(
              crossAxisAlignment:
                  alignEnd ? CrossAxisAlignment.end : CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  caption,
                  style: AppTheme.microLabel.copyWith(
                    color: AppTheme.onSurfaceMuted,
                    fontSize: 9,
                  ),
                ),
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.labelMd.copyWith(
                    fontSize: 12,
                    color: AppTheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
          if (alignEnd) ...[
            const SizedBox(width: 6),
            _nodeCircle(),
          ],
        ],
      ),
    );
  }

  Widget _nodeCircle() {
    return Container(
      width: 26,
      height: 26,
      decoration: BoxDecoration(
        color: filled ? color.withValues(alpha: 0.14) : AppTheme.surfaceCard,
        shape: BoxShape.circle,
        border: Border.all(
          color: filled ? color : AppTheme.borderStrong,
          width: 1.4,
        ),
      ),
      child: Icon(icon, size: 13, color: color),
    );
  }
}

class _GpsWaypoint {
  final double lat;
  final double lng;
  final String label;
  final bool isLatest;

  const _GpsWaypoint({
    required this.lat,
    required this.lng,
    required this.label,
    required this.isLatest,
  });
}

enum _StopState { completed, active, upcoming, warning }

class _RouteStopNode {
  final String title;
  final String subtitle;
  final String? gpsText;
  final String? tag;
  final IconData icon;
  final _StopState state;

  const _RouteStopNode({
    required this.title,
    required this.subtitle,
    this.gpsText,
    this.tag,
    required this.icon,
    required this.state,
  });
}

/// Full visual Origin -> Intermediate Stops -> Destination route map card for
/// [PackageDetailScreen], including an offline Haversine GPS coordinate canvas.
class PackageRouteJourneyCard extends StatelessWidget {
  final ReliefPackage package;
  final List<PackageTrackingEvent> history;

  const PackageRouteJourneyCard({
    super.key,
    required this.package,
    required this.history,
  });

  /// Great-circle Haversine distance in kilometers (0 external tile/API dependency).
  static double haversineKm(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    const earthRadiusKm = 6371.0;
    final dLat = _degToRad(lat2 - lat1);
    final dLng = _degToRad(lng2 - lng1);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_degToRad(lat1)) *
            math.cos(_degToRad(lat2)) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return earthRadiusKm * c;
  }

  static double _degToRad(double deg) => deg * (math.pi / 180.0);

  static String formatDistance(double km) {
    if (km < 1.0) {
      return '${(km * 1000).round()} m';
    }
    return '${km.toStringAsFixed(km < 10 ? 2 : 1)} km';
  }

  List<_GpsWaypoint> _extractGpsWaypoints() {
    final ordered = [...history]..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    final raw = <_GpsWaypoint>[];

    for (final ev in ordered) {
      if (ev.latitude == null || ev.longitude == null) continue;
      final lat = ev.latitude!;
      final lng = ev.longitude!;
      final sameAsLast = raw.isNotEmpty &&
          (raw.last.lat - lat).abs() < 0.00001 &&
          (raw.last.lng - lng).abs() < 0.00001;
      if (sameAsLast) continue;
      raw.add(
        _GpsWaypoint(
          lat: lat,
          lng: lng,
          label: ev.notes.isNotEmpty ? ev.notes : ev.newStatus,
          isLatest: false,
        ),
      );
    }

    if (package.latestLat != null && package.latestLng != null) {
      final lat = package.latestLat!;
      final lng = package.latestLng!;
      final sameAsLast = raw.isNotEmpty &&
          (raw.last.lat - lat).abs() < 0.00001 &&
          (raw.last.lng - lng).abs() < 0.00001;
      if (!sameAsLast) {
        raw.add(
          _GpsWaypoint(
            lat: lat,
            lng: lng,
            label: package.currentStatus.label,
            isLatest: true,
          ),
        );
      }
    }

    if (raw.isEmpty) return const [];
    return [
      for (var i = 0; i < raw.length; i++)
        _GpsWaypoint(
          lat: raw[i].lat,
          lng: raw[i].lng,
          label: raw[i].label,
          isLatest: i == raw.length - 1,
        ),
    ];
  }

  double _totalTrackedKm(List<_GpsWaypoint> waypoints) {
    var total = 0.0;
    for (var i = 1; i < waypoints.length; i++) {
      total += haversineKm(
        waypoints[i - 1].lat,
        waypoints[i - 1].lng,
        waypoints[i].lat,
        waypoints[i].lng,
      );
    }
    return total;
  }

  @override
  Widget build(BuildContext context) {
    final stops = _buildRouteStops();
    final intermediateCount =
        history.where((e) => _isIntermediate(e.newStatus)).length;
    final gpsWaypoints = _extractGpsWaypoints();
    final trackedKm = _totalTrackedKm(gpsWaypoints);

    return LiquidGlass(
      borderRadius: AppTheme.radiusCard,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.route_rounded,
                size: 16,
                color: AppTheme.primary,
              ),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  'ROUTE JOURNEY & STOPS',
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.microLabel,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: package.currentStatus.color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                  border: Border.all(
                    color: package.currentStatus.color.withValues(alpha: 0.4),
                  ),
                ),
                child: Text(
                  intermediateCount == 0
                      ? 'Direct Route'
                      : '$intermediateCount Stop${intermediateCount == 1 ? '' : 's'} In Between',
                  style: AppTheme.microLabel.copyWith(
                    color: package.currentStatus.color,
                    fontSize: 9.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          PackageRouteStrip(package: package),
          const SizedBox(height: 12),
          _buildOfflineSpatialPlot(gpsWaypoints, trackedKm),
          const SizedBox(height: 14),
          ...List.generate(stops.length, (i) {
            final stop = stops[i];
            final hasNext = i < stops.length - 1;
            return _buildStopRow(stop, hasNext: hasNext);
          }),
        ],
      ),
    );
  }

  Widget _buildOfflineSpatialPlot(
    List<_GpsWaypoint> waypoints,
    double totalKm,
  ) {
    final distanceBadge = waypoints.length >= 2
        ? '${formatDistance(totalKm)} tracked • ${waypoints.length} GPS pins'
        : (waypoints.length == 1 ? '1 GPS pin' : 'Awaiting GPS');

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppTheme.surfaceCardAlt,
        borderRadius: BorderRadius.circular(AppTheme.radiusDefault),
        border: Border.all(color: AppTheme.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.satellite_alt_rounded,
                      size: 14,
                      color: AppTheme.infoBlue,
                    ),
                    SizedBox(width: 5),
                    Text(
                      'OFFLINE GPS SPATIAL PLOT',
                      style: AppTheme.microLabel,
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryContainer,
                    borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                  ),
                  child: Text(
                    distanceBadge,
                    style: AppTheme.monoSm.copyWith(
                      color: AppTheme.infoBlue,
                      fontSize: 10,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (waypoints.isNotEmpty) ...[
            const SizedBox(height: 8),
            RepaintBoundary(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                child: Container(
                  height: 118,
                  width: double.infinity,
                  color: AppTheme.surfaceCard,
                  child: CustomPaint(
                    painter: _OfflineGpsCanvasPainter(
                      waypoints: waypoints,
                      accentColor: package.currentStatus.color,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Latest Fix: ${waypoints.last.lat.toStringAsFixed(5)}, ${waypoints.last.lng.toStringAsFixed(5)} (${waypoints.last.label})',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTheme.monoSm.copyWith(color: AppTheme.onSurfaceMuted),
            ),
          ],
        ],
      ),
    );
  }

  static bool _isIntermediate(String statusLabel) {
    return statusLabel != PackageStatus.registered.label &&
        statusLabel != PackageStatus.reachedDestination.label &&
        statusLabel != PackageStatus.delivered.label &&
        statusLabel != PackageStatus.distributionCompleted.label;
  }

  List<_RouteStopNode> _buildRouteStops() {
    final ordered = [...history]..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    final registeredEv = ordered.cast<PackageTrackingEvent?>().firstWhere(
          (e) => e!.newStatus == PackageStatus.registered.label,
          orElse: () => null,
        );
    final arrivedEv = ordered.cast<PackageTrackingEvent?>().lastWhere(
          (e) =>
              e!.newStatus == PackageStatus.reachedDestination.label ||
              e.newStatus == PackageStatus.delivered.label ||
              e.newStatus == PackageStatus.distributionCompleted.label,
          orElse: () => null,
        );

    final arrived = arrivedEv != null ||
        package.currentStatus == PackageStatus.reachedDestination ||
        package.currentStatus == PackageStatus.delivered ||
        package.currentStatus == PackageStatus.distributionCompleted;

    final stops = <_RouteStopNode>[
      _RouteStopNode(
        title: 'Origin • ${package.sourceWarehouse}',
        subtitle: registeredEv != null
            ? 'Packed by ${registeredEv.updatedBy} • ${_formatTime(registeredEv.timestamp)}'
            : 'Registered • ${_formatTime(package.registeredAt)}',
        gpsText: _gpsLabel(registeredEv?.latitude, registeredEv?.longitude),
        tag: 'START',
        icon: Icons.warehouse_rounded,
        state: package.currentStatus == PackageStatus.registered
            ? _StopState.active
            : _StopState.completed,
      ),
    ];

    final middleEvents =
        ordered.where((e) => _isIntermediate(e.newStatus)).toList();

    if (middleEvents.isEmpty && !arrived) {
      stops.add(
        _RouteStopNode(
          title: 'Stops in Between • Pickup & Transit',
          subtitle: package.assignedVolunteer == 'Unassigned'
              ? 'Next: Volunteer picks up package & logs route stops'
              : 'Assigned Courier: ${package.assignedVolunteer}',
          tag: 'NEXT STOP',
          icon: Icons.local_shipping_rounded,
          state: _StopState.upcoming,
        ),
      );
    } else {
      for (var i = 0; i < middleEvents.length; i++) {
        final ev = middleEvents[i];
        final st = PackageStatus.fromString(ev.newStatus);
        final isLastMiddle = i == middleEvents.length - 1;
        final isCurrent = isLastMiddle && !arrived;

        final title = ev.notes.isNotEmpty
            ? 'Stop ${i + 1}: ${ev.notes}'
            : 'Stop ${i + 1}: ${ev.newStatus}';
        final subtitleParts = <String>[
          if (ev.notes.isNotEmpty) ev.newStatus,
          ev.updatedBy,
          _formatTime(ev.timestamp),
        ];

        stops.add(
          _RouteStopNode(
            title: title,
            subtitle: subtitleParts.join(' • '),
            gpsText: _gpsLabel(ev.latitude, ev.longitude),
            tag: isCurrent
                ? (st.isException ? 'ALERT' : 'CURRENT')
                : 'STOP ${i + 1}',
            icon: _iconForStatus(st),
            state: st.isException
                ? _StopState.warning
                : (isCurrent ? _StopState.active : _StopState.completed),
          ),
        );
      }

      if (!arrived && !package.currentStatus.isException) {
        final lastStatus = package.currentStatus;
        if (lastStatus == PackageStatus.readyForPickup ||
            lastStatus == PackageStatus.pickedUp) {
          stops.add(
            _RouteStopNode(
              title: 'In Transit Checkpoints',
              subtitle: package.assignedVolunteer == 'Unassigned'
                  ? 'Courier stops on the way to ${package.destinationCamp}'
                  : 'Courier ${package.assignedVolunteer} heading to camp',
              tag: 'EN ROUTE',
              icon: Icons.local_shipping_rounded,
              state: _StopState.upcoming,
            ),
          );
        }
      }
    }

    stops.add(
      _RouteStopNode(
        title: 'Destination • ${package.destinationCamp}',
        subtitle: arrivedEv != null
            ? '${arrivedEv.newStatus} • ${arrivedEv.updatedBy} • ${_formatTime(arrivedEv.timestamp)}'
            : 'Target Relief Camp',
        gpsText: _gpsLabel(arrivedEv?.latitude, arrivedEv?.longitude),
        tag: arrived ? 'ARRIVED' : 'END',
        icon: arrived ? Icons.where_to_vote_rounded : Icons.flag_rounded,
        state: package.currentStatus == PackageStatus.delivered ||
                package.currentStatus == PackageStatus.distributionCompleted
            ? _StopState.completed
            : (package.currentStatus == PackageStatus.reachedDestination
                ? _StopState.active
                : _StopState.upcoming),
      ),
    );

    return stops;
  }

  Widget _buildStopRow(_RouteStopNode stop, {required bool hasNext}) {
    final Color color;
    switch (stop.state) {
      case _StopState.completed:
        color = AppTheme.mint;
      case _StopState.active:
        color = AppTheme.primary;
      case _StopState.warning:
        color = AppTheme.sosRed;
      case _StopState.upcoming:
        color = AppTheme.onSurfaceMuted;
    }
    final isUpcoming = stop.state == _StopState.upcoming;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 30,
          child: Column(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: isUpcoming
                      ? AppTheme.surfaceCardAlt
                      : color.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: isUpcoming ? AppTheme.borderStrong : color,
                    width: stop.state == _StopState.active ? 2 : 1.4,
                  ),
                ),
                child: Icon(stop.icon, size: 14, color: color),
              ),
              if (hasNext)
                RepaintBoundary(
                  child: SizedBox(
                    width: 14,
                    height: 30,
                    child: CustomPaint(
                      painter: _VerticalArrowConnectorPainter(
                        color: isUpcoming ? AppTheme.borderStrong : color,
                        dashed: isUpcoming,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(bottom: hasNext ? 10 : 0),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: stop.state == _StopState.active
                    ? AppTheme.primaryContainer.withValues(alpha: 0.65)
                    : (stop.state == _StopState.warning
                        ? AppTheme.sosContainer.withValues(alpha: 0.65)
                        : AppTheme.surfaceCardAlt.withValues(
                            alpha: isUpcoming ? 0.55 : 1.0,
                          )),
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                border: Border.all(
                  color: stop.state == _StopState.active
                      ? AppTheme.primary.withValues(alpha: 0.4)
                      : (stop.state == _StopState.warning
                          ? AppTheme.sosRed.withValues(alpha: 0.4)
                          : AppTheme.borderSubtle),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          stop.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.labelMd.copyWith(
                            color: isUpcoming
                                ? AppTheme.onSurfaceMuted
                                : AppTheme.onSurface,
                          ),
                        ),
                      ),
                      if (stop.tag != null) ...[
                        const SizedBox(width: 6),
                        Text(
                          stop.tag!,
                          style: AppTheme.microLabel.copyWith(
                            color: color,
                            fontSize: 9.5,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    stop.subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.bodySm.copyWith(
                      color: AppTheme.onSurfaceMuted,
                    ),
                  ),
                  if (stop.gpsText != null) ...[
                    const SizedBox(height: 3),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.location_on_rounded,
                          size: 12,
                          color: AppTheme.infoBlue,
                        ),
                        const SizedBox(width: 3),
                        Flexible(
                          child: Text(
                            stop.gpsText!,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.monoSm.copyWith(
                              color: AppTheme.infoBlue,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  static IconData _iconForStatus(PackageStatus status) {
    switch (status) {
      case PackageStatus.readyForPickup:
        return Icons.inventory_2_rounded;
      case PackageStatus.pickedUp:
        return Icons.handshake_rounded;
      case PackageStatus.inTransit:
        return Icons.local_shipping_rounded;
      case PackageStatus.deliveryDelayed:
        return Icons.schedule_rounded;
      case PackageStatus.damaged:
      case PackageStatus.missing:
      case PackageStatus.deliveryFailed:
        return Icons.warning_amber_rounded;
      case PackageStatus.returnedToWarehouse:
        return Icons.assignment_return_rounded;
      case PackageStatus.registered:
        return Icons.warehouse_rounded;
      case PackageStatus.reachedDestination:
      case PackageStatus.delivered:
      case PackageStatus.distributionCompleted:
        return Icons.where_to_vote_rounded;
    }
  }

  static String? _gpsLabel(double? lat, double? lng) {
    if (lat == null || lng == null) return null;
    return 'Pin: ${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}';
  }

  static String _formatTime(int ts) {
    final dt = DateTime.fromMillisecondsSinceEpoch(ts);
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '${dt.month}/${dt.day} $h:$m';
  }
}

class _OfflineGpsCanvasPainter extends CustomPainter {
  final List<_GpsWaypoint> waypoints;
  final Color accentColor;

  const _OfflineGpsCanvasPainter({
    required this.waypoints,
    required this.accentColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Crisp coordinate background grid (zero external tile dependencies)
    final gridPaint = Paint()
      ..color = AppTheme.borderSubtle.withValues(alpha: 0.7)
      ..strokeWidth = 0.8;
    const cols = 6;
    const rows = 4;
    for (var i = 1; i < cols; i++) {
      final x = size.width * (i / cols);
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (var j = 1; j < rows; j++) {
      final y = size.height * (j / rows);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    // North compass indicator top-right
    final compassPainter = TextPainter(
      text: const TextSpan(
        text: 'N ▲',
        style: TextStyle(
          color: AppTheme.onSurfaceMuted,
          fontSize: 9,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    compassPainter.paint(
      canvas,
      Offset(size.width - compassPainter.width - 8, 6),
    );

    // Project real lat/lng points proportionally inside canvas bounds
    var minLat = waypoints.first.lat;
    var maxLat = waypoints.first.lat;
    var minLng = waypoints.first.lng;
    var maxLng = waypoints.first.lng;
    for (final w in waypoints) {
      if (w.lat < minLat) minLat = w.lat;
      if (w.lat > maxLat) maxLat = w.lat;
      if (w.lng < minLng) minLng = w.lng;
      if (w.lng > maxLng) maxLng = w.lng;
    }

    final padX = 28.0;
    final padY = 24.0;
    final usableW = math.max(1.0, size.width - padX * 2);
    final usableH = math.max(1.0, size.height - padY * 2);
    final spanLng = maxLng - minLng;
    final spanLat = maxLat - minLat;

    final pts = <Offset>[];
    for (final w in waypoints) {
      final nx = spanLng < 1e-6 ? 0.5 : (w.lng - minLng) / spanLng;
      final ny = spanLat < 1e-6 ? 0.5 : 1.0 - ((w.lat - minLat) / spanLat);
      pts.add(Offset(padX + nx * usableW, padY + ny * usableH));
    }

    // Connect sequential GPS pins with arrow vectors + distance leg tags
    final legPaint = Paint()
      ..color = AppTheme.primary
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;

    for (var i = 1; i < pts.length; i++) {
      final p1 = pts[i - 1];
      final p2 = pts[i];
      canvas.drawLine(p1, p2, legPaint);

      final dx = p2.dx - p1.dx;
      final dy = p2.dy - p1.dy;
      final distPx = math.sqrt(dx * dx + dy * dy);
      if (distPx > 14) {
        final angle = math.atan2(dy, dx);
        final tip = Offset(
          p2.dx - math.cos(angle) * 9,
          p2.dy - math.sin(angle) * 9,
        );
        final arrowPath = Path()
          ..moveTo(tip.dx, tip.dy)
          ..lineTo(
            tip.dx - 7 * math.cos(angle - 0.5),
            tip.dy - 7 * math.sin(angle - 0.5),
          )
          ..lineTo(
            tip.dx - 7 * math.cos(angle + 0.5),
            tip.dy - 7 * math.sin(angle + 0.5),
          )
          ..close();
        canvas.drawPath(arrowPath, Paint()..color = AppTheme.primary);

        if (distPx > 46) {
          final legKm = PackageRouteJourneyCard.haversineKm(
            waypoints[i - 1].lat,
            waypoints[i - 1].lng,
            waypoints[i].lat,
            waypoints[i].lng,
          );
          final mid = Offset((p1.dx + p2.dx) / 2, (p1.dy + p2.dy) / 2);
          final labelTp = TextPainter(
            text: TextSpan(
              text: PackageRouteJourneyCard.formatDistance(legKm),
              style: const TextStyle(
                color: AppTheme.infoBlue,
                fontSize: 9,
                fontWeight: FontWeight.w700,
                backgroundColor: AppTheme.surfaceCard,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          labelTp.paint(
            canvas,
            Offset(mid.dx - labelTp.width / 2, mid.dy - labelTp.height - 2),
          );
        }
      }
    }

    // Draw numbered waypoint pins & pulsing halo on latest coordinate
    for (var i = 0; i < pts.length; i++) {
      final c = pts[i];
      final wp = waypoints[i];
      if (wp.isLatest) {
        canvas.drawCircle(
          c,
          13,
          Paint()..color = accentColor.withValues(alpha: 0.18),
        );
      }
      final fillColor = wp.isLatest ? accentColor : AppTheme.mint;
      canvas.drawCircle(c, 8, Paint()..color = AppTheme.surfaceCard);
      canvas.drawCircle(c, 6.5, Paint()..color = fillColor);

      final idxPainter = TextPainter(
        text: TextSpan(
          text: '${i + 1}',
          style: const TextStyle(
            color: AppTheme.onPrimary,
            fontSize: 8.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      idxPainter.paint(
        canvas,
        Offset(c.dx - idxPainter.width / 2, c.dy - idxPainter.height / 2),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _OfflineGpsCanvasPainter oldDelegate) {
    return oldDelegate.waypoints.length != waypoints.length ||
        oldDelegate.accentColor != accentColor;
  }
}

class _HorizontalRouteArrowPainter extends CustomPainter {
  final Color activeColor;
  final Color trackColor;
  final double progress;

  const _HorizontalRouteArrowPainter({
    required this.activeColor,
    required this.trackColor,
    required this.progress,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final midY = size.height / 2;
    const arrowWidth = 6.0;
    final lineEndX = (size.width - arrowWidth).clamp(0.0, size.width);

    final dashedPaint = Paint()
      ..color = trackColor
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;

    const dashWidth = 4.0;
    const dashGap = 3.5;
    double x = 0;
    while (x < lineEndX) {
      final segEnd = (x + dashWidth).clamp(0.0, lineEndX);
      canvas.drawLine(Offset(x, midY), Offset(segEnd, midY), dashedPaint);
      x += dashWidth + dashGap;
    }

    final activeEndX = (lineEndX * progress).clamp(0.0, lineEndX);
    if (activeEndX > 0) {
      final activePaint = Paint()
        ..color = activeColor
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(0, midY), Offset(activeEndX, midY), activePaint);
    }

    final arrowPaint = Paint()
      ..color = progress >= 0.85 ? activeColor : trackColor
      ..style = PaintingStyle.fill;
    final path = Path()
      ..moveTo(size.width, midY)
      ..lineTo(size.width - arrowWidth, midY - 4)
      ..lineTo(size.width - arrowWidth, midY + 4)
      ..close();
    canvas.drawPath(path, arrowPaint);
  }

  @override
  bool shouldRepaint(covariant _HorizontalRouteArrowPainter oldDelegate) {
    return oldDelegate.activeColor != activeColor ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.progress != progress;
  }
}

class _VerticalArrowConnectorPainter extends CustomPainter {
  final Color color;
  final bool dashed;

  const _VerticalArrowConnectorPainter({
    required this.color,
    required this.dashed,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final centerX = size.width / 2;
    const arrowHeight = 6.0;
    final lineEndY = (size.height - arrowHeight).clamp(0.0, size.height);

    final linePaint = Paint()
      ..color = color
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;

    if (dashed) {
      double y = 2;
      const dashLen = 3.5;
      const dashGap = 3.0;
      while (y < lineEndY) {
        final segEnd = (y + dashLen).clamp(0.0, lineEndY);
        canvas.drawLine(Offset(centerX, y), Offset(centerX, segEnd), linePaint);
        y += dashLen + dashGap;
      }
    } else {
      canvas.drawLine(Offset(centerX, 2), Offset(centerX, lineEndY), linePaint);
    }

    final arrowPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final path = Path()
      ..moveTo(centerX, size.height - 1)
      ..lineTo(centerX - 4, size.height - arrowHeight - 1)
      ..lineTo(centerX + 4, size.height - arrowHeight - 1)
      ..close();
    canvas.drawPath(path, arrowPaint);
  }

  @override
  bool shouldRepaint(covariant _VerticalArrowConnectorPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.dashed != dashed;
  }
}
