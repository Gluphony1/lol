import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

class LumaColors {
  static const background = Color(0xFF08090A);
  static const surface = Color(0xFF111315);
  static const surfaceRaised = Color(0xFF171A1C);
  static const ink = Color(0xFFF7F8F3);
  static const muted = Color(0xFF92989A);
  static const lime = Color(0xFFD7FF3F);
  static const cyan = Color(0xFF8EE7FB);
  static const violet = Color(0xFF8B5CF6);
  static const pink = Color(0xFFFF5CA8);
}

class LumaApp extends StatelessWidget {
  const LumaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Luma Music',
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: LumaColors.background,
        colorScheme: const ColorScheme.dark(
          primary: LumaColors.lime,
          secondary: LumaColors.cyan,
          surface: LumaColors.surface,
        ),
        useMaterial3: true,
        fontFamily: 'Roboto',
        splashColor: LumaColors.lime.withValues(alpha: .12),
      ),
      home: const LumaHome(),
    );
  }
}

class Track {
  final String id;
  final String title;
  final String artist;
  final String album;
  final String cover;
  final String source;
  final String uri;
  final int durationSeconds;

  const Track({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.cover,
    required this.source,
    required this.uri,
    required this.durationSeconds,
  });

  bool get isLocal => source == 'device' || id.startsWith('local:');

  factory Track.fromJson(Map<String, dynamic> json) {
    final id = '${json['videoId'] ?? json['id'] ?? ''}';
    return Track(
      id: id,
      title: '${json['title'] ?? 'Sin título'}',
      artist: '${json['artist'] ?? 'Artista desconocido'}'.replaceAll(
        '<unknown>',
        'Artista desconocido',
      ),
      album: '${json['album'] ?? ''}',
      cover:
          '${json['cover'] ?? (id.length == 11 ? 'https://i.ytimg.com/vi/$id/hqdefault.jpg' : '')}',
      source: '${json['source'] ?? 'online'}',
      uri: '${json['uri'] ?? ''}',
      durationSeconds: (json['durationSeconds'] as num?)?.round() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
    'videoId': id,
    'title': title,
    'artist': artist,
    'album': album,
    'cover': cover,
    'source': source,
    'uri': uri,
    'durationSeconds': durationSeconds,
  };
}

class LumaHome extends StatefulWidget {
  const LumaHome({super.key});

  @override
  State<LumaHome> createState() => _LumaHomeState();
}

class _LumaHomeState extends State<LumaHome> {
  static const _native = MethodChannel('luma/native');
  final _player = AudioPlayer(userAgent: 'LumaMusic/0.4 Android');
  final _search = TextEditingController();
  final _client = http.Client();
  final _random = Random();

  String _baseUrl = '';
  String _message = 'Preparando tu música…';
  String _activeChip = 'Todo';
  int _navIndex = 0;
  int _libraryIndex = 0;
  bool _loading = true;
  bool _shuffle = false;
  bool _repeat = false;
  bool _playerOpen = false;
  double _volume = .58;
  AudioSession? _audioSession;
  Track? _current;
  List<Track> _online = [];
  List<Track> _queue = [];
  List<Track> _liked = [];
  List<Track> _recent = [];
  List<Track> _device = [];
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
      if (!mounted) return;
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
    final prefs = await SharedPreferences.getInstance();
    List<Track> read(String key) {
      try {
        final decoded =
            jsonDecode(prefs.getString(key) ?? '[]') as List<dynamic>;
        return decoded
            .map(
              (item) => Track.fromJson(Map<String, dynamic>.from(item as Map)),
            )
            .toList();
      } catch (_) {
        return [];
      }
    }

    _liked = read('luma-flutter-liked');
    _recent = read('luma-flutter-recent');
    _volume = (prefs.getDouble('luma-flutter-volume') ?? .58)
        .clamp(0.0, 1.0)
        .toDouble();
    await _player.setVolume(_volume);
    if (mounted) setState(() {});
  }

