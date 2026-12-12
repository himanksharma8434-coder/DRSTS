import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../protocol/models/crisis_supply_payload.dart';
import '../../protocol/models/relief_package.dart';
import '../../services/mesh_service.dart';
import '../screens/chat_screen.dart';
import '../screens/package_detail_screen.dart';
import '../screens/register_package_screen.dart';
import '../theme/app_theme.dart';
import '../widgets/mesh_ui_components.dart';

class CrisisBeaconCard extends StatelessWidget {
  final CrisisSupplyPayload beacon;
  final MeshService meshService;
  final List<ReliefPackage> linkedPackages;
  final VoidCallback? onUpdated;
  final bool compact;

  const CrisisBeaconCard({
    super.key,
    required this.beacon,
    required this.meshService,
    this.linkedPackages = const [],
    this.onUpdated,
    this.compact = false,
  });

  bool get _canDispatch =>
      beacon.type == CrisisRequestType.request &&
      (meshService.activeReliefRole == ReliefUserRole.admin ||
          meshService.activeReliefRole == ReliefUserRole.warehouseManager);

  bool get isMyBeacon =>
      meshService.currentIdentity?.deviceId == beacon.senderId;

  @override
  Widget build(BuildContext context) {
    final isCritical = beacon.urgency == CrisisUrgency.critical;
    final isOffer = beacon.type == CrisisRequestType.offer;

    final Color? tintColor = isCritical
        ? AppTheme.sosContainer
        : (isOffer ? AppTheme.mintContainer : null);
    final Color? borderColor = isCritical
        ? AppTheme.sosRed.withValues(alpha: 0.55)
        : (isOffer ? AppTheme.mint.withValues(alpha: 0.45) : null);

    if (compact) {
      return _buildCompactCard(
        context,
        isCritical,
        isOffer,
        tintColor,
        borderColor,
      );
    }
    return _buildFullCard(
      context,
      isCritical,
      isOffer,
      tintColor,
      borderColor,
    );
  }

