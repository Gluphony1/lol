import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../features/catalog/data/album_artwork_resolver.dart';
import '../../features/account/data/account_repository.dart';
import '../../features/account/data/profile_sync_repository.dart';
import '../../features/library/data/library_store.dart';
import '../../features/local_audio/data/local_audio_repository.dart';
import '../../features/offline/data/offline_library.dart';
import '../../features/player/data/audio_playback_service.dart';
import '../../features/player/data/luma_audio_handler.dart';

final lumaAudioHandlerProvider = Provider<LumaAudioHandler>(
  (ref) => throw StateError('LumaAudioHandler is initialized in main.'),
);

final httpClientProvider = Provider<http.Client>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
});

final lumaApiBaseUrlProvider =
    NotifierProvider<LumaApiBaseUrlController, String>(
      LumaApiBaseUrlController.new,
    );

class LumaApiBaseUrlController extends Notifier<String> {
  @override
  String build() => '';

  void update(String value) {
    if (state != value) state = value;
  }
}

final albumArtworkResolverProvider = Provider<AlbumArtworkResolver>((ref) {
  final resolver = AlbumArtworkResolver(ref.read(httpClientProvider));
  ref.onDispose(resolver.dispose);
  return resolver;
});

final libraryStoreProvider = Provider<LibraryStore>((ref) => LibraryStore());

final accountRepositoryProvider = Provider<AccountRepository>((ref) {
  return AccountRepository(ref.read(httpClientProvider));
});

final profileSyncRepositoryProvider = Provider<ProfileSyncRepository>((ref) {
  final repository = ProfileSyncRepository(ref.read(accountRepositoryProvider));
  ref.onDispose(() => unawaited(repository.dispose()));
  return repository;
});

final offlineLibraryProvider = Provider<OfflineLibrary>(
  (ref) => OfflineLibrary(),
);

final localAudioRepositoryProvider = Provider<LocalAudioRepository>(
  (ref) => LocalAudioRepository(),
);

final audioPlaybackServiceProvider = Provider<AudioPlaybackService>((ref) {
  final service = AudioPlaybackService();
  ref.onDispose(() => service.dispose());
  return service;
});
