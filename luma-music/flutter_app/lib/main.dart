import 'dart:async';
import 'dart:math';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';

import 'core/models/track.dart';
import 'core/models/playlist.dart';
import 'core/theme/luma_theme.dart';
import 'features/catalog/data/luma_api.dart';
import 'features/library/data/library_store.dart';
import 'features/offline/data/offline_library.dart';
import 'features/player/presentation/now_playing_sheet.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: LumaColors.background,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  runApp(const LumaApp());
}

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

class LumaHome extends StatefulWidget {
  const LumaHome({super.key});

  @override
  State<LumaHome> createState() => _LumaHomeState();
}

class _LumaHomeState extends State<LumaHome> {
  static const _native = MethodChannel('luma/native');
  final _player = AudioPlayer(userAgent: 'LumaMusic/0.5 Android');
  final _search = TextEditingController();
  final _client = http.Client();
  final _random = Random();
  final _libraryStore = LibraryStore();
  final _offlineLibrary = OfflineLibrary();

  String _baseUrl = '';
  String _message = 'Preparando tu música…';
  String _activeChip = 'Todo';
  String _lastDiscoverQuery = 'Bad Bunny';
  int _navIndex = 0;
  int _libraryIndex = 0;
  bool _loading = true;
  bool _loadingMoreDiscover = false;
  bool _shuffle = false;
  bool _repeat = false;
  bool _playerOpen = false;
  double _volume = .58;
  AudioSession? _audioSession;
  Track? _current;
  List<Track> _online = [];
  List<Track> _queue = [];
  final Set<String> _playedTrackIds = {};
  List<Track> _liked = [];
  List<Track> _recent = [];
  List<Track> _device = [];
  List<Track> _offline = [];
  List<Playlist> _playlists = [];
  String? _selectedPlaylistId;
  List<Map<String, dynamic>> _lyrics = [];

  @override
  void initState() {
    super.initState();
    _configurePlayer();
    _boot();
  }

  Future<void> _configurePlayer() async {
    final session = await AudioSession.instance;
    _audioSession = session;
    await session.configure(const AudioSessionConfiguration.music());
    await _player.setVolume(_volume);
    _player.playerStateStream.listen((state) {
      if (!mounted) {
        return;
      }
      if (state.processingState == ProcessingState.completed) {
        if (_repeat) {
          _player.seek(Duration.zero);
          _player.play();
        } else {
          _step(1);
        }
      }
      setState(() {});
    });
    _player.errorStream.listen((error) {
      if (!mounted) return;
      setState(
        () => _message =
            'No se pudo reproducir esta versión. Prueba otra canción.',
      );
    });
  }

