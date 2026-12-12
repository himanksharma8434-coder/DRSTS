import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../protocol/models/crisis_supply_payload.dart';
import '../../services/mesh_service.dart';
import '../theme/app_theme.dart';
import 'mesh_ui_components.dart';

class CrisisSupplyDialog extends StatefulWidget {
  final MeshService meshService;
  final CrisisRequestType initialType;
  final DisasterSupplyCategory? initialCategory;
  final CrisisUrgency? initialUrgency;

  const CrisisSupplyDialog({
    super.key,
    required this.meshService,
    this.initialType = CrisisRequestType.request,
    this.initialCategory,
    this.initialUrgency,
  });

  @override
  State<CrisisSupplyDialog> createState() => _CrisisSupplyDialogState();
}

class _CrisisSupplyDialogState extends State<CrisisSupplyDialog> {
  late CrisisRequestType _type;
  late DisasterSupplyCategory _category;
  late CrisisUrgency _urgency;

  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _detailsController = TextEditingController();
  final TextEditingController _locationController = TextEditingController();

  int _adultsCount = 1;
  int _childrenCount = 0;
  int _injuredCount = 0;
  bool _isBroadcasting = false;

  @override
  void initState() {
    super.initState();
    _type = widget.initialType;
    _category = widget.initialCategory ?? DisasterSupplyCategory.medical;
    _urgency = widget.initialUrgency ??
        (_type == CrisisRequestType.request
            ? CrisisUrgency.urgent
            : CrisisUrgency.standard);
    _updateDefaultTitle();
  }

  void _updateDefaultTitle() {
    if (_titleController.text.isEmpty ||
        _titleController.text.startsWith('Need ') ||
        _titleController.text.startsWith('Offering ')) {
      final prefix =
          _type == CrisisRequestType.request ? 'Need ' : 'Offering ';
      _titleController.text = '$prefix${_category.label}';
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _detailsController.dispose();
    _locationController.dispose();
    super.dispose();
  }

  Future<void> _broadcastBeacon() async {
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a title for the beacon')),
      );
      return;
    }

    setState(() => _isBroadcasting = true);
    HapticFeedback.heavyImpact();

