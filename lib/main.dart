import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'theme/cam_tokens.dart';
import 'ui/home_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: CamColors.bg,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  runApp(
    const ProviderScope(
      child: CamLinkApp(),
    ),
  );
}

class CamLinkApp extends StatelessWidget {
  const CamLinkApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CamLink 双机投屏',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      darkTheme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: CamColors.bg,
        colorScheme: const ColorScheme.dark(
          primary: CamColors.amber,
          onPrimary: CamColors.onAmber,
          secondary: CamColors.green,
          onSecondary: CamColors.onGreen,
          tertiary: CamColors.ice,
          error: CamColors.red,
          surface: CamColors.surface2,
          onSurface: CamColors.text,
          outline: CamColors.line,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: CamColors.bg,
          foregroundColor: CamColors.text,
          elevation: 0,
          scrolledUnderElevation: 0,
        ),
        snackBarTheme: const SnackBarThemeData(
          backgroundColor: Color(0xF220252F),
          contentTextStyle: CamText.label,
          behavior: SnackBarBehavior.floating,
        ),
      ),
      home: const HomeScreen(),
    );
  }
}
