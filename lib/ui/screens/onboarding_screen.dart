import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../protocol/identity/mesh_identity.dart';
import '../../services/mesh_service.dart';
import '../theme/app_theme.dart';
import '../widgets/mesh_ui_components.dart';
import 'conversation_list_screen.dart';

class OnboardingScreen extends StatefulWidget {
  final MeshService meshService;

  const OnboardingScreen({super.key, required this.meshService});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen>
    with SingleTickerProviderStateMixin {
  final TextEditingController _nicknameController = TextEditingController();
  MeshIdentity? _generatedIdentity;
  bool _isGenerating = true;

  late AnimationController _animController;
  late Animation<double> _fadeAnim;
  late Animation<Offset> _slideAnim;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );
    _fadeAnim = CurvedAnimation(
      parent: _animController,
      curve: Curves.easeOut,
    );
    _slideAnim = Tween<Offset>(
      begin: const Offset(0, 0.04),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _animController,
      curve: Curves.easeOutCubic,
    ));

    _generateIdentity();
  }

  @override
  void dispose() {
    _animController.dispose();
    _nicknameController.dispose();
    super.dispose();
  }

  Future<void> _generateIdentity() async {
    final identity = await MeshIdentity.generate();
    if (mounted) {
      setState(() {
        _generatedIdentity = identity;
        _isGenerating = false;
      });
      _animController.forward();
    }
  }

  Future<void> _completeOnboarding() async {
    if (_generatedIdentity == null) return;
    HapticFeedback.mediumImpact();

    final nicknameText = _nicknameController.text.trim();
    final nickname = nicknameText.isNotEmpty
        ? nicknameText
        : 'User-${shortIdPrefix(_generatedIdentity!.deviceId)}';

    final updatedIdentity = _generatedIdentity!.copyWith(nickname: nickname);
    await widget.meshService.setIdentity(updatedIdentity);

    if (mounted) {
      Navigator.of(context).pushReplacement(
        PageRouteBuilder(
          transitionDuration: const Duration(milliseconds: 300),
          pageBuilder: (_, anim, _) => FadeTransition(
            opacity: anim,
            child: ConversationListScreen(meshService: widget.meshService),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.bgTop,
      body: LiquidMeshBackground(
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight:
                      (constraints.maxHeight - 48).clamp(0, double.infinity),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    // Top Brand Header
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Column(
                        children: [
                          const MeshBrandMark(size: 64, iconSize: 30),
                          const SizedBox(height: 14),
                          const Text(
                            'Welcome to bitmsg',
                            textAlign: TextAlign.center,
                            style: AppTheme.displayLgMobile,
                          ),
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: const BoxDecoration(
                                  color: AppTheme.mint,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  '100% Offline Bluetooth Mesh Messaging.',
                                  textAlign: TextAlign.center,
                                  style: AppTheme.bodyMd.copyWith(
                                    color: AppTheme.onSurfaceMuted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 20),

                    // Main Liquid Glass Identity Card
                    AnimatedBuilder(
                      animation: _animController,
                      builder: (context, child) => FadeTransition(
                        opacity: _fadeAnim,
                        child: SlideTransition(
                          position: _slideAnim,
                          child: child,
                        ),
                      ),
                      child: LiquidGlass(
                        borderRadius: AppTheme.radiusCard,
                        padding: const EdgeInsets.all(20),
                        child: _isGenerating
                            ? Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 48),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const CircularProgressIndicator(
                                      color: AppTheme.primary,
                                      strokeWidth: 3,
                                    ),
                                    const SizedBox(height: 16),
                                    Text(
                                      'Generating cryptographic identity...',
                                      style: AppTheme.labelMd.copyWith(
                                        color: AppTheme.primary,
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            : Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  // Crisp Light Field Badge
                                  LiquidGlass(
                                    borderRadius: AppTheme.radiusPill,
                                    tintColor: AppTheme.primaryContainer,
                                    borderColor: AppTheme.borderSubtle,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 5,
                                    ),
                                    child: Text(
                                      'CHOOSE YOUR DISPLAY NAME',
                                      style: AppTheme.microLabel.copyWith(
                                        color: AppTheme.onPrimaryContainer,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 16),

                                  // Liquid Glass Pill Nickname Input
                                  TextField(
                                    controller: _nicknameController,
                                    textAlign: TextAlign.center,
                                    style: AppTheme.titleSm,
                                    decoration: InputDecoration(
                                      hintText: 'Enter nickname (e.g. Alice)',
                                      hintStyle: AppTheme.bodyMd.copyWith(
                                        color: AppTheme.onSurfaceMuted,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 18),

                                  // Crisp White-Framed QR Code
                                  Container(
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: AppTheme.surfaceCard,
                                      borderRadius: BorderRadius.circular(
                                        AppTheme.radiusCard,
                                      ),
                                      border: Border.all(
                                        color: AppTheme.borderSubtle,
                                      ),
                                      boxShadow: const [
                                        BoxShadow(
                                          color: AppTheme.glassDropShadow,
                                          blurRadius: 10,
                                          offset: Offset(0, 2),
                                        ),
                                      ],
                                    ),
                                    child: QrImageView(
                                      data: _generatedIdentity!.deviceId,
                                      version: QrVersions.auto,
                                      size: 138,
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
                                  const SizedBox(height: 18),

                                  // Liquid Glass Device ID Pill
                                  MeshDeviceIdRow(
                                    deviceId: _generatedIdentity!.deviceId,
                                  ),
                                  const SizedBox(height: 12),

                                  // Crypto Caption
                                  Text(
                                    'Ed25519 Signatures · X25519 Key Exchange Active',
                                    textAlign: TextAlign.center,
                                    style: AppTheme.monoSm.copyWith(
                                      color: AppTheme.mint,
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),

                    const SizedBox(height: 20),

                    // Bottom Liquid Glass Gradient Pill CTA
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: LiquidGlass(
                        borderRadius: AppTheme.radiusPill,
                        gradient: _isGenerating ? null : AppTheme.primaryGradient,
                        onTap: _isGenerating ? null : _completeOnboarding,
                        child: SizedBox(
                          width: double.infinity,
                          height: 54,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                'Join Mesh Network',
                                style: AppTheme.labelLg.copyWith(
                                  color: _isGenerating
                                      ? AppTheme.onSurfaceMuted
                                      : AppTheme.onPrimary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Icon(
                                Icons.arrow_forward_rounded,
                                size: 20,
                                color: _isGenerating
                                    ? AppTheme.onSurfaceMuted
                                    : AppTheme.onPrimary,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
