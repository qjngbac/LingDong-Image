import 'package:flutter/material.dart';

import 'ui/home_screen.dart';

void main() {
  runApp(const StyleTransferApp());
}

class StyleTransferApp extends StatelessWidget {
  const StyleTransferApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '灵动图片',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepOrange),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
            seedColor: Colors.deepOrange, brightness: Brightness.dark),
        useMaterial3: true,
      ),
      themeMode: ThemeMode.system,
      home: const HomeScreen(),
    );
  }
}
