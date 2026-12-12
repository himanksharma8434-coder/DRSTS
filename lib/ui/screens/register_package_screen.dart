import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../protocol/models/crisis_supply_payload.dart';
import '../../protocol/models/relief_package.dart';
import '../../services/mesh_service.dart';
import '../theme/app_theme.dart';
import '../widgets/mesh_ui_components.dart';

class RegisterPackageScreen extends StatefulWidget {
  final MeshService meshService;
  final String? initialBeaconId;
  final String? initialItemName;
  final DisasterSupplyCategory? initialCategory;
  final String? initialDestinationCamp;
  final PackagePriority? initialPriority;
  final String? initialInstructions;

  const RegisterPackageScreen({
    super.key,
    required this.meshService,
    this.initialBeaconId,
    this.initialItemName,
    this.initialCategory,
    this.initialDestinationCamp,
    this.initialPriority,
    this.initialInstructions,
  });

  @override
  State<RegisterPackageScreen> createState() => _RegisterPackageScreenState();
}

class _RegisterPackageScreenState extends State<RegisterPackageScreen> {
  final _itemController = TextEditingController();
  final _qtyController = TextEditingController(text: '40');
  final _unitController = TextEditingController(text: 'boxes');
  final _weightController = TextEditingController();
  final _warehouseController = TextEditingController(text: 'Central Relief Depot');
  final _campController = TextEditingController(text: 'Yamuna Flood Relief Camp');
  final _donorController = TextEditingController();
  final _volunteerController = TextEditingController(text: 'Unassigned');
  final _instructionsController = TextEditingController();

