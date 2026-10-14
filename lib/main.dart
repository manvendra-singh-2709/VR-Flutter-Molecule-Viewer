import 'dart:math' as math;
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

import 'api.dart';
import 'models/structure.dart';
import 'room/room_mode.dart';
import 'screens/browse_screen.dart';
import 'screens/create_screen.dart';
import 'screens/describe_screen.dart';
import 'screens/home_screen.dart';
import 'screens/not_found_screen.dart';
import 'screens/splash_screen.dart';
import 'screens/structure_screen.dart';
import 'screens/upload_screen.dart';
import 'screens/view_screen.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  _logUncaughtErrors();
  usePathUrlStrategy();

  await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  // Coming back from Room Mode: reopen the viewer on the same structure.
  final Structure? structureFromRoom = await RoomMode.takeReturnedStructure();
  if (structureFromRoom != null) {
    Session.temporaryStructure = structureFromRoom;
  }
  RoomMode.pendingRoomError = await RoomMode.takeRoomError();
  runApp(MolecularViewerApp(isReturningFromRoom: structureFromRoom != null));
}

class MolecularViewerApp extends StatelessWidget {
  const MolecularViewerApp({super.key, this.isReturningFromRoom = false});

  /// Start on the viewer (with Home underneath) instead of Home.
  final bool isReturningFromRoom;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Molecular Viewer',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: AppColors.background,
        fontFamily: 'Geist',
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        textSelectionTheme: const TextSelectionThemeData(selectionColor: Color(0x5500F0FF)),
      ),
      builder: (BuildContext context, Widget? navigator) =>
          FitToMinimumLayoutSize(child: navigator ?? const SizedBox.shrink()),
      initialRoute: '/',
      onGenerateInitialRoutes: (String initialRouteName) => <Route<void>>[
        // A normal launch opens on the loading screen, which continues to
        // Home; a return from Room Mode goes straight back to the viewer.
        if (isReturningFromRoom || initialRouteName != '/')
          _buildRoute(RouteSettings(name: initialRouteName))
        else
          _buildRoute(const RouteSettings(name: '/splash')),
        if (isReturningFromRoom)
          _buildRoute(
            const RouteSettings(
              name: '/view',
              arguments: ViewScreenArguments(source: 'room'),
            ),
          ),
      ],
      onGenerateRoute: _buildRoute,
    );
  }

  static Route<void> _buildRoute(RouteSettings settings) {
    final Widget page = switch (settings.name) {
      '/splash' => const SplashScreen(),
      '/' => const HomeScreen(),
      '/upload' => const UploadScreen(),
      '/browse' => const BrowseScreen(),
      '/create' => const CreateScreen(),
      '/describe' => const DescribeScreen(),
      '/structure' => StructureScreen(source: settings.arguments as String?),
      '/view' => ViewScreen(
        arguments: settings.arguments as ViewScreenArguments? ?? const ViewScreenArguments(),
      ),
      _ => const NotFoundScreen(),
    };
    // Page loads in the web app are instant, so no slide transition.
    return PageRouteBuilder<void>(
      settings: settings,
      pageBuilder: (
        BuildContext context,
        Animation<double> animation,
        Animation<double> secondaryAnimation,
      ) => page,
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
    );
  }
}

/// The screens are desktop layouts (three-column browse, builder with two
/// side panels). When the window is smaller than [minimumLayoutSize] in
/// either direction — e.g. a small or portrait Quest panel — the app is laid
/// out at a size of the window's shape that meets the minimum, then scaled
/// down uniformly to fit, so nothing is cut off. Larger windows are untouched.
class FitToMinimumLayoutSize extends StatelessWidget {
  const FitToMinimumLayoutSize({
    super.key,
    required this.child,
    this.minimumLayoutSize = const Size(1200, 700),
  });

  final Widget child;
  final Size minimumLayoutSize;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final Size windowSize = constraints.biggest;
        if (windowSize.isEmpty || !windowSize.isFinite) {
          return child;
        }
        final double scaleFactor = math.min(
          1,
          math.min(windowSize.width / minimumLayoutSize.width, windowSize.height / minimumLayoutSize.height),
        );
        if (scaleFactor >= 1) {
          return child;
        }
        final Size layoutSize = windowSize / scaleFactor;
        final MediaQueryData windowMediaQuery = MediaQuery.of(context);
        return FittedBox(
          fit: BoxFit.contain,
          alignment: Alignment.topLeft,
          child: SizedBox.fromSize(
            size: layoutSize,
            child: MediaQuery(
              data: windowMediaQuery.copyWith(size: layoutSize),
              child: child,
            ),
          ),
        );
      },
    );
  }
}

/// to logcat, which the app copies into Download/log.log (DownloadsLog.kt).
void _logUncaughtErrors() {
  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    debugPrint('FLUTTER ERROR: ${details.exceptionAsString()}\n${details.stack}');
  };
  PlatformDispatcher.instance.onError = (Object error, StackTrace stackTrace) {
    debugPrint('UNCAUGHT DART ERROR: $error\n$stackTrace');
    return true;
  };
}