  Future<void> _saveLibrary() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'luma-flutter-liked',
      jsonEncode(_liked.map((item) => item.toJson()).toList()),
    );
    await prefs.setString(
      'luma-flutter-recent',
      jsonEncode(_recent.map((item) => item.toJson()).toList()),
    );
  }

  Future<void> _setVolume(double value) async {
    final safeValue = value.clamp(0.0, 1.0).toDouble();
    setState(() => _volume = safeValue);
    await _player.setVolume(safeValue);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('luma-flutter-volume', safeValue);
  }

  Future<void> _searchOnline(String query) async {
    if (_baseUrl.isEmpty || query.trim().isEmpty) return;
    setState(() {
      _loading = true;
      _message = 'Buscando música…';
    });
    try {
      final uri = Uri.parse('$_baseUrl/search')
          .replace(queryParameters: {'q': query.trim()});
      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 30));
      final data =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      if (response.statusCode != 200) {
        throw Exception(data['error'] ?? 'Error de búsqueda');
      }
      final tracks = (data['tracks'] as List<dynamic>? ?? [])
          .map((item) => Track.fromJson(Map<String, dynamic>.from(item as Map)))
          .toList();
      if (!mounted) return;
      setState(() {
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

  Future<void> _play(Track track, List<Track> queue) async {
    setState(() {
      _current = track;
      _queue = List.of(queue);
      _lyrics = [];
      _message = 'Preparando ${track.title}…';
    });
    _recent = [
      track,
      ..._recent.where((item) => item.id != track.id),
    ].take(100).toList();
    _saveLibrary();
    try {
      final session = _audioSession ?? await AudioSession.instance;
      if (!await session.setActive(true)) {
        throw StateError('Android no concedió el foco de audio');
      }
      final uri = track.isLocal
          ? track.uri
          : '$_baseUrl/stream?id=${Uri.encodeQueryComponent(track.id)}';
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
    if (_current == null || _queue.isEmpty) return;
    final currentIndex = _queue.indexWhere((item) => item.id == _current!.id);
    final nextIndex = _shuffle && direction > 0
        ? _random.nextInt(_queue.length)
        : (currentIndex + direction + _queue.length) % _queue.length;
    _play(_queue[nextIndex], _queue);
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

  Future<void> _loadLyrics() async {
    final track = _current;
    if (track == null || track.isLocal || _lyrics.isNotEmpty) return;
    try {
      final uri = Uri.parse('$_baseUrl/lyrics').replace(
        queryParameters: {
          'id': track.id,
          'title': track.title,
          'artist': track.artist,
          'duration': '${track.durationSeconds}',
        },
      );
      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 20));
      final data =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      if (mounted && _current?.id == track.id) {
        setState(
          () => _lyrics = (data['lines'] as List<dynamic>? ?? [])
              .map((line) => Map<String, dynamic>.from(line as Map))
              .toList(),
        );
      }
    } catch (_) {}
  }

  List<Track> get _visibleTracks {
    if (_navIndex == 2) {
      if (_libraryIndex == 0) return _liked;
      if (_libraryIndex == 1) return _recent;
      return _device;
    }
    return _online;
  }

  void _changeNav(int value) {
    setState(() {
      _navIndex = value;
      _message = '';
    });
    if (value == 2 && _libraryIndex == 2 && _device.isEmpty) _loadDevice();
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
            duration: const Duration(milliseconds: 380),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(.045, 0),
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
            if (_message.isNotEmpty) _messageBox(),
          ]),
        ),
      ),
    ],
  );

  Widget _chips() {
    const chips = ['Todo', 'Nuevos', 'Para ti', 'Relax'];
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
                    'Nuevos': 'new music',
                    'Para ti': _recent.firstOrNull?.artist ?? 'pop',
                    'Relax': 'chill music',
                  }[chip]!,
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
            SegmentedButton<int>(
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
                  label: Text('Teléfono'),
                  icon: Icon(Icons.phone_android_rounded),
                ),
              ],
              selected: {_libraryIndex},
              onSelectionChanged: (value) {
                setState(() {
                  _libraryIndex = value.first;
                  _message = '';
                });
                if (_libraryIndex == 2 && _device.isEmpty) _loadDevice();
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
            const SizedBox(height: 26),
            _sectionTitle(
              [
                'Canciones que te gustan',
                'Vuelve a escucharlas',
                'En este teléfono',
              ][_libraryIndex],
              subtitle: '${_visibleTracks.length} canciones',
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
        const Icon(Icons.more_vert_rounded, color: LumaColors.muted, size: 20),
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
          _libraryIndex == 2
              ? 'Concede acceso para leer el audio guardado.'
              : 'Escucha y guarda canciones para crear tu colección.',
          textAlign: TextAlign.center,
          style: const TextStyle(color: LumaColors.muted, fontSize: 12),
        ),
        if (_libraryIndex == 2)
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

  Future<void> _openPlayer() async {
    if (_current == null || _playerOpen) return;
    _playerOpen = true;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _NowPlaying(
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
      ),
    );
    _playerOpen = false;
  }
}

