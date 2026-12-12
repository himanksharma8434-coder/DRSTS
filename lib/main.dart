import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'services/mesh_service.dart';
import 'ui/screens/conversation_list_screen.dart';
import 'ui/screens/onboarding_screen.dart';
import 'ui/theme/app_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Desktop FFI initialization for SQLite
  if (!kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }

  final meshService = MeshService();
  final hasIdentity = await meshService.initialize();

  runApp(BitmsgApp(meshService: meshService, hasIdentity: hasIdentity));
}

class BitmsgApp extends StatelessWidget {
  final MeshService meshService;
  final bool hasIdentity;

  const BitmsgApp({
    super.key,
    required this.meshService,
    required this.hasIdentity,
  });

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'bitmsg Mesh',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      scrollBehavior: const MeshScrollBehavior(),
      home: hasIdentity
          ? ConversationListScreen(meshService: meshService)
          : OnboardingScreen(meshService: meshService),
    );
  }
}