    try {
      final identity = widget.meshService.currentIdentity;
      final payload = CrisisSupplyPayload.create(
        type: _type,
        category: _category,
        title: title,
        details: _detailsController.text.trim(),
        urgency: _urgency,
        adultsCount: _adultsCount,
        childrenCount: _childrenCount,
        injuredCount: _injuredCount,
        locationDescription: _locationController.text.trim(),
        contactName: identity?.nickname ??
            'User-${shortIdPrefix(identity?.deviceId ?? "0000")}',
        senderId: identity?.deviceId ?? '',
      );

      await widget.meshService.broadcastCrisisSupply(payload);

      if (mounted) {
        Navigator.of(context).pop(true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppTheme.sheetSurface,
            content: Row(
              children: [
                const Icon(
                  Icons.check_circle_rounded,
                  color: AppTheme.mint,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${_category.emoji} Beacon broadcasted to offline mesh!',
                    style: AppTheme.labelMd.copyWith(color: AppTheme.mint),
                  ),
                ),
              ],
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isBroadcasting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppTheme.sosRed,
            content: Text('Failed to broadcast: $e'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isCritical = _urgency == CrisisUrgency.critical;
    final isOffer = _type == CrisisRequestType.offer;

    return Dialog(
      backgroundColor: AppTheme.sheetSurface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusCardLg),
        side: BorderSide(
          color: isCritical
              ? AppTheme.sosRed.withValues(alpha: 0.7)
              : AppTheme.glassBorder,
        ),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 680),
        child: Column(
          children: [
            // Gradient Header
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              decoration: BoxDecoration(
                gradient: isCritical
                    ? AppTheme.sosGradient
                    : AppTheme.primaryGradient,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(AppTheme.radiusCardLg - 1),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    isCritical
                        ? Icons.emergency_share_rounded
                        : Icons.wifi_tethering_rounded,
                    color: isCritical ? AppTheme.onSosRed : AppTheme.onPrimary,
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      isOffer
                          ? 'BROADCAST SUPPLY OFFER'
                          : 'BROADCAST SUPPLY NEED / SOS',
                      style: AppTheme.labelLg.copyWith(
                        color:
                            isCritical ? AppTheme.onSosRed : AppTheme.onPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: Icon(
                      Icons.close_rounded,
                      color:
                          isCritical ? AppTheme.onSosRed : AppTheme.onPrimary,
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),

            // Form Content
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Type Toggle Pill
                    LiquidGlass(
                      borderRadius: AppTheme.radiusPill,
                      tintColor: AppTheme.surfaceCardAlt,
                      padding: const EdgeInsets.all(4),
                      child: Row(
                        children: [
                          Expanded(
                            child: _buildTypeOption(
                              selected: _type == CrisisRequestType.request,
                              icon: Icons.sos_rounded,
                              label: 'Need Supplies',
                              activeBg: AppTheme.sosRed,
                              activeFg: AppTheme.onSosRed,
                              onTap: () => setState(() {
                                _type = CrisisRequestType.request;
                                _updateDefaultTitle();
                              }),
                            ),
                          ),
                          Expanded(
                            child: _buildTypeOption(
                              selected: _type == CrisisRequestType.offer,
                              icon: Icons.volunteer_activism_rounded,
                              label: 'Offer Supplies',
                              activeBg: AppTheme.mint,
                              activeFg: AppTheme.onMint,
                              onTap: () => setState(() {
                                _type = CrisisRequestType.offer;
                                _updateDefaultTitle();
                              }),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),

                    const Text('SUPPLY CATEGORY', style: AppTheme.microLabel),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: DisasterSupplyCategory.values.map((cat) {
                        final isSelected = _category == cat;
                        return ChoiceChip(
                          avatar: Icon(
                            cat.iconData,
                            size: 16,
                            color: isSelected
                                ? AppTheme.onPrimary
                                : cat.themeColor,
                          ),
                          label: Text(
                            cat.label,
                            style: AppTheme.labelMd.copyWith(
                              color: isSelected
                                  ? AppTheme.onPrimary
                                  : AppTheme.onSurface,
                            ),
                          ),
                          selected: isSelected,
                          showCheckmark: false,
                          selectedColor: cat.themeColor,
                          backgroundColor: AppTheme.glassBase,
                          shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(AppTheme.radiusPill),
                            side: BorderSide(
                              color: isSelected
                                  ? cat.themeColor
                                  : AppTheme.glassBorder,
                            ),
                          ),
                          onSelected: (selected) {
                            if (selected) {
                              setState(() {
                                _category = cat;
                                _updateDefaultTitle();
                              });
                            }
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 18),

                    const Text('URGENCY LEVEL', style: AppTheme.microLabel),
                    const SizedBox(height: 8),
                    Row(
                      children: CrisisUrgency.values.map((urg) {
                        final isSelected = _urgency == urg;
                        return Expanded(
                          child: GestureDetector(
                            onTap: () => setState(() => _urgency = urg),
                            child: Container(
                              margin: const EdgeInsets.symmetric(horizontal: 3),
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? urg.color.withValues(alpha: 0.18)
                                    : AppTheme.glassBase,
                                borderRadius: BorderRadius.circular(
                                  AppTheme.radiusDefault,
                                ),
                                border: Border.all(
                                  color: isSelected
                                      ? urg.color
                                      : AppTheme.glassBorder,
                                ),
                              ),
                              child: Column(
                                children: [
                                  Icon(
                                    urg == CrisisUrgency.critical
                                        ? Icons.emergency_rounded
                                        : (urg == CrisisUrgency.urgent
                                            ? Icons.warning_amber_rounded
                                            : Icons
                                                .check_circle_outline_rounded),
                                    size: 18,
                                    color: urg.color,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    urg == CrisisUrgency.critical
                                        ? 'CRITICAL'
                                        : (urg == CrisisUrgency.urgent
                                            ? 'HIGH'
                                            : 'NORMAL'),
                                    style: AppTheme.microLabel.copyWith(
                                      color: isSelected
                                          ? urg.color
                                          : AppTheme.onSurfaceMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 18),

                    const Text('TITLE / SUMMARY', style: AppTheme.microLabel),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _titleController,
                      style: AppTheme.bodyMd,
                      decoration: const InputDecoration(
                        hintText: 'e.g. Need Insulin & Sterile Bandages',
                      ),
                    ),
                    const SizedBox(height: 16),

                    // People Involved
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppTheme.glassBase,
                        borderRadius:
                            BorderRadius.circular(AppTheme.radiusDefault),
                        border: Border.all(color: AppTheme.glassBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.people_outline_rounded,
                                size: 16,
                                color: AppTheme.primary,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'PEOPLE INVOLVED',
                                style: AppTheme.microLabel.copyWith(
                                  color: AppTheme.primary,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: _buildCounter(
                                  label: 'Adults',
                                  count: _adultsCount,
                                  min: 1,
                                  onIncrement: () =>
                                      setState(() => _adultsCount++),
                                  onDecrement: () => setState(() {
                                    if (_adultsCount > 1) _adultsCount--;
                                  }),
                                ),
                              ),
                              Expanded(
                                child: _buildCounter(
                                  label: 'Children',
                                  count: _childrenCount,
                                  min: 0,
                                  onIncrement: () =>
                                      setState(() => _childrenCount++),
                                  onDecrement: () => setState(() {
                                    if (_childrenCount > 0) _childrenCount--;
                                  }),
                                ),
                              ),
                              Expanded(
                                child: _buildCounter(
                                  label: 'Injured',
                                  count: _injuredCount,
                                  min: 0,
                                  isWarning: true,
                                  onIncrement: () =>
                                      setState(() => _injuredCount++),
                                  onDecrement: () => setState(() {
                                    if (_injuredCount > 0) _injuredCount--;
                                  }),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    const Text(
                      'LOCATION / LANDMARK',
                      style: AppTheme.microLabel,
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _locationController,
                      style: AppTheme.bodyMd,
                      decoration: const InputDecoration(
                        hintText: 'e.g. North High School, 2nd Floor Room 12',
                        prefixIcon: Icon(
                          Icons.place_outlined,
                          color: AppTheme.amber,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    const Text(
                      'ADDITIONAL DETAILS',
                      style: AppTheme.microLabel,
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _detailsController,
                      maxLines: 3,
                      style: AppTheme.bodyMd,
                      decoration: InputDecoration(
                        hintText:
                            'Specify needed items, access routes, or water level...',
                        border: OutlineInputBorder(
                          borderRadius:
                              BorderRadius.circular(AppTheme.radiusDefault),
                          borderSide: const BorderSide(
                            color: AppTheme.glassBorder,
                          ),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius:
                              BorderRadius.circular(AppTheme.radiusDefault),
                          borderSide: const BorderSide(
                            color: AppTheme.glassBorder,
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius:
                              BorderRadius.circular(AppTheme.radiusDefault),
                          borderSide: const BorderSide(
                            color: AppTheme.primary,
                            width: 1.5,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Footer Broadcast Pill Button
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
              child: LiquidGlass(
                borderRadius: AppTheme.radiusPill,
                gradient: isCritical
                    ? AppTheme.sosGradient
                    : (isOffer ? null : AppTheme.primaryGradient),
                tintColor: !isCritical && isOffer ? AppTheme.mint : null,
                onTap: _isBroadcasting ? null : _broadcastBeacon,
                child: SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (_isBroadcasting)
                        const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppTheme.onPrimary,
                          ),
                        )
                      else
                        Icon(
                          isCritical
                              ? Icons.emergency_rounded
                              : Icons.broadcast_on_personal_rounded,
                          size: 20,
                          color: isCritical
                              ? AppTheme.onSosRed
                              : AppTheme.onPrimary,
                        ),
                      const SizedBox(width: 8),
                      Text(
                        _isBroadcasting
                            ? 'BROADCASTING OVER MESH...'
                            : (isCritical
                                ? 'BROADCAST CRITICAL SOS'
                                : 'BROADCAST OVER MESH'),
                        style: AppTheme.labelLg.copyWith(
                          color: isCritical
                              ? AppTheme.onSosRed
                              : AppTheme.onPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTypeOption({
    required bool selected,
    required IconData icon,
    required String label,
    required Color activeBg,
    required Color activeFg,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? activeBg : Colors.transparent,
          borderRadius: BorderRadius.circular(AppTheme.radiusPill),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 16,
              color: selected ? activeFg : AppTheme.onSurfaceMuted,
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.labelMd.copyWith(
                  color: selected ? activeFg : AppTheme.onSurfaceMuted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCounter({
    required String label,
    required int count,
    required int min,
    bool isWarning = false,
    required VoidCallback onIncrement,
    required VoidCallback onDecrement,
  }) {
    final highlight = isWarning && count > 0;
    return Column(
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTheme.bodySm.copyWith(
            color: highlight ? AppTheme.sosRed : AppTheme.onSurfaceMuted,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: const Icon(Icons.remove_circle_outline, size: 18),
              color: count > min
                  ? AppTheme.primary
                  : AppTheme.onSurfaceMuted.withValues(alpha: 0.4),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 26, height: 26),
              style: IconButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: count > min ? onDecrement : null,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                '$count',
                style: AppTheme.titleSm.copyWith(
                  color: highlight ? AppTheme.sosRed : AppTheme.onSurface,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.add_circle_outline, size: 18),
              color: AppTheme.primary,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 26, height: 26),
              style: IconButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: onIncrement,
            ),
          ],
        ),
      ],
    );
  }
}
