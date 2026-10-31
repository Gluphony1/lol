import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../../core/di/providers.dart';
import '../../../core/models/lyric_line.dart';
import '../../../core/models/track.dart';
import '../../catalog/data/luma_api.dart';
import '../data/offline_library.dart';

final offlineTracksProvider =
    AsyncNotifierProvider<OfflineLibraryController, List<Track>>(
      OfflineLibraryController.new,
    );

class OfflineLibraryController extends AsyncNotifier<List<Track>> {
  @override
  Future<List<Track>> build() => ref.read(offlineLibraryProvider).load();

  Future<Track> download(Track track, {required String baseUrl}) async {
    final library = ref.read(offlineLibraryProvider);
    final client = ref.read(httpClientProvider);
    final saved = await library.download(
      track: track,
      baseUrl: baseUrl,
      client: client,
    );
    final current = _tracks;
    state = AsyncData([saved, ...current.where((item) => item.id != saved.id)]);
    unawaited(_cacheLyrics(track, library, client, baseUrl));
    return saved;
  }

  Future<void> _cacheLyrics(
    Track track,
    OfflineLibrary library,
    http.Client client,
    String baseUrl,
  ) async {
    try {
      final response = await LumaApi(
        client,
        baseUrl,
      ).lyrics(track).timeout(const Duration(seconds: 18));
      final lines = response
          .map(LyricLine.fromJson)
          .where((line) => line.text.isNotEmpty)
          .toList(growable: false);
      if (lines.isNotEmpty) await library.saveLyrics(track, lines);
    } catch (_) {
      // Audio downloads stay usable if lyrics are missing or the request fails.
    }
  }

  Future<void> remove(Track track) async {
    await ref.read(offlineLibraryProvider).remove(track);
    final current = _tracks;
    state = AsyncData(current.where((item) => item.id != track.id).toList());
  }

  List<Track> get _tracks => switch (state) {
    AsyncData(:final value) => value,
    _ => const <Track>[],
  };
}
