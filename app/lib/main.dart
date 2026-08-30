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
      title: 'StyleTransfer',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepOrange),
        useMaterial3: true,
      ),
      home: const HomeScreen(),
    );
  }
}