  DisasterSupplyCategory _category = DisasterSupplyCategory.medical;
  PackagePriority _priority = PackagePriority.high;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialItemName != null && widget.initialItemName!.isNotEmpty) {
      _itemController.text = widget.initialItemName!;
    }
    if (widget.initialDestinationCamp != null &&
        widget.initialDestinationCamp!.isNotEmpty) {
      _campController.text = widget.initialDestinationCamp!;
    }
    if (widget.initialInstructions != null &&
        widget.initialInstructions!.isNotEmpty) {
      _instructionsController.text = widget.initialInstructions!;
    }
    if (widget.initialCategory != null) {
      _category = widget.initialCategory!;
    }
    if (widget.initialPriority != null) {
      _priority = widget.initialPriority!;
    }
  }

  @override
  void dispose() {
    _itemController.dispose();
    _qtyController.dispose();
    _unitController.dispose();
    _weightController.dispose();
    _warehouseController.dispose();
    _campController.dispose();
    _donorController.dispose();
    _volunteerController.dispose();
    _instructionsController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final item = _itemController.text.trim();
    final qty = int.tryParse(_qtyController.text.trim()) ?? 0;
    final unit = _unitController.text.trim();
    final warehouse = _warehouseController.text.trim();
    final camp = _campController.text.trim();
    final donor = _donorController.text.trim();
    final weight = _weightController.text.trim().isEmpty
        ? null
        : double.tryParse(_weightController.text.trim());

    if (item.isEmpty || qty <= 0 || unit.isEmpty || warehouse.isEmpty || camp.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please fill Item Name, positive Quantity, Unit, Warehouse, and Camp.'),
        ),
      );
      return;
    }

    if (_weightController.text.trim().isNotEmpty && (weight == null || weight < 0)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Weight must be a non-negative number.')),
      );
      return;
    }

    setState(() => _submitting = true);
    HapticFeedback.mediumImpact();

    try {
      final pkg = await widget.meshService.registerReliefPackage(
        itemName: item,
        category: _category,
        quantity: qty,
        unit: unit,
        weightKg: weight,
        sourceWarehouse: warehouse,
        destinationCamp: camp,
        donorName: donor.isEmpty ? 'Relief Donor' : donor,
        assignedVolunteer: _volunteerController.text.trim(),
        priority: _priority,
        instructions: _instructionsController.text.trim(),
        linkedBeaconId: widget.initialBeaconId,
      );

      if (mounted) {
        Navigator.of(context).pop(pkg);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _submitting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(backgroundColor: AppTheme.sosRed, content: Text('$e')),
        );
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
            const Expanded(
              child: Text(
                'Register Relief Package',
                overflow: TextOverflow.ellipsis,
                style: AppTheme.headlineMd,
              ),
            ),
          ],
        ),
      ),
      body: LiquidMeshBackground(
        child: SafeArea(
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.all(16),
            children: [
              LiquidGlass(
                borderRadius: AppTheme.radiusPill,
                tintColor: widget.initialBeaconId != null
                    ? AppTheme.sosContainer
                    : AppTheme.primaryContainer,
                borderColor: widget.initialBeaconId != null
                    ? AppTheme.sosRed.withValues(alpha: 0.4)
                    : AppTheme.borderSubtle,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(
                  children: [
                    Icon(
                      widget.initialBeaconId != null
                          ? Icons.emergency_share_rounded
                          : Icons.qr_code_2_rounded,
                      color: widget.initialBeaconId != null
                          ? AppTheme.sosRed
                          : AppTheme.primary,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.initialBeaconId != null
                            ? 'Linked to SOS Request • Victims & mesh peers automatically see this dispatch.'
                            : 'Auto-generates unique PKG-YYYY-NNN ID and verifiable QR label.',
                        style: AppTheme.bodySm.copyWith(
                          color: widget.initialBeaconId != null
                              ? AppTheme.onSosContainer
                              : AppTheme.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              LiquidGlass(
                borderRadius: AppTheme.radiusCard,
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('ITEM NAME *', style: AppTheme.microLabel),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _itemController,
                      style: AppTheme.bodyMd,
                      decoration: const InputDecoration(
                        hintText: 'e.g. Emergency Water Purification Kits',
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text('CATEGORY', style: AppTheme.microLabel),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: DisasterSupplyCategory.values.map((cat) {
                        final selected = _category == cat;
                        return ChoiceChip(
                          label: Text(
                            cat.label,
                            style: AppTheme.labelMd.copyWith(
                              color: selected ? AppTheme.onPrimary : AppTheme.onSurface,
                            ),
                          ),
                          selected: selected,
                          showCheckmark: false,
                          selectedColor: cat.themeColor,
                          backgroundColor: AppTheme.surfaceCardAlt,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                            side: BorderSide(
                              color: selected ? cat.themeColor : AppTheme.borderSubtle,
                            ),
                          ),
                          onSelected: (_) => setState(() => _category = cat),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('QUANTITY *', style: AppTheme.microLabel),
                              const SizedBox(height: 6),
                              TextField(
                                controller: _qtyController,
                                keyboardType: TextInputType.number,
                                style: AppTheme.bodyMd,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('UNIT *', style: AppTheme.microLabel),
                              const SizedBox(height: 6),
                              TextField(
                                controller: _unitController,
                                style: AppTheme.bodyMd,
                                decoration: const InputDecoration(hintText: 'boxes / cases'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('WEIGHT (KG, OPT.)', style: AppTheme.microLabel),
                              const SizedBox(height: 6),
                              TextField(
                                controller: _weightController,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                style: AppTheme.bodyMd,
                                decoration: const InputDecoration(hintText: '48.5'),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('PRIORITY', style: AppTheme.microLabel),
                              const SizedBox(height: 6),
                              Row(
                                children: PackagePriority.values.map((p) {
                                  final selected = _priority == p;
                                  return Expanded(
                                    child: GestureDetector(
                                      onTap: () => setState(() => _priority = p),
                                      child: AnimatedContainer(
                                        duration: const Duration(milliseconds: 180),
                                        curve: Curves.easeOutCubic,
                                        margin: const EdgeInsets.only(right: 4),
                                        padding: const EdgeInsets.symmetric(vertical: 11),
                                        decoration: BoxDecoration(
                                          color: selected
                                              ? p.color.withValues(alpha: 0.14)
                                              : AppTheme.surfaceCardAlt,
                                          borderRadius:
                                              BorderRadius.circular(AppTheme.radiusPill),
                                          border: Border.all(
                                            color: selected ? p.color : AppTheme.borderSubtle,
                                          ),
                                        ),
                                        alignment: Alignment.center,
                                        child: Text(
                                          p.label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: AppTheme.microLabel.copyWith(
                                            color: selected ? p.color : AppTheme.onSurfaceMuted,
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    const Text('SOURCE WAREHOUSE *', style: AppTheme.microLabel),
                    const SizedBox(height: 6),
                    TextField(controller: _warehouseController, style: AppTheme.bodyMd),
                    const SizedBox(height: 14),
                    const Text('DESTINATION RELIEF CAMP *', style: AppTheme.microLabel),
                    const SizedBox(height: 6),
                    TextField(controller: _campController, style: AppTheme.bodyMd),
                    const SizedBox(height: 14),
                    const Text('NGO / DONOR NAME', style: AppTheme.microLabel),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _donorController,
                      style: AppTheme.bodyMd,
                      decoration: const InputDecoration(hintText: 'e.g. Global Aid Foundation'),
                    ),
                    const SizedBox(height: 14),
                    const Text('ASSIGNED DELIVERY VOLUNTEER', style: AppTheme.microLabel),
                    const SizedBox(height: 6),
                    TextField(controller: _volunteerController, style: AppTheme.bodyMd),
                    const SizedBox(height: 14),
                    const Text('HANDLING INSTRUCTIONS', style: AppTheme.microLabel),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _instructionsController,
                      maxLines: 2,
                      style: AppTheme.bodyMd,
                      decoration: InputDecoration(
                        hintText: 'Cold-chain notes, drop-off gate...',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(AppTheme.radiusDefault),
                          borderSide: const BorderSide(color: AppTheme.glassBorder),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(AppTheme.radiusDefault),
                          borderSide: const BorderSide(color: AppTheme.glassBorder),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(AppTheme.radiusDefault),
                          borderSide: const BorderSide(color: AppTheme.primary, width: 1.5),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              LiquidGlass(
                borderRadius: AppTheme.radiusPill,
                gradient: AppTheme.primaryGradient,
                onTap: _submitting ? null : _submit,
                child: SizedBox(
                  height: 52,
                  child: Center(
                    child: Text(
                      _submitting ? 'Registering & Syncing...' : 'Register Package & Generate QR',
                      style: AppTheme.labelLg.copyWith(
                        color: AppTheme.onPrimary,
                        fontWeight: FontWeight.w700,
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
}
