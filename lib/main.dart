import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'ui/home_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Color(0xFF0A0C10),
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
      title: 'CamLink 双机取景',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      darkTheme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0A0C10),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFFFD60A),
          brightness: Brightness.dark,
          primary: const Color(0xFFFFD60A),
          secondary: const Color(0xFF30D158),
          surface: const Color(0xFF141821),
        ),
      ),
      home: const HomeScreen(),
    );
  }
}