  Widget _buildCompactCard(
    BuildContext context,
    bool isCritical,
    bool isOffer,
    Color? tintColor,
    Color? borderColor,
  ) {
    final locParts = <String>[
      if (beacon.locationDescription.isNotEmpty) beacon.locationDescription,
      if (beacon.injuredCount > 0) '${beacon.injuredCount} injured',
    ];
    final metaLine = locParts.isNotEmpty
        ? locParts.join(' • ')
        : '${beacon.totalPeople} people';

    return LiquidGlass(
      borderRadius: AppTheme.radiusDefault,
      tintColor: tintColor,
      borderColor: borderColor,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildStatusPill(isCritical, isOffer),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  beacon.category.label,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.monoSm.copyWith(
                    color: isCritical
                        ? AppTheme.sosRed
                        : (isOffer ? AppTheme.mint : AppTheme.onSurfaceMuted),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(beacon.title, style: AppTheme.titleSm),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(
                Icons.location_on_rounded,
                size: 16,
                color: isOffer ? AppTheme.mint : AppTheme.sosRed,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  metaLine,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.bodySm,
                ),
              ),
            ],
          ),
          if (linkedPackages.isNotEmpty) ...[
            const SizedBox(height: 8),
            _buildLinkedPackagesStrip(context),
          ],
          if (!isMyBeacon || _canDispatch) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (_canDispatch) _buildDispatchButton(context, compactLabel: true),
                if (!isMyBeacon) _buildActionButton(context, isOffer),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFullCard(
    BuildContext context,
    bool isCritical,
    bool isOffer,
    Color? tintColor,
    Color? borderColor,
  ) {
    final headerColor = isOffer
        ? AppTheme.mint
        : (isCritical ? AppTheme.sosRed : beacon.category.themeColor);

    final peopleSummary = beacon.injuredCount > 0
        ? '${beacon.totalPeople} ppl · ${beacon.injuredCount} injured'
        : '${beacon.totalPeople} ppl (${beacon.adultsCount}A, ${beacon.childrenCount}C)';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: LiquidGlass(
        borderRadius: AppTheme.radiusCard,
        tintColor: tintColor,
        borderColor: borderColor,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    '${isOffer ? 'SUPPLY OFFER' : 'SUPPLY NEED'} • ${beacon.category.label}',
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.microLabel.copyWith(color: headerColor),
                  ),
                ),
                const SizedBox(width: 8),
                _buildStatusPill(isCritical, isOffer),
              ],
            ),
            const SizedBox(height: 10),
            Text(beacon.title, style: AppTheme.headlineMd),
            if (beacon.details.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(beacon.details, style: AppTheme.bodySm),
            ],
            if (beacon.neededItems.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: beacon.neededItems.map((item) {
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceCardAlt,
                      borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                      border: Border.all(color: AppTheme.borderSubtle),
                    ),
                    child: Text(item, style: AppTheme.labelMd),
                  );
                }).toList(),
              ),
            ],
            if (beacon.locationDescription.isNotEmpty ||
                beacon.totalPeople > 0) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: AppTheme.surfaceCardAlt,
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                  border: Border.all(color: AppTheme.borderSubtle),
                ),
                child: Row(
                  children: [
                    if (beacon.locationDescription.isNotEmpty) ...[
                      Icon(
                        Icons.location_on_rounded,
                        size: 16,
                        color: isOffer ? AppTheme.mint : AppTheme.sosRed,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          beacon.locationDescription,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.bodySm.copyWith(
                            color: AppTheme.onSurface,
                          ),
                        ),
                      ),
                    ] else
                      const Spacer(),
                    if (beacon.totalPeople > 0) ...[
                      const SizedBox(width: 8),
                      Text(
                        peopleSummary,
                        style: AppTheme.monoSm.copyWith(
                          color: beacon.injuredCount > 0
                              ? AppTheme.amber
                              : (isOffer
                                  ? AppTheme.mint
                                  : AppTheme.onSurfaceMuted),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            if (linkedPackages.isNotEmpty) ...[
              const SizedBox(height: 10),
              _buildLinkedPackagesStrip(context),
            ],
            const SizedBox(height: 12),
            const Divider(height: 1),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  Text(
                    '${beacon.contactName} · ${_formatTime(beacon.timestamp)}',
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.monoSm,
                  ),
                  if (!isMyBeacon || _canDispatch)
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        if (_canDispatch) _buildDispatchButton(context),
                        if (!isMyBeacon) _buildActionButton(context, isOffer),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusPill(bool isCritical, bool isOffer) {
    if (isCritical) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(
          gradient: AppTheme.sosGradient,
          borderRadius: BorderRadius.circular(AppTheme.radiusPill),
        ),
        child: Text(
          'SOS CRITICAL',
          style: AppTheme.microLabel.copyWith(color: AppTheme.onSosRed),
        ),
      );
    }
    if (isOffer) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(
          color: AppTheme.mintContainer,
          borderRadius: BorderRadius.circular(AppTheme.radiusPill),
          border: Border.all(color: AppTheme.mint.withValues(alpha: 0.45)),
        ),
        child: Text(
          'AVAILABLE',
          style: AppTheme.microLabel.copyWith(color: AppTheme.onMintContainer),
        ),
      );
    }
    final isUrgent = beacon.urgency == CrisisUrgency.urgent;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: isUrgent ? AppTheme.amberContainer : AppTheme.glassBase,
        borderRadius: BorderRadius.circular(AppTheme.radiusPill),
        border: Border.all(
          color: isUrgent
              ? AppTheme.amber.withValues(alpha: 0.45)
              : AppTheme.glassBorder,
        ),
      ),
      child: Text(
        isUrgent ? 'URGENT' : 'NORMAL',
        style: AppTheme.microLabel.copyWith(
          color: isUrgent ? AppTheme.amber : AppTheme.onSurfaceMuted,
        ),
      ),
    );
  }

  Widget _buildActionButton(BuildContext context, bool isOffer) {
    void openChat() {
      HapticFeedback.selectionClick();
      Navigator.of(context).push(
        AppTheme.smoothRoute(
          ChatScreen(
            meshService: meshService,
            conversationId: beacon.senderId,
            peerNickname: beacon.contactName,
          ),
        ),
      );
    }

    return LiquidGlass(
      borderRadius: AppTheme.radiusPill,
      tintColor: isOffer ? AppTheme.mintContainer : AppTheme.primary,
      borderColor: isOffer ? AppTheme.mint : AppTheme.primary,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      onTap: openChat,
      child: Text(
        isOffer ? 'Message Peer' : 'Offer Help',
        style: AppTheme.labelMd.copyWith(
          color: isOffer ? AppTheme.onMintContainer : AppTheme.onPrimary,
        ),
      ),
    );
  }

  Widget _buildDispatchButton(BuildContext context, {bool compactLabel = false}) {
    Future<void> openDispatch() async {
      HapticFeedback.selectionClick();
      final itemHint = beacon.neededItems.isNotEmpty
          ? beacon.neededItems.join(', ')
          : beacon.title;
      final campHint = beacon.locationDescription.isNotEmpty
          ? beacon.locationDescription
          : '${beacon.contactName} Shelter';
      final priorityHint = beacon.urgency == CrisisUrgency.critical
          ? PackagePriority.emergency
          : (beacon.urgency == CrisisUrgency.urgent
              ? PackagePriority.high
              : PackagePriority.normal);
      final instructionsHint =
          'SOS by ${beacon.contactName} (${beacon.totalPeople} ppl'
          '${beacon.injuredCount > 0 ? ', ${beacon.injuredCount} injured' : ''})'
          '${beacon.details.isNotEmpty ? ' — ${beacon.details}' : ''}';

      final created = await Navigator.of(context).push<ReliefPackage>(
        AppTheme.smoothRoute(
          RegisterPackageScreen(
            meshService: meshService,
            initialBeaconId: beacon.id,
            initialItemName: itemHint,
            initialCategory: beacon.category,
            initialDestinationCamp: campHint,
            initialPriority: priorityHint,
            initialInstructions: instructionsHint,
          ),
        ),
      );
      if (created != null) {
        onUpdated?.call();
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                '${created.trackingId} dispatched for SOS request & synced over mesh.',
              ),
            ),
          );
        }
      }
    }

    return LiquidGlass(
      borderRadius: AppTheme.radiusPill,
      tintColor: AppTheme.mintContainer,
      borderColor: AppTheme.mint,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      onTap: openDispatch,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.local_shipping_rounded,
            size: 14,
            color: AppTheme.onMintContainer,
          ),
          const SizedBox(width: 5),
          Text(
            compactLabel ? 'Dispatch' : 'Dispatch Package',
            style: AppTheme.labelMd.copyWith(color: AppTheme.onMintContainer),
          ),
        ],
      ),
    );
  }

  Widget _buildLinkedPackagesStrip(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: linkedPackages.map((pkg) {
        final color = pkg.currentStatus.color;
        return LiquidGlass(
          borderRadius: AppTheme.radiusPill,
          tintColor: color.withValues(alpha: 0.1),
          borderColor: color.withValues(alpha: 0.45),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          onTap: () {
            HapticFeedback.selectionClick();
            Navigator.of(context).push(
              AppTheme.smoothRoute(
                PackageDetailScreen(
                  meshService: meshService,
                  trackingId: pkg.trackingId,
                ),
              ),
            );
          },
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.inventory_2_rounded, size: 13, color: color),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  '${pkg.trackingId} • ${pkg.currentStatus.label}',
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.monoSm.copyWith(
                    color: color,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right_rounded, size: 14, color: color),
            ],
          ),
        );
      }).toList(),
    );
  }

  String _formatTime(int timestamp) {
    final dt = DateTime.fromMillisecondsSinceEpoch(timestamp);
    final hour = dt.hour.toString().padLeft(2, '0');
    final minute = dt.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }
}