  Future<void> _boot() async {
    await _loadSaved();
    for (var attempt = 0; attempt < 40; attempt++) {
      final port = await _native.invokeMethod<int>('getServerPort') ?? 0;
      if (port > 0) {
        _baseUrl = 'http://127.0.0.1:$port';
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    if (_baseUrl.isEmpty) {
      if (mounted) {
        setState(() {
          _loading = false;
          _message = 'El servicio de música no pudo iniciar.';
        });
      }
      return;
    }
    await _searchOnline(_recent.firstOrNull?.artist ?? 'Bad Bunny');
  }

  Future<void> _loadSaved() async {
    final snapshot = await _libraryStore.load();
    _liked = snapshot.liked;
    _recent = snapshot.recent;
    _playedTrackIds.addAll(_recent.map((track) => track.id));
    _playlists = snapshot.playlists;
    _offline = await _offlineLibrary.load();
    _volume = snapshot.volume;
    await _player.setVolume(_volume);
    if (mounted) setState(() {});
  }

  Future<void> _saveLibrary() async {
    await _libraryStore.save(
      liked: _liked,
      recent: _recent,
      playlists: _playlists,
    );
  }

  Future<void> _setVolume(double value) async {
    final safeValue = value.clamp(0.0, 1.0).toDouble();
    setState(() => _volume = safeValue);
    await _player.setVolume(safeValue);
    await _libraryStore.saveVolume(safeValue);
  }

  Future<void> _searchOnline(String query) async {
    if (_baseUrl.isEmpty || query.trim().isEmpty) return;
    setState(() {
      _loading = true;
      _message = 'Buscando música…';
    });
    try {
      final tracks = await LumaApi(_client, _baseUrl).search(query);
      if (!mounted) return;
      setState(() {
        _lastDiscoverQuery = query.trim();
        _online = tracks;
        _queue = tracks;
        _current ??= tracks.firstOrNull;
        _loading = false;
        _message = tracks.isEmpty
            ? 'No encontramos canciones para “$query”.'
            : '';
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _message = 'No se pudo cargar música. Revisa tu conexión.';
        });
      }
    }
  }

  Future<void> _loadMoreDiscover() => _fetchMoreDiscover();

  Future<void> _fetchMoreDiscover({bool autoplay = false}) async {
    if (_loadingMoreDiscover) return;
    final seed = _current ?? _recent.firstOrNull ?? _online.firstOrNull;
    if (seed == null) return _searchOnline(_lastDiscoverQuery);
    _loadingMoreDiscover = true;
    setState(() {
      _loading = true;
      _message = 'Buscando algo distinto para tu mezcla…';
    });
    try {
      final incoming =
          (await LumaApi(_client, _baseUrl).recommend(
                seed: seed,
                excluded: [..._online, ..._recent],
                excludedIds: _playedTrackIds,
              ))
              .where(
                (track) =>
                    !_playedTrackIds.contains(track.id) &&
                    !_online.any((existing) => existing.id == track.id),
              )
              .toList();
      if (!mounted) return;
      final retained = _online.where(
        (track) =>
            track.id == _current?.id || !_playedTrackIds.contains(track.id),
      );
      final updatedQueue = <Track>[];
      for (final track in [...retained, ...incoming]) {
        if (updatedQueue.every((existing) => existing.id != track.id)) {
          updatedQueue.add(track);
        }
      }
      final nextTrack = updatedQueue
          .where((track) => !_playedTrackIds.contains(track.id))
          .firstOrNull;
      setState(() {
        _online = updatedQueue.take(72).toList();
        _queue = _online;
        _loading = false;
        _message = incoming.isEmpty
            ? 'No encontramos más canciones nuevas todavía. Cambia de estilo para renovar la mezcla.'
            : '';
      });
      if (autoplay && nextTrack != null) await _play(nextTrack, _online);
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _message = 'No pudimos cargar más música por ahora.';
        });
      }
    } finally {
      _loadingMoreDiscover = false;
    }
  }

  Future<void> _loadDevice() async {
    setState(() {
      _loading = true;
      _message = 'Leyendo canciones del teléfono…';
    });
    try {
      final result =
          await _native.invokeMethod<List<dynamic>>('loadLibrary') ?? [];
      final tracks = result
          .map((item) => Track.fromJson(Map<String, dynamic>.from(item as Map)))
          .toList();
      if (mounted) {
        setState(() {
          _device = tracks;
          _loading = false;
          _message = tracks.isEmpty
              ? 'No hay música guardada en este teléfono.'
              : '';
        });
      }
    } on PlatformException catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _message = error.message ?? 'No se pudo leer la música del teléfono.';
        });
      }
    }
  }

  Future<void> _saveOffline(Track track) async {
    if (track.isLocal || _baseUrl.isEmpty) return;
    setState(
      () => _message = 'Guardando ${track.title} para escuchar sin conexión…',
    );
    try {
      final saved = await _offlineLibrary.download(
        track: track,
        baseUrl: _baseUrl,
        client: _client,
      );
      if (!mounted) return;
      setState(() {
        _offline = [saved, ..._offline.where((item) => item.id != saved.id)];
        _message = '${track.title} está lista sin conexión.';
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _message = 'No se pudo guardar esta canción. Revisa la conexión y el espacio disponible.',
        );
      }
    }
  }

  Future<void> _toggleOffline(Track track) async {
    if (_offline.any((item) => item.id == track.id)) {
      await _removeOffline(track);
      return;
    }
    if (track.isLocal) return;
    await _saveOffline(track);
  }

  Future<void> _removeOffline(Track track) async {
    final saved = _offline.where((item) => item.id == track.id).firstOrNull;
    if (saved == null) return;
    await _offlineLibrary.remove(saved);
    if (mounted) {
      setState(() {
        _offline.removeWhere((item) => item.id == track.id);
        _message = '${track.title} se eliminó de las descargas.';
      });
    }
  }

  Track _resolvePlayableTrack(Track requested) => requested.isLocal
      ? requested
      : _offline.where((item) => item.id == requested.id).firstOrNull ??
            requested;

  Future<void> _play(Track track, List<Track> queue) async {
    final playable = _resolvePlayableTrack(track);
    _playedTrackIds.add(playable.id);
    setState(() {
      _current = playable;
      _queue = List.of(queue);
      _lyrics = [];
      _message = 'Preparando ${playable.title}…';
    });
    _recent = [
      playable,
      ..._recent.where((item) => item.id != playable.id),
    ].take(100).toList();
    _saveLibrary();
    try {
      final session = _audioSession ?? await AudioSession.instance;
      if (!await session.setActive(true)) {
        throw StateError('Android no concedió el foco de audio');
      }
      final uri = playable.isLocal
          ? playable.uri
          : '$_baseUrl/stream?id=${Uri.encodeQueryComponent(playable.id)}';
      await _player.setAudioSource(AudioSource.uri(Uri.parse(uri)));
      await _player.setVolume(_volume);
      _player.play();
      if (mounted) setState(() => _message = '');
    } catch (_) {
      if (mounted) {
        setState(
          () => _message = 'El audio no pudo abrirse. Intenta otra versión.',
        );
      }
    }
  }

  Future<void> _togglePlayback() async {
    if (_current == null) return;
    if (_player.playing) {
      await _player.pause();
    } else if (_player.processingState == ProcessingState.idle) {
      await _play(_current!, _queue.isEmpty ? _visibleTracks : _queue);
    } else {
      final session = _audioSession ?? await AudioSession.instance;
      if (await session.setActive(true)) {
        _player.play();
      } else if (mounted) {
        setState(
          () => _message = 'Android bloqueó la salida de audio. Revisa el volumen multimedia.',
        );
      }
    }
  }

  void _step(int direction) {
    if (_current == null) return;
    if (direction < 0) {
      if (_queue.isEmpty) return;
      final currentIndex = _queue.indexWhere((item) => item.id == _current!.id);
      final previousIndex = (currentIndex - 1 + _queue.length) % _queue.length;
      unawaited(_play(_queue[previousIndex], _queue));
      return;
    }

    final unseen = _queue
        .where((track) => !_playedTrackIds.contains(track.id))
        .toList();
    if (unseen.isEmpty) {
      unawaited(_fetchMoreDiscover(autoplay: true));
      return;
    }
    final next = _shuffle
        ? unseen[_random.nextInt(unseen.length)]
        : unseen.first;
    unawaited(_play(next, _queue));
  }

  void _toggleLike(Track track) {
    setState(() {
      if (_liked.any((item) => item.id == track.id)) {
        _liked.removeWhere((item) => item.id == track.id);
      } else {
        _liked.insert(0, track);
      }
    });
    _saveLibrary();
  }

  bool _isLiked(Track track) => _liked.any((item) => item.id == track.id);

  Playlist? get _selectedPlaylist => _playlists
      .where((playlist) => playlist.id == _selectedPlaylistId)
      .firstOrNull;

  Future<void> _createPlaylist({Track? firstTrack}) async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Nueva playlist'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 60,
          textInputAction: TextInputAction.done,
          onSubmitted: (value) => Navigator.pop(context, value),
          decoration: const InputDecoration(hintText: 'Ej. Viaje de noche'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Crear'),
          ),
        ],
      ),
    );
    controller.dispose();
    final cleanName = name?.trim() ?? '';
    if (cleanName.isEmpty || !mounted) return;
    final playlist = Playlist(
      id: '${DateTime.now().microsecondsSinceEpoch}-${cleanName.hashCode}',
      name: cleanName.substring(0, min(60, cleanName.length)),
      tracks: firstTrack == null ? const [] : [firstTrack],
      createdAt: DateTime.now(),
    );
    setState(() {
      _playlists = [..._playlists, playlist];
      _selectedPlaylistId = playlist.id;
      _navIndex = 2;
    });
    await _saveLibrary();
  }

  Future<void> _addToPlaylist(Playlist playlist, Track track) async {
    setState(() {
      _playlists = _playlists.map((item) {
        if (item.id != playlist.id ||
            item.tracks.any((saved) => saved.id == track.id)) {
          return item;
        }
        return item.copyWith(tracks: [...item.tracks, track]);
      }).toList();
    });
    await _saveLibrary();
  }

  Future<void> _saveCollectionOffline(List<Track> tracks, String label) async {
    if (tracks.isEmpty || _baseUrl.isEmpty) return;
    setState(() => _message = 'Guardando $label sin conexión…');
    try {
      var completed = 0;
      var updated = List<Track>.of(_offline);
      for (final track in tracks) {
        if (!track.isLocal && !updated.any((item) => item.id == track.id)) {
          final saved = await _offlineLibrary.download(
            track: track,
            baseUrl: _baseUrl,
            client: _client,
          );
          updated = [saved, ...updated];
        }
        completed += 1;
        if (mounted) {
          setState(
            () => _message = 'Guardando $label · $completed/${tracks.length}',
          );
        }
      }
      if (!mounted) return;
      setState(() {
        _offline = updated;
        _message = '$label está disponible sin conexión.';
      });
    } catch (_) {
      if (mounted) {
        setState(() => _message = 'No se pudo terminar la descarga de $label.');
      }
    }
  }

  Future<void> _showTrackActions(Track track) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
          child: Wrap(
            children: [
              ListTile(
                leading: Icon(
                  _offline.any((item) => item.id == track.id)
                      ? Icons.download_done_rounded
                      : Icons.download_for_offline_outlined,
                ),
                title: Text(
                  _offline.any((item) => item.id == track.id)
                      ? 'Eliminar descarga'
                      : 'Guardar sin conexión',
                ),
                onTap:
                    track.isLocal &&
                        !_offline.any((item) => item.id == track.id)
                    ? null
                    : () {
                        Navigator.pop(sheetContext);
                        _toggleOffline(track);
                      },
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.playlist_add_rounded),
                title: const Text('Nueva playlist'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _createPlaylist(firstTrack: track);
                },
              ),
              for (final playlist in _playlists)
                ListTile(
                  leading: const Icon(Icons.queue_music_rounded),
                  title: Text(playlist.name),
                  subtitle: Text('${playlist.tracks.length} canciones'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _addToPlaylist(playlist, track);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _loadLyrics() async {
    final track = _current;
    if (track == null || track.isLocal || _lyrics.isNotEmpty) return;
    try {
      final lines = await LumaApi(_client, _baseUrl).lyrics(track);
      if (mounted && _current?.id == track.id) {
        setState(() => _lyrics = lines);
      }
    } catch (_) {}
  }

  List<Track> get _visibleTracks {
    if (_navIndex == 2) {
      final playlist = _selectedPlaylist;
      if (playlist != null) return playlist.tracks;
      if (_libraryIndex == 0) return _liked;
      if (_libraryIndex == 1) return _recent;
      if (_libraryIndex == 2) return _offline;
      return _device;
    }
    return _online;
  }

  void _changeNav(int value) {
    setState(() {
      _navIndex = value;
      _message = '';
    });
    if (value != 2 && _baseUrl.isNotEmpty) {
      _searchOnline(
        value == 1 && _search.text.trim().isNotEmpty
            ? _search.text
            : _lastDiscoverQuery,
      );
    }
    if (value == 2 && _libraryIndex == 3 && _device.isEmpty) _loadDevice();
  }

  @override
  void dispose() {
    _client.close();
    _search.dispose();
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final transitionDuration = LumaMotion.duration(context, LumaMotion.ui);
    return Scaffold(
      extendBody: true,
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(1.1, -.9),
            radius: 1.15,
            colors: [Color(0x2422D3EE), LumaColors.background],
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: AnimatedSwitcher(
            duration: transitionDuration,
            switchInCurve: LumaMotion.enterCurve,
            switchOutCurve: LumaMotion.exitCurve,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(.025, 0),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            ),
            child: _navIndex == 0
                ? _homeView()
                : _navIndex == 1
                ? _exploreView()
                : _libraryView(),
          ),
        ),
      ),
      bottomNavigationBar: _bottomArea(),
    );
  }

  Widget _topBar({String? title}) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 10, 16, 12),
    child: Row(
      children: [
        const _LumaMark(size: 40),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            title ?? 'LUMA',
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w900,
              letterSpacing: 4,
            ),
          ),
        ),
        _circleButton(Icons.cast_rounded, () {}),
        const SizedBox(width: 8),
        _circleButton(Icons.search_rounded, () => _changeNav(1)),
      ],
    ),
  );

  Widget _homeView() => CustomScrollView(
    key: const ValueKey('home'),
    slivers: [
      SliverToBoxAdapter(child: _topBar()),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 150),
        sliver: SliverList(
          delegate: SliverChildListDelegate([
            Text(
              _recent.isEmpty ? 'Tu música, a tu ritmo.' : 'Qué bueno verte.',
              style: const TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.w800,
                letterSpacing: -1.2,
              ),
            ),
            const SizedBox(height: 17),
            _chips(),
            const SizedBox(height: 24),
            if (_current != null) _hero(_current!),
            const SizedBox(height: 30),
            _sectionTitle('Escucha de nuevo', action: 'VER TODO'),
            const SizedBox(height: 14),
            _horizontalCards(
              _recent.isEmpty
                  ? _online.take(8).toList()
                  : _recent.take(8).toList(),
            ),
            const SizedBox(height: 32),
            _sectionTitle(
              'Selección Luma',
              subtitle: 'Canciones encontradas para ti',
            ),
            const SizedBox(height: 12),
            if (_loading)
              const _LoadingRows()
            else
              ..._animatedTrackTiles(_online.take(8).toList()),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: _loading ? null : _loadMoreDiscover,
              icon: const Icon(Icons.auto_awesome_rounded),
              label: const Text('Cargar música nueva'),
            ),
            if (_message.isNotEmpty) _messageBox(),
          ]),
        ),
      ),
    ],
  );

  Widget _chips() {
    const chips = [
      'Todo',
      'Para ti',
      'Pop',
      'Urbano',
      'R&B',
      'Electrónica',
      'Indie',
      'Relax',
      'Workout',
    ];
    return SizedBox(
      height: 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: chips.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, index) {
          final chip = chips[index];
          final selected = chip == _activeChip;
          return ChoiceChip(
            label: Text(chip),
            selected: selected,
            onSelected: (_) {
              setState(() => _activeChip = chip);
              if (chip != 'Todo') {
                _searchOnline(
                  {
                        'Para ti': _recent.firstOrNull?.artist ?? 'pop',
                        'Pop': 'pop music',
                        'Urbano': 'latin urbano music',
                        'R&B': 'r&b music',
                        'Electrónica': 'electronic music',
                        'Indie': 'indie music',
                        'Relax': 'chill music',
                        'Workout': 'workout music',
                      }[chip] ??
                      _lastDiscoverQuery,
                );
              }
            },
            selectedColor: LumaColors.lime,
            backgroundColor: Colors.white.withValues(alpha: .06),
            side: BorderSide(
              color: selected ? LumaColors.lime : Colors.white12,
            ),
            labelStyle: TextStyle(
              color: selected ? Colors.black : LumaColors.ink,
              fontWeight: FontWeight.w700,
            ),
            showCheckmark: false,
          );
        },
      ),
    );
  }

  Widget _hero(Track track) => GestureDetector(
    onTap: () => _openPlayer(),
    child: Container(
      height: 230,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: LumaColors.cyan.withValues(alpha: .28)),
        gradient: const LinearGradient(
          colors: [Color(0xFF152C33), Color(0xFF111315)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -30,
            top: -35,
            child: Container(
              width: 220,
              height: 220,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: LumaColors.violet.withValues(alpha: .12),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                Hero(
                  tag: 'cover-${track.id}',
                  child: _cover(track, 150, radius: 20),
                ),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Text(
                        'SEGUIR ESCUCHANDO',
                        style: TextStyle(
                          color: LumaColors.cyan,
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.5,
                        ),
                      ),
                      const SizedBox(height: 9),
                      Text(
                        track.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          height: 1.05,
                          letterSpacing: -.7,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        track.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: LumaColors.muted,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Wrap(
                        spacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          FilledButton.icon(
                            onPressed: () => _player.playing
                                ? _player.pause()
                                : _play(
                                    track,
                                    _queue.isEmpty ? _online : _queue,
                                  ),
                            icon: Icon(
                              _player.playing
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              size: 20,
                            ),
                            label: Text(
                              _player.playing ? 'Pausar' : 'Escuchar',
                            ),
                            style: FilledButton.styleFrom(
                              backgroundColor: LumaColors.lime,
                              foregroundColor: Colors.black,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                              ),
                              visualDensity: VisualDensity.compact,
                              textStyle: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => _toggleLike(track),
                            icon: Icon(
                              _isLiked(track)
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                              color: _isLiked(track)
                                  ? LumaColors.lime
                                  : Colors.white,
                            ),
                          ),
                          IconButton(
                            tooltip: _offline.any((item) => item.id == track.id)
                                ? 'Eliminar descarga'
                                : 'Guardar sin conexión',
                            onPressed:
                                track.isLocal &&
                                    !_offline.any((item) => item.id == track.id)
                                ? null
                                : () => _toggleOffline(track),
                            icon: Icon(
                              _offline.any((item) => item.id == track.id)
                                  ? Icons.download_done_rounded
                                  : Icons.download_for_offline_outlined,
                              color: _offline.any((item) => item.id == track.id)
                                  ? LumaColors.lime
                                  : Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _horizontalCards(List<Track> tracks) => SizedBox(
    height: 184,
    child: tracks.isEmpty
        ? const Center(
            child: Text(
              'Empieza a escuchar y aparecerán aquí.',
              style: TextStyle(color: LumaColors.muted),
            ),
          )
        : ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: tracks.length,
            separatorBuilder: (_, _) => const SizedBox(width: 13),
            itemBuilder: (_, index) {
              final track = tracks[index];
              return _StaggerReveal(
                index: index,
                child: SizedBox(
                  width: 132,
                  child: _PressScale(
                    onTap: () => _play(track, tracks),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Stack(
                          children: [
                            _cover(track, 132, radius: 17),
                            Positioned(
                              right: 7,
                              bottom: 7,
                              child: Container(
                                width: 35,
                                height: 35,
                                decoration: const BoxDecoration(
                                  color: LumaColors.lime,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.play_arrow_rounded,
                                  color: Colors.black,
                                  size: 22,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 9),
                        Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          track.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: LumaColors.muted,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
  );

  Widget _exploreView() => CustomScrollView(
    key: const ValueKey('explore'),
    slivers: [
      SliverToBoxAdapter(child: _topBar(title: 'EXPLORAR')),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 150),
        sliver: SliverList(
          delegate: SliverChildListDelegate([
            const Text(
              'Encuentra tu próxima canción.',
              style: TextStyle(
                fontSize: 31,
                fontWeight: FontWeight.w800,
                letterSpacing: -1.2,
              ),
            ),
            const SizedBox(height: 18),
            TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              onSubmitted: _searchOnline,
              decoration: InputDecoration(
                hintText: 'Canciones, artistas o álbumes',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.arrow_forward_rounded),
                  onPressed: () => _searchOnline(_search.text),
                ),
                filled: true,
                fillColor: LumaColors.surfaceRaised,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: const BorderSide(color: LumaColors.lime),
                ),
              ),
            ),
            const SizedBox(height: 28),
            _sectionTitle(
              _search.text.isEmpty ? 'Explora por estilo' : 'Resultados',
            ),
            const SizedBox(height: 14),
            if (_search.text.isEmpty) _genreGrid(),
            if (_loading)
              const _LoadingRows()
            else
              ..._animatedTrackTiles(_online),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: _loading ? null : _loadMoreDiscover,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Cargar más música'),
            ),
            if (_message.isNotEmpty) _messageBox(),
          ]),
        ),
      ),
    ],
  );

  Widget _genreGrid() {
    final genres = [
      ('Pop latino', LumaColors.pink),
      ('R&B', LumaColors.violet),
      ('Electrónica', LumaColors.cyan),
      ('Indie', LumaColors.lime),
      ('Urbano', Color(0xFFFFA35C)),
      ('Rock alternativo', Color(0xFF65C7A9)),
      ('Lo-fi', Color(0xFF9EA8FF)),
      ('Entrenamiento', Color(0xFFFF6B91)),
    ];
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        childAspectRatio: 2.05,
        mainAxisSpacing: 11,
        crossAxisSpacing: 11,
      ),
      itemCount: genres.length,
      itemBuilder: (_, index) => InkWell(
        onTap: () {
          _search.text = genres[index].$1;
          _searchOnline(genres[index].$1);
        },
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: LinearGradient(
              colors: [
                genres[index].$2.withValues(alpha: .7),
                LumaColors.surface,
              ],
            ),
          ),
          child: Align(
            alignment: Alignment.bottomLeft,
            child: Text(
              genres[index].$1,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
          ),
        ),
      ),
    );
  }

  Widget _libraryView() => CustomScrollView(
    key: const ValueKey('library'),
    slivers: [
      SliverToBoxAdapter(child: _topBar(title: 'TU BIBLIOTECA')),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 150),
        sliver: SliverList(
          delegate: SliverChildListDelegate([
            const Text(
              'Tu música.',
              style: TextStyle(
                fontSize: 34,
                fontWeight: FontWeight.w800,
                letterSpacing: -1.4,
              ),
            ),
            const SizedBox(height: 17),
            _playlistShelf(),
            const SizedBox(height: 20),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              child: SegmentedButton<int>(
                segments: const [
                  ButtonSegment(
                    value: 0,
                    label: Text('Favoritas'),
                    icon: Icon(Icons.favorite_rounded),
                  ),
                  ButtonSegment(
                    value: 1,
                    label: Text('Recientes'),
                    icon: Icon(Icons.history_rounded),
                  ),
                  ButtonSegment(
                    value: 2,
                    label: Text('Offline'),
                    icon: Icon(Icons.download_for_offline_rounded),
                  ),
                  ButtonSegment(
                    value: 3,
                    label: Text('Teléfono'),
                    icon: Icon(Icons.phone_android_rounded),
                  ),
                ],
                selected: {_libraryIndex},
                onSelectionChanged: (value) {
                  setState(() {
                    _libraryIndex = value.first;
                    _selectedPlaylistId = null;
                    _message = '';
                  });
                  if (_libraryIndex == 3 && _device.isEmpty) _loadDevice();
                },
                showSelectedIcon: false,
                style: ButtonStyle(
                  backgroundColor: WidgetStateProperty.resolveWith(
                    (states) => states.contains(WidgetState.selected)
                        ? LumaColors.lime
                        : LumaColors.surfaceRaised,
                  ),
                  foregroundColor: WidgetStateProperty.resolveWith(
                    (states) => states.contains(WidgetState.selected)
                        ? Colors.black
                        : LumaColors.ink,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 26),
            _sectionTitle(
              _selectedPlaylist?.name ??
                  [
                    'Canciones que te gustan',
                    'Vuelve a escucharlas',
                    'Listas sin conexión',
                    'En este teléfono',
                  ][_libraryIndex],
              subtitle: '${_visibleTracks.length} canciones',
            ),
            if (_selectedPlaylist != null || _libraryIndex == 0)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: OutlinedButton.icon(
                  onPressed: () => _saveCollectionOffline(
                    _selectedPlaylist?.tracks ?? _liked,
                    _selectedPlaylist?.name ?? 'Tus favoritas',
                  ),
                  icon: const Icon(Icons.download_for_offline_rounded),
                  label: Text(
                    _selectedPlaylist == null
                        ? 'Guardar favoritas sin conexión'
                        : 'Guardar playlist sin conexión',
                  ),
                ),
              ),
            const SizedBox(height: 12),
            if (_loading)
              const _LoadingRows()
            else
              ..._animatedTrackTiles(_visibleTracks),
            if (!_loading && _visibleTracks.isEmpty) _emptyLibrary(),
            if (_message.isNotEmpty) _messageBox(),
          ]),
        ),
      ),
    ],
  );

  Iterable<Widget> _animatedTrackTiles(List<Track> tracks) sync* {
    for (var index = 0; index < tracks.length; index++) {
      yield _StaggerReveal(
        index: index,
        child: _trackTile(tracks[index], tracks),
      );
    }
  }

  Widget _playlistShelf() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          const Expanded(
            child: Text(
              'Playlists',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
          ),
          TextButton.icon(
            onPressed: _createPlaylist,
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Nueva'),
          ),
        ],
      ),
      SizedBox(
        height: 48,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: const Text('Favoritas'),
                selected: _selectedPlaylistId == null && _libraryIndex == 0,
                onSelected: (_) => setState(() {
                  _selectedPlaylistId = null;
                  _libraryIndex = 0;
                }),
              ),
            ),
            for (final playlist in _playlists)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text('${playlist.name} · ${playlist.tracks.length}'),
                  selected: _selectedPlaylistId == playlist.id,
                  onSelected: (_) => setState(() {
                    _selectedPlaylistId = playlist.id;
                    _libraryIndex = 0;
                  }),
                ),
              ),
          ],
        ),
      ),
    ],
  );

  Widget _trackTile(Track track, List<Track> queue) => ListTile(
    contentPadding: const EdgeInsets.symmetric(vertical: 5),
    onTap: () => _play(track, queue),
    leading: _cover(track, 58, radius: 11),
    title: Text(
      track.title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
    ),
    subtitle: Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(
        track.artist,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: LumaColors.muted, fontSize: 12),
      ),
    ),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          onPressed: () => _toggleLike(track),
          icon: Icon(
            _isLiked(track)
                ? Icons.favorite_rounded
                : Icons.favorite_border_rounded,
            color: _isLiked(track) ? LumaColors.lime : LumaColors.muted,
            size: 21,
          ),
        ),
        IconButton(
          tooltip: track.isLocal
              ? 'Ya está en el teléfono'
              : _offline.any((item) => item.id == track.id)
              ? 'Eliminar descarga'
              : 'Guardar sin conexión',
          onPressed:
              track.isLocal && !_offline.any((item) => item.id == track.id)
              ? null
              : () => _toggleOffline(track),
          icon: Icon(
            _offline.any((item) => item.id == track.id)
                ? Icons.download_done_rounded
                : Icons.download_for_offline_outlined,
            color: _offline.any((item) => item.id == track.id)
                ? LumaColors.lime
                : LumaColors.muted,
            size: 21,
          ),
        ),
        IconButton(
          tooltip: 'Más acciones',
          onPressed: () => _showTrackActions(track),
          icon: const Icon(
            Icons.more_vert_rounded,
            color: LumaColors.muted,
            size: 20,
          ),
        ),
      ],
    ),
  );

  Widget _sectionTitle(String title, {String? subtitle, String? action}) => Row(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 23,
                fontWeight: FontWeight.w800,
                letterSpacing: -.6,
              ),
            ),
            if (subtitle != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  subtitle,
                  style: const TextStyle(color: LumaColors.muted, fontSize: 12),
                ),
              ),
          ],
        ),
      ),
      if (action != null)
        Text(
          action,
          style: const TextStyle(
            color: LumaColors.cyan,
            fontSize: 10,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.2,
          ),
        ),
    ],
  );

  Widget _messageBox() => Padding(
    padding: const EdgeInsets.only(top: 18),
    child: Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: LumaColors.surfaceRaised,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(_message, style: const TextStyle(color: LumaColors.muted)),
    ),
  );

  Widget _emptyLibrary() => Padding(
    padding: const EdgeInsets.symmetric(vertical: 50),
    child: Column(
      children: [
        const Icon(
          Icons.library_music_outlined,
          size: 48,
          color: LumaColors.muted,
        ),
        const SizedBox(height: 12),
        const Text(
          'Todavía no hay canciones aquí.',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          _libraryIndex == 3
              ? 'Concede acceso para leer el audio guardado.'
              : _libraryIndex == 2
              ? 'Descarga favoritas desde su menú para escucharlas sin datos.'
              : 'Escucha y guarda canciones para crear tu colección.',
          textAlign: TextAlign.center,
          style: const TextStyle(color: LumaColors.muted, fontSize: 12),
        ),
        if (_libraryIndex == 3)
          TextButton(onPressed: _loadDevice, child: const Text('Actualizar')),
      ],
    ),
  );

  Widget _cover(Track track, double size, {double radius = 12}) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: Container(
      width: size,
      height: size,
      color: const Color(0xFF1C2224),
      child: track.cover.isEmpty
          ? const Icon(Icons.music_note_rounded, color: LumaColors.cyan)
          : Image.network(
              track.cover,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) =>
                  const Icon(Icons.music_note_rounded, color: LumaColors.cyan),
            ),
    ),
  );

  Widget _circleButton(IconData icon, VoidCallback onPressed) =>
      IconButton.filledTonal(
        onPressed: onPressed,
        icon: Icon(icon, size: 20),
        style: IconButton.styleFrom(
          backgroundColor: Colors.white.withValues(alpha: .06),
          foregroundColor: LumaColors.ink,
        ),
      );

  Widget _bottomArea() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (_current != null) _miniPlayer(),
      NavigationBar(
        height: 70,
        selectedIndex: _navIndex,
        onDestinationSelected: _changeNav,
        backgroundColor: const Color(0xF70D0C16),
        indicatorColor: Colors.transparent,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded, color: LumaColors.lime),
            label: 'Inicio',
          ),
          NavigationDestination(
            icon: Icon(Icons.explore_outlined),
            selectedIcon: Icon(Icons.explore_rounded, color: LumaColors.lime),
            label: 'Explorar',
          ),
          NavigationDestination(
            icon: Icon(Icons.library_music_outlined),
            selectedIcon: Icon(
              Icons.library_music_rounded,
              color: LumaColors.lime,
            ),
            label: 'Biblioteca',
          ),
        ],
      ),
    ],
  );

  Widget _miniPlayer() {
    final track = _current!;
    return Container(
      height: 70,
      margin: const EdgeInsets.fromLTRB(8, 0, 8, 2),
      decoration: BoxDecoration(
        color: const Color(0xF211252B),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: LumaColors.cyan.withValues(alpha: .28)),
      ),
      child: Row(
        children: [
          const SizedBox(width: 7),
          _cover(track, 54, radius: 10),
          const SizedBox(width: 11),
          Expanded(
            child: InkWell(
              onTap: _openPlayer,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    track.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: LumaColors.muted,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            onPressed: () => _toggleLike(track),
            icon: Icon(
              _isLiked(track)
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              color: _isLiked(track) ? LumaColors.lime : Colors.white,
            ),
          ),
          IconButton(
            onPressed: () => _openPlayer(lyrics: true),
            tooltip: 'Letra',
            icon: const Icon(Icons.lyrics_outlined, color: LumaColors.cyan),
          ),
          IconButton.filled(
            onPressed: _togglePlayback,
            style: IconButton.styleFrom(
              backgroundColor: LumaColors.lime,
              foregroundColor: Colors.black,
            ),
            icon: Icon(
              _player.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
    );
  }

  Future<void> _openPlayer({bool lyrics = false}) async {
    if (_current == null || _playerOpen) return;
    _playerOpen = true;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => NowPlayingSheet(
        player: _player,
        track: () => _current!,
        liked: () => _isLiked(_current!),
        onLike: () => _toggleLike(_current!),
        onPrevious: () => _step(-1),
        onNext: () => _step(1),
        shuffle: () => _shuffle,
        repeat: () => _repeat,
        onShuffle: () => setState(() => _shuffle = !_shuffle),
        onRepeat: () {
          setState(() => _repeat = !_repeat);
          _player.setLoopMode(_repeat ? LoopMode.one : LoopMode.off);
        },
        lyrics: () => _lyrics,
        loadLyrics: _loadLyrics,
        volume: () => _volume,
        onVolume: _setVolume,
        initialLyrics: lyrics,
      ),
    );
    _playerOpen = false;
  }
}

class _StaggerReveal extends StatefulWidget {
  final int index;
  final Widget child;

  const _StaggerReveal({required this.index, required this.child});

  @override
  State<_StaggerReveal> createState() => _StaggerRevealState();
}

class _StaggerRevealState extends State<_StaggerReveal> {
  Timer? _timer;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(
      Duration(
        milliseconds: min(widget.index, 7) * LumaMotion.stagger.inMilliseconds,
      ),
      () {
        if (mounted) setState(() => _visible = true);
      },
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    return AnimatedSlide(
      offset: _visible ? Offset.zero : const Offset(0, .025),
      duration: LumaMotion.duration(context, LumaMotion.ui),
      curve: LumaMotion.enterCurve,
      child: AnimatedOpacity(
        opacity: _visible ? 1 : 0,
        duration: LumaMotion.duration(context, LumaMotion.ui),
        curve: LumaMotion.enterCurve,
        child: widget.child,
      ),
    );
  }
}

class _PressScale extends StatefulWidget {
  final VoidCallback onTap;
  final Widget child;

  const _PressScale({required this.onTap, required this.child});

  @override
  State<_PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<_PressScale> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: widget.onTap,
    onTapDown: (_) => setState(() => _pressed = true),
    onTapCancel: () => setState(() => _pressed = false),
    onTapUp: (_) => setState(() => _pressed = false),
    child: AnimatedScale(
      scale: _pressed ? .965 : 1,
      duration: LumaMotion.duration(context, LumaMotion.press),
      curve: LumaMotion.enterCurve,
      child: widget.child,
    ),
  );
}

class _LumaMark extends StatelessWidget {
  final double size;
  const _LumaMark({required this.size});

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: const BoxDecoration(
      color: LumaColors.lime,
      shape: BoxShape.circle,
    ),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        _bar(size * .24),
        const SizedBox(width: 3),
        _bar(size * .46),
        const SizedBox(width: 3),
        _bar(size * .33),
      ],
    ),
  );

  Widget _bar(double height) => Container(
    width: 3.5,
    height: height,
    margin: EdgeInsets.only(bottom: size * .22),
    decoration: BoxDecoration(
      color: LumaColors.background,
      borderRadius: BorderRadius.circular(4),
    ),
  );
}

class _LoadingRows extends StatelessWidget {
  const _LoadingRows();

  @override
  Widget build(BuildContext context) => Column(
    children: List.generate(
      4,
      (index) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                color: Colors.white10,
                borderRadius: BorderRadius.circular(11),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    height: 11,
                    width: double.infinity,
                    color: Colors.white10,
                  ),
                  const SizedBox(height: 9),
                  Container(height: 9, width: 130, color: Colors.white10),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
