import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'config/app_config.dart';
import 'config/theme.dart';
import 'database/config_dao.dart';
import 'services/auth_service.dart';
import 'views/auth/login_screen.dart';
import 'views/home_dashboard.dart';

void main() {
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();

    // Bound Flutter's in-memory decoded image cache so high-resolution photos
    // cannot exhaust RAM on field phones/tablets and trigger Android OOM kills.
    PaintingBinding.instance.imageCache.maximumSize = 50;
    PaintingBinding.instance.imageCache.maximumSizeBytes = 40 << 20; // 40 MB

    // Global Flutter framework error handler (prevents unhandled widget/render errors from killing the isolate)
    FlutterError.onError = (FlutterErrorDetails details) {
      FlutterError.presentError(details);
      debugPrint('🚨 FlutterError caught: ${details.exceptionAsString()}');
    };

    // Global platform/async error handler (Android/Dart uncaught async exceptions)
    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      debugPrint('🚨 Unhandled platform error caught: $error\n$stack');
      return true;
    };

    // Fast, non-blocking local-only startup so frame 1 paints immediately
    // even offline or on slow/stalled rural mobile networks.
    await AppConfig.loadBaseUrl();
    await ConfigDao.instance.loadLocalConfig();

    final bool isLoggedIn = await AuthService.isLoggedIn();

    runApp(IbisRiceFieldApp(isLoggedIn: isLoggedIn));
  }, (Object error, StackTrace stack) {
    debugPrint('🚨 Unhandled zoned error caught: $error\n$stack');
  });
}

class IbisRiceFieldApp extends StatefulWidget {
  final bool isLoggedIn;

  const IbisRiceFieldApp({super.key, required this.isLoggedIn});

  @override
  State<IbisRiceFieldApp> createState() => _IbisRiceFieldAppState();
}

class _IbisRiceFieldAppState extends State<IbisRiceFieldApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didHaveMemoryPressure() {
    // Proactively release decoded image bitmaps when Android signals low memory
    // to prevent the OS Low Memory Killer from terminating the app process.
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    debugPrint('🧹 Memory pressure signal received — cleared Flutter image cache.');
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Field App',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme,
      home: widget.isLoggedIn ? const HomeDashboard() : const LoginScreen(),
    );
  }
}
