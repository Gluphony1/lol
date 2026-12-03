import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:audio_service/audio_service.dart';

import 'app.dart';
import 'core/di/providers.dart';
import 'core/theme/luma_theme.dart';
import 'features/player/data/luma_audio_handler.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final audioHandler = await AudioService.init<LumaAudioHandler>(
    builder: LumaAudioHandler.new,
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.lumamusic.app.audio',
      androidNotificationChannelName: 'Luma Music',
      // The launcher adaptive icon is not a valid status-bar notification icon
      // on every Android build. Keep the media session alive with a dedicated
      // monochrome drawable that Android can render in the notification shade.
      androidNotificationIcon: 'drawable/luma_notification',
      // Release Android's foreground service and wake lock while paused.
      // Active playback still stays foreground so lock-screen controls work.
      androidStopForegroundOnPause: true,
      artDownscaleWidth: 512,
      artDownscaleHeight: 512,
    ),
  );
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: LumaColors.background,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  runApp(
    ProviderScope(
      overrides: [lumaAudioHandlerProvider.overrideWithValue(audioHandler)],
      child: const LumaApp(),
    ),
  );
}
