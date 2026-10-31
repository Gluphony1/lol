import 'package:flutter/material.dart';

import 'core/theme/luma_theme.dart';
import 'features/home/presentation/home_screen.dart';

class LumaApp extends StatelessWidget {
  const LumaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Luma Music',
      theme: LumaTheme.dark(),
      home: const LumaHome(),
    );
  }
}
