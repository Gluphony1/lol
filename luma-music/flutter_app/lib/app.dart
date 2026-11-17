import 'package:flutter/material.dart';

import 'core/theme/luma_theme.dart';
import 'features/home/presentation/home_screen.dart';

class LumaApp extends StatefulWidget {
  const LumaApp({super.key});

  @override
  State<LumaApp> createState() => _LumaAppState();
}

class _LumaAppState extends State<LumaApp> {
  final ThemeData _baseTheme = LumaTheme.dark();
  final ValueNotifier<Color> _artworkAccent = ValueNotifier<Color>(
    LumaColors.lime,
  );

  void _updateArtworkAccent(Color color) {
    if (_artworkAccent.value == color) return;
    _artworkAccent.value = color;
  }

  @override
  void dispose() {
    _artworkAccent.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Luma Music',
      theme: _baseTheme,
      scrollBehavior: const MaterialScrollBehavior().copyWith(
        scrollbars: false,
      ),
      home: LumaHome(
        artworkAccent: _artworkAccent,
        onArtworkAccentChanged: _updateArtworkAccent,
      ),
    );
  }
}
