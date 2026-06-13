// lib/main.dart
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:mytherapist/l10n/app_localizations.dart';

// Firebase core + generated options
import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';

// FCM
import 'package:firebase_messaging/firebase_messaging.dart';

// Permissions
import 'package:permission_handler/permission_handler.dart';

import 'features/splash/splash_screen.dart';
import 'routes.dart' show AppRouter;

// Services
import 'services/incoming_call_service.dart';
import 'services/theme_controller.dart';
import 'services/locale_controller.dart';

/// Global keys
final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();
final GlobalKey<ScaffoldMessengerState> scaffoldMessengerKey =
GlobalKey<ScaffoldMessengerState>();

/// -------- FCM background handler (must be top-level)
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  // Keep background simple. Tap on the notification -> onMessageOpenedApp.
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(statusBarColor: Colors.transparent),
  );

  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
  };

  await runZonedGuarded<Future<void>>(() async {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );

    // Load saved theme & locale before runApp so first frame is correct
    await ThemeController.instance.load();
    await LocaleController.instance.load();

    await _configureFirebaseMessaging();
    await _ensureCorePermissions();

    // Start incoming call service (idempotent)
    await IncomingCallService.instance.bootstrap();

    runApp(const MyTherapistApp());
  }, (error, stack) {
    // add crash reporting here
  });
}

Future<void> _configureFirebaseMessaging() async {
  final fcm = FirebaseMessaging.instance;

  // iOS foreground presentation options
  await fcm.setForegroundNotificationPresentationOptions(
    alert: true,
    badge: true,
    sound: true,
  );

  // Ask notification permission (safe to call on both platforms)
  await fcm.requestPermission(
    alert: true,
    announcement: false,
    badge: true,
    carPlay: false,
    criticalAlert: false,
    provisional: false,
    sound: true,
  );

  // Background handler
  FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

  // Foreground message => show a small snack
  FirebaseMessaging.onMessage.listen((RemoteMessage message) {
    final title = message.notification?.title ?? 'Notification';
    final body = message.notification?.body ?? '';
    final sm = scaffoldMessengerKey.currentState;
    if (sm != null && body.isNotEmpty) {
      sm.showSnackBar(SnackBar(content: Text('$title: $body')));
    }
  });

  // App resumed via notification tap
  FirebaseMessaging.onMessageOpenedApp.listen(_handleOpenedMessage);

  // Launched from terminated by tapping a notification?
  final initial = await fcm.getInitialMessage();
  if (initial != null) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _handleOpenedMessage(initial);
    });
  }
}

void _handleOpenedMessage(RemoteMessage message) {
  final data = message.data;
  final route = (data['route'] as String?)?.trim();
  final args = Map<String, dynamic>.from(data);

  if (route == null || route.isEmpty) {
    rootNavigatorKey.currentState
        ?.pushNamed('/incoming-call', arguments: args);
  } else {
    rootNavigatorKey.currentState?.pushNamed(route, arguments: args);
  }
}

Future<void> _ensureCorePermissions() async {
  if (!(Platform.isAndroid || Platform.isIOS)) return;

  final toRequest = <Permission>[
    Permission.microphone,
    Permission.camera,
  ];

  if (Platform.isAndroid) {
    toRequest.add(Permission.bluetoothConnect);
    toRequest.add(Permission.notification);
  }
  if (Platform.isIOS) {
    toRequest.add(Permission.notification);
  }

  final results = await toRequest.request();
  final permanentlyDenied =
  results.entries.any((e) => e.value.isPermanentlyDenied);
  if (permanentlyDenied) {
    await openAppSettings();
  }
}

class MyTherapistApp extends StatefulWidget {
  const MyTherapistApp({super.key});

  @override
  State<MyTherapistApp> createState() => _MyTherapistAppState();
}

class _MyTherapistAppState extends State<MyTherapistApp> {
  @override
  Widget build(BuildContext context) {
    // Rebuild when theme OR locale changes
    return AnimatedBuilder(
      animation: ThemeController.instance,
      builder: (_, __) {
        return AnimatedBuilder(
          animation: Listenable.merge([ThemeController.instance, LocaleController.instance]),
          builder: (_, __) {
            return MaterialApp(
              title: 'MyTherapist',
              debugShowCheckedModeBanner: false,
              navigatorKey: rootNavigatorKey,
              scaffoldMessengerKey: scaffoldMessengerKey,

              home: const SplashScreen(),
              onGenerateRoute: AppRouter.onGenerateRoute,

              // ---- Theme ----
              themeMode: ThemeController.instance.mode,
              theme: _buildLightTheme(),
              darkTheme: _buildDarkTheme(),

              // ---- Localization ----
              locale: LocaleController.instance.locale,
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,

              // Good fallback if system locale isn’t in supportedLocales
              localeResolutionCallback: (device, supported) {
                if (device == null) return supported.first;
                for (final l in supported) {
                  if (l.languageCode == device.languageCode) return l;
                }
                return supported.first;
              },

              restorationScopeId: 'root',
            );
          },
        );
      },
    );
  }
}

/// ---------- THEME ----------
ThemeData _buildLightTheme() {
  const seed = Color(0xFF3B82F6);
  final scheme =
  ColorScheme.fromSeed(seedColor: seed, brightness: Brightness.light);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    visualDensity: VisualDensity.adaptivePlatformDensity,
    splashFactory: InkRipple.splashFactory,
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: CupertinoPageTransitionsBuilder(),
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.windows: FadeUpwardsPageTransitionsBuilder(),
      TargetPlatform.linux: FadeUpwardsPageTransitionsBuilder(),
    }),
    appBarTheme: AppBarTheme(
      centerTitle: true,
      elevation: 0,
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      filled: true,
      fillColor: scheme.surfaceVariant.withOpacity(0.35),
      contentPadding:
      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        foregroundColor: scheme.onPrimary,
        backgroundColor: scheme.primary,
        minimumSize: const Size.fromHeight(48),
        shape:
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: scheme.primary,
        shape:
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      margin: const EdgeInsets.all(0),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
  );
}

ThemeData _buildDarkTheme() {
  const seed = Color(0xFF60A5FA);
  final scheme =
  ColorScheme.fromSeed(seedColor: seed, brightness: Brightness.dark);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    visualDensity: VisualDensity.adaptivePlatformDensity,
    splashFactory: InkRipple.splashFactory,
    appBarTheme: AppBarTheme(
      centerTitle: true,
      elevation: 0,
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      filled: true,
      fillColor: scheme.surfaceVariant.withOpacity(0.35),
      contentPadding:
      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        foregroundColor: scheme.onPrimary,
        backgroundColor: scheme.primary,
        minimumSize: const Size.fromHeight(48),
        shape:
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: scheme.primary,
        shape:
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      margin: const EdgeInsets.all(0),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
  );
}
