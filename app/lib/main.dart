import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'ui/home_screen.dart';

const _seedColor = Colors.deepOrange;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    debugPrint('[FlutterError] ${details.exception}\n${details.stack}');
  };
  ui.PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('[AsyncError] $error\n$stack');
    return true;
  };
  runApp(const StyleTransferApp());
}

class StyleTransferApp extends StatelessWidget {
  const StyleTransferApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '灵动图片',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: _seedColor),
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: _seedColor,
          brightness: Brightness.dark,
        ),
      ),
      themeMode: ThemeMode.system,
      home: const HomeScreen(),
    );
  }
}