class _NowPlaying extends StatefulWidget {
  final AudioPlayer player;
  final Track Function() track;
  final bool Function() liked;
  final VoidCallback onLike;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final bool Function() shuffle;
  final bool Function() repeat;
  final VoidCallback onShuffle;
  final VoidCallback onRepeat;
  final List<Map<String, dynamic>> Function() lyrics;
  final Future<void> Function() loadLyrics;
  final double Function() volume;
  final ValueChanged<double> onVolume;

  const _NowPlaying({
    required this.player,
    required this.track,
    required this.liked,
    required this.onLike,
    required this.onPrevious,
    required this.onNext,
    required this.shuffle,
    required this.repeat,
    required this.onShuffle,
    required this.onRepeat,
    required this.lyrics,
    required this.loadLyrics,
    required this.volume,
    required this.onVolume,
  });

  @override
  State<_NowPlaying> createState() => _NowPlayingState();
}

class _NowPlayingState extends State<_NowPlaying> {
  bool showLyrics = false;

  @override
  Widget build(BuildContext context) {
    return StatefulBuilder(
      builder: (context, refresh) {
        final track = widget.track();
        return Container(
          height: MediaQuery.sizeOf(context).height,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xFF15343D),
                Color(0xFF171624),
                LumaColors.background,
              ],
            ),
          ),
          child: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final compact = constraints.maxHeight < 720;
                final coverSize = min(
                  MediaQuery.sizeOf(context).width - 44,
                  compact ? constraints.maxHeight * .40 : 390,
                ).toDouble();
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(22, 8, 22, 22),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          IconButton(
                            onPressed: () => Navigator.pop(context),
                            icon: const Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 31,
                            ),
                          ),
                          const Expanded(
                            child: Column(
                              children: [
                                Text(
                                  'REPRODUCIENDO',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 1.6,
                                  ),
                                ),
                                Text(
                                  'Luma Music',
                                  style: TextStyle(
                                    color: LumaColors.muted,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () {},
                            icon: const Icon(Icons.more_vert_rounded),
                          ),
                        ],
                      ),
                      SizedBox(height: compact ? 8 : 24),
                      Hero(
                        tag: 'cover-${track.id}',
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(28),
                          child: Container(
                            width: coverSize,
                            height: coverSize,
                            color: LumaColors.surface,
                            child: track.cover.isEmpty
                                ? const Icon(
                                    Icons.music_note_rounded,
                                    size: 70,
                                    color: LumaColors.cyan,
                                  )
                                : Image.network(track.cover, fit: BoxFit.cover),
                          ),
                        ),
                      ),
                      SizedBox(height: compact ? 12 : 24),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  track.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -.8,
                                  ),
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  track.artist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: LumaColors.muted,
                                    fontSize: 14,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () {
                              widget.onLike();
                              refresh(() {});
                            },
                            icon: Icon(
                              widget.liked()
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                              color: widget.liked()
                                  ? LumaColors.lime
                                  : Colors.white,
                              size: 27,
                            ),
                          ),
                        ],
                      ),
                      StreamBuilder<Duration>(
                        stream: widget.player.positionStream,
                        builder: (_, positionSnapshot) {
                          final position =
                              positionSnapshot.data ?? Duration.zero;
                          final duration =
                              widget.player.duration ??
                              Duration(seconds: track.durationSeconds);
                          final maxMs = max(
                            1,
                            duration.inMilliseconds,
                          ).toDouble();
                          return Column(
                            children: [
                              Slider(
                                value: min(
                                  position.inMilliseconds.toDouble(),
                                  maxMs,
                                ),
                                max: maxMs,
                                onChanged: (value) => widget.player.seek(
                                  Duration(milliseconds: value.round()),
                                ),
                                activeColor: LumaColors.lime,
                                inactiveColor: Colors.white24,
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                ),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      _formatDuration(position),
                                      style: const TextStyle(
                                        color: LumaColors.muted,
                                        fontSize: 10,
                                      ),
                                    ),
                                    Text(
                                      _formatDuration(duration),
                                      style: const TextStyle(
                                        color: LumaColors.muted,
                                        fontSize: 10,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 8),
                      StreamBuilder<PlayerState>(
                        stream: widget.player.playerStateStream,
                        builder: (_, snapshot) => Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            IconButton(
                              onPressed: () {
                                widget.onShuffle();
                                refresh(() {});
                              },
                              icon: Icon(
                                Icons.shuffle_rounded,
                                color: widget.shuffle()
                                    ? LumaColors.lime
                                    : LumaColors.muted,
                              ),
                            ),
                            IconButton(
                              onPressed: widget.onPrevious,
                              icon: const Icon(
                                Icons.skip_previous_rounded,
                                size: 37,
                              ),
                            ),
                            IconButton.filled(
                              onPressed: widget.player.playing
                                  ? widget.player.pause
                                  : widget.player.play,
                              style: IconButton.styleFrom(
                                backgroundColor: LumaColors.lime,
                                foregroundColor: Colors.black,
                                fixedSize: const Size(66, 66),
                              ),
                              icon: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 220),
                                transitionBuilder: (child, animation) =>
                                    ScaleTransition(
                                      scale: animation,
                                      child: child,
                                    ),
                                child: Icon(
                                  widget.player.playing
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                  key: ValueKey(widget.player.playing),
                                  size: 36,
                                ),
                              ),
                            ),
                            IconButton(
                              onPressed: widget.onNext,
                              icon: const Icon(
                                Icons.skip_next_rounded,
                                size: 37,
                              ),
                            ),
                            IconButton(
                              onPressed: () {
                                widget.onRepeat();
                                refresh(() {});
                              },
                              icon: Icon(
                                Icons.repeat_rounded,
                                color: widget.repeat()
                                    ? LumaColors.lime
                                    : LumaColors.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Icon(
                            widget.volume() == 0
                                ? Icons.volume_off_rounded
                                : Icons.volume_down_rounded,
                            size: 20,
                            color: LumaColors.muted,
                          ),
                          Expanded(
                            child: Slider(
                              value: widget.volume(),
                              min: 0,
                              max: 1,
                              onChanged: (value) {
                                widget.onVolume(value);
                                refresh(() {});
                              },
                              activeColor: LumaColors.cyan,
                              inactiveColor: Colors.white24,
                            ),
                          ),
                          SizedBox(
                            width: 42,
                            child: Text(
                              '${(widget.volume() * 100).round()}%',
                              textAlign: TextAlign.end,
                              style: const TextStyle(
                                color: LumaColors.muted,
                                fontSize: 11,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      if (!track.isLocal)
                        ExpansionTile(
                          onExpansionChanged: (open) {
                            showLyrics = open;
                            if (open) {
                              widget.loadLyrics().then((_) {
                                if (mounted) setState(() {});
                              });
                            }
                          },
                          tilePadding: EdgeInsets.zero,
                          childrenPadding: const EdgeInsets.only(bottom: 14),
                          title: const Text(
                            'Letra',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                          subtitle: const Text(
                            'SIGUE LA CANCIÓN',
                            style: TextStyle(
                              color: LumaColors.cyan,
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.2,
                            ),
                          ),
                          children: [
                            SizedBox(
                              height: 130,
                              child: widget.lyrics().isEmpty
                                  ? const Center(
                                      child: Text(
                                        'Buscando letra…',
                                        style: TextStyle(
                                          color: LumaColors.muted,
                                        ),
                                      ),
                                    )
                                  : ListView(
                                      children: widget
                                          .lyrics()
                                          .map(
                                            (line) => Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    vertical: 5,
                                                  ),
                                              child: Text(
                                                '${line['text'] ?? ''}',
                                                style: const TextStyle(
                                                  fontSize: 16,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                          )
                                          .toList(),
                                    ),
                            ),
                          ],
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        );
      },
    );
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
    _timer = Timer(Duration(milliseconds: min(widget.index, 7) * 42), () {
      if (mounted) setState(() => _visible = true);
    });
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
      offset: _visible ? Offset.zero : const Offset(0, .09),
      duration: const Duration(milliseconds: 390),
      curve: Curves.easeOutCubic,
      child: AnimatedOpacity(
        opacity: _visible ? 1 : 0,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOut,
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
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOutCubic,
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

String _formatDuration(Duration value) {
  final minutes = value.inMinutes;
  final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '$minutes:$seconds';
}
