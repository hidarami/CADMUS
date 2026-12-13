import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:provider/provider.dart';

import 'providers/app_state.dart';
import 'providers/palette_state.dart';
import 'providers/editor_state.dart';
import 'providers/community_state.dart';
import 'screens/splash_screen.dart';
import 'services/cloudflare_service.dart';
import 'services/deep_link_service.dart';
import 'services/notification_service.dart';
import 'theme/app_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Release builds receive configuration through --dart-define, so a missing
  // .env asset is a supported, fully-offline configuration.
  try {
    await dotenv.load(fileName: ".env");
  } catch (_) {
    debugPrint('[boot] no .env asset - using dart-define configuration only');
  }
  await CloudflareService.initialize();
  await NotificationService.instance.init();
  // Instantiate early so a cold-start share link (/p/<id>) is not lost.
  unawaited(DeepLinkService.instance.init());
  runApp(const CadmusApp());
}

class CadmusApp extends StatelessWidget {
  const CadmusApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AppState()),
        ChangeNotifierProvider(create: (_) => PaletteState()),
        ChangeNotifierProvider(create: (_) => EditorState()),
        ChangeNotifierProvider(create: (_) => CommunityState()),
      ],
      child: Consumer<AppState>(
        builder: (context, appState, _) {
          return MaterialApp(
            navigatorKey: DeepLinkService.instance.navigatorKey,
            title: 'Cadmus',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            themeMode: appState.isDarkMode ? ThemeMode.dark : ThemeMode.light,
            home: const SplashScreen(),
          );
        },
      ),
    );
  }
}
