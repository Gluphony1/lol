import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:math';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:app_links/app_links.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/models/track.dart';
import '../../../core/models/lyric_line.dart';
import '../../../core/models/playlist.dart';
import '../../../core/di/providers.dart';
import '../../../core/layout/window_size_class.dart';
import '../../../core/theme/luma_theme.dart';
import '../../../core/theme/artwork_accent.dart';
import '../../account/data/account_repository.dart';
import '../../account/data/profile_sync_repository.dart';
import '../../catalog/data/luma_api.dart';
import '../../catalog/domain/catalog_details.dart';
import '../../catalog/domain/search_result.dart';
import '../../catalog/domain/spotify_catalog.dart';
import '../../catalog/presentation/spotify_artist_screen.dart';
import '../../library/data/library_store.dart';
import '../../library/data/playlist_import_repository.dart';
import '../../library/presentation/track_cover.dart';
import '../../library/presentation/track_row_tile.dart';
import '../../local_audio/data/local_audio_repository.dart';
import '../../offline/application/offline_library_controller.dart';
import '../../player/data/audio_playback_service.dart';
import '../../player/data/listening_room_repository.dart';
import '../../player/domain/listening_room.dart';
import '../../player/data/luma_audio_handler.dart';
import '../../player/presentation/now_playing_sheet.dart';
import '../../player/presentation/queue_sheet.dart';
import '../../sharing/data/luma_share_links.dart';

enum _DeviceTrackSort { title, modified, manual }

enum _LibraryTrackSort { collection, title, artist, year, recent }

enum _LibrarySearchWithin { all, artist, year, genre }

typedef _CatalogRoute = ({
  SearchEntity entity,
  AlbumDetails? album,
  ArtistDetails? artist,
  int parentIndex,
  String? error,
});

typedef _NewPlaylistDraft = ({
  String name,
  int accentColorIndex,
  bool isPublic,
});

class _ListenTogetherViewState {
  const _ListenTogetherViewState({
    this.snapshot,
    this.roomCode,
    this.inviteLink,
    this.isHost = false,
    this.isBusy = false,
    this.message,
    this.error,
  });

  final ListeningRoomSnapshot? snapshot;
  final String? roomCode;
  final String? inviteLink;
  final bool isHost;
  final bool isBusy;
  final String? message;
  final String? error;
}

const _profileAvatarChoices = <({String id, String label, String emoji})>[
  (id: 'initials', label: 'Initials', emoji: ''),
  (id: 'fox', label: 'Fox', emoji: '🦊'),
  (id: 'bear', label: 'Bear', emoji: '🐻'),
  (id: 'panda', label: 'Panda', emoji: '🐼'),
  (id: 'frog', label: 'Frog', emoji: '🐸'),
  (id: 'cat', label: 'Cat', emoji: '🐱'),
  (id: 'rabbit', label: 'Rabbit', emoji: '🐰'),
  (id: 'penguin', label: 'Penguin', emoji: '🐧'),
];

class LumaHome extends ConsumerStatefulWidget {
  const LumaHome({
    super.key,
    required this.artworkAccent,
    required this.onArtworkAccentChanged,
  });

  final ValueListenable<Color> artworkAccent;
  final ValueChanged<Color> onArtworkAccentChanged;

  @override
  ConsumerState<LumaHome> createState() => _LumaHomeState();
}

class _LumaHomeState extends ConsumerState<LumaHome>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  static const _native = MethodChannel('luma/native');
  static const _searchDebounce = Duration(milliseconds: 280);
  static const _searchHints = <String>[
    'Find a song or artist',
    'Search albums',
    'Try a track title',
  ];
  final _search = SearchController();
  final FocusNode _searchBarFocusNode = FocusNode();
  final ValueNotifier<String> _searchHint = ValueNotifier<String>(
    _searchHints.first,
  );
  final _libraryTrackSearch = TextEditingController();
  final _exploreScrollController = ScrollController();
  final _libraryScrollController = ScrollController();
  final _libraryRowsStartKey = GlobalKey();
  final _libraryRowsEndKey = GlobalKey();
  double? _libraryRowsStartOffset;
  double? _libraryRowsEndOffset;
  bool _showLibraryLetterRail = false;
  bool _searchBarFocused = false;
  bool _libraryScrubCheckQueued = false;
  int _libraryScrubGeneration = 0;
  final Map<String, GlobalKey> _libraryTrackKeys = {};
  Timer? _libraryScrubHintTimer;
  Timer? _searchHintTimer;
  int _searchHintIndex = 0;
  String _lastHapticSearchText = '';
  late final AnimationController _navigationTransitionController;
  final _random = Random();
  final Map<String, SearchBundle> _searchSuggestionCache = {};
  final Map<String, Future<SearchBundle>> _searchSuggestionRequests = {};
  final Set<String> _warmedAudioTrackIds = {};
  final Set<String> _warmingAudioTrackIds = {};
  final Set<String> _systemArtworkRequests = {};
  Track? _pendingAudioWarmup;
  bool _audioWarmupRunning = false;
  StreamSubscription<void>? _playerStateSubscription;
  StreamSubscription<PlayerException>? _playerErrorSubscription;
  StreamSubscription<Duration>? _playbackPositionSubscription;
  StreamSubscription<Uri>? _appLinkSubscription;
  late final ListeningRoomRepository _listeningRoomRepository;
  final ValueNotifier<_ListenTogetherViewState> _listenTogetherView =
      ValueNotifier(const _ListenTogetherViewState());
  Timer? _listeningRoomTimer;
  DateTime? _lastListeningRoomParticipantPing;
  bool _listeningRoomRequestInFlight = false;
  bool _listenTogetherSheetOpen = false;
  bool _playerConfigured = false;
  String? _joiningListeningRoomCode;
  DateTime? _lastListeningRoomHostSync;
  Future<void> _librarySaveTail = Future<void>.value();
  bool _libraryLoaded = false;

  AudioPlaybackService get _playback => ref.read(audioPlaybackServiceProvider);
  LumaAudioHandler get _audioHandler => ref.read(lumaAudioHandlerProvider);
  AudioPlayer get _player => _playback.player;
  http.Client get _client => ref.read(httpClientProvider);
  LibraryStore get _libraryStore => ref.read(libraryStoreProvider);
  List<Track> get _offline => switch (ref.read(offlineTracksProvider)) {
    AsyncData(:final value) => value,
    _ => const <Track>[],
  };

  String _baseUrl = '';
  String _message = 'Getting your library ready…';
  String _activeChip = 'Todo';
  String _lastDiscoverQuery = 'popular music';
  String? _activeGenre;
  String? _activeGenreParams;
  List<Track> _genreTracks = [];
  bool _genreLoading = false;
  bool _genreCanLoadMore = true;
  int _genrePage = 0;
  int _genreRequestId = 0;
  int _lastGenreAutoLoadCount = -1;
  int _artistRotation = 0;
  bool _browseRecentCompact = false;
  bool _browseRecentShuffled = false;
  bool _uiPreferencesLoaded = false;
  bool _dynamicArtworkColorEnabled = true;
  SeekBarStyle _seekBarStyle = SeekBarStyle.line;
  bool _segmentedCrossfadeEnabled = true;
  int _searchRequestId = 0;
  int _searchSuggestionGeneration = 0;
  int _activeSuggestionGeneration = 0;
  String? _activeSuggestionQuery;
  bool _preserveSearchQueryOnClose = false;
  int _navIndex = 0;
  double _compactNavDragDistance = 0;
  double _navigationTransitionDirection = 1;
  int _libraryIndex = 0;
  String _libraryTrackQuery = '';
  _LibraryTrackSort _libraryTrackSort = _LibraryTrackSort.collection;
  _LibrarySearchWithin _librarySearchWithin = _LibrarySearchWithin.all;
  String? _libraryScrubLetter;
  String? _lastLibraryScrubLetter;
  bool _loading = true;
  bool _loadingMoreDiscover = false;
  bool _loadingRecommendations = false;
  bool _maintenanceMode = false;
  String _maintenanceMessage =
      'Luma is in maintenance. Downloaded and local music remain available.';
  bool _recommendationRefreshPending = false;
  bool _advanceWhenBufferReady = false;
  bool _shuffle = false;
  bool _repeat = false;
  bool _djMixEnabled = false;
  bool _djMixPreparing = false;
  bool _djMixStarting = false;
  bool _handlingCompletedState = false;
  int _djTransitionGeneration = 0;
  bool _playerOpen = false;
  double _miniPlayerDragDistance = 0;
  bool _profileSwitching = false;
  String _switchingProfileName = '';
  String _switchingProfileAvatar = '';
  String _switchingProfileAccent = '#6f66df';
  double _volume = .58;
  String _profileName = 'Luma listener';
  String _profileAvatar = '';
  String _profileAccent = '#6f66df';
  bool? _publicProfileEnabled;
  GoogleAccountSession? _googleAccount;
  String? _accountError;
  String? _cloudProfileId;
  String _playCountDeviceId = '';
  List<ListenerProfile> _listenerProfiles = [];
  List<Map<String, dynamic>> _listeningHistory = [];
  List<Map<String, dynamic>> _communityPlaylists = [];
  List<Map<String, dynamic>> _communityShelfItems = [];
  bool _communityShelfLoading = false;
  String? _communityShelfError;
  bool _accountBusy = false;
  Timer? _cloudSaveTimer;
  Timer? _cloudRefreshTimer;
  bool _cloudRefreshBusy = false;
  Track? _current;
  String? _artworkThemeTrackKey;
  int _artworkThemeGeneration = 0;
  final Map<String, Color> _artworkAccentCache = {};
  final Map<String, Future<Color?>> _catalogColorRequests = {};
  String? _preparingTrackId;
  List<Track> _online = [];
  List<SearchEntity> _searchArtists = [];
  List<SearchEntity> _searchAlbums = [];
  List<Track> _suggestedTracks = [];
  List<Track> _queueRecommendations = [];
  String? _queueRecommendationsKey;
  List<Track> _queue = [];
  int _queueIndex = -1;
  final ValueNotifier<QueueSnapshot> _queueSnapshot =
      ValueNotifier<QueueSnapshot>(
        const QueueSnapshot(
          current: null,
          queue: <Track>[],
          currentIndex: -1,
          recent: <Track>[],
        ),
      );
  int _recommendationRequestId = 0;
  Timer? _recommendationRefreshTimer;
  Timer? _maintenanceTimer;
  final Set<String> _playedTrackIds = {};
  final Set<String> _artworkBackfillRequests = {};
  Map<String, int> _dismissedRecommendationAt = {};
  List<Track> _liked = [];
  Set<String> _removedLikedIds = {};
  Map<String, Map<String, dynamic>> _likedChanges = {};
  List<Track> _recent = [];
  List<Track> _browseRecentTracks = [];
  String _browseRecentSourceKey = '';
  List<String> _recentSearches = [];
  List<Track> _device = [];
  _DeviceTrackSort _deviceSort = _DeviceTrackSort.title;
  bool _deviceLoaded = false;
  List<Playlist> _playlists = [];
  Set<String> _followedArtistKeys = {};
  Set<String> _removedPlaylistIds = {};
  String? _selectedPlaylistId;
  List<LyricLine> _lyrics = [];
  bool _lyricsLoading = false;
  String? _lyricsError;
  String? _lyricsTrackId;
  int _lyricsRequestGeneration = 0;
  SearchEntity? _catalogEntity;
  AlbumDetails? _albumDetails;
  ArtistDetails? _artistDetails;
  bool _catalogLoading = false;
  String? _catalogError;
  int _catalogParentIndex = 0;
  final List<_CatalogRoute> _catalogHistory = [];

  @override
  void initState() {
    super.initState();
    _searchBarFocusNode.addListener(_handleSearchBarFocusChange);
    _listeningRoomRepository = ListeningRoomRepository(
      ref.read(accountRepositoryProvider),
    );
    _appLinkSubscription = AppLinks().uriLinkStream.listen(
      _handleLumaAppLink,
      onError: (Object error) => developer.log(
        'Listen Together link could not be read.',
        name: 'luma.listen_together',
        error: error,
      ),
    );
    _navigationTransitionController = AnimationController(
      vsync: this,
      duration: LumaMotion.ui,
      value: 1,
    );
    WidgetsBinding.instance.addObserver(this);
    _searchHintTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (!mounted ||
          !_search.isAttached ||
          _search.isOpen ||
          _search.text.isNotEmpty) {
        return;
      }
      _searchHintIndex = (_searchHintIndex + 1) % _searchHints.length;
      _searchHint.value = _searchHints[_searchHintIndex];
    });
    _exploreScrollController.addListener(_onExploreScroll);
    _libraryScrollController.addListener(_updateLibraryScrubberVisibility);
    _audioHandler.bind(
      playback: _playback,
      onPrevious: () => _step(-1),
      onNext: () => _step(1),
    );
    _configurePlayer();
    _boot();
  }

  void _handleSearchBarFocusChange() {
    if (!mounted) return;
    setState(() => _searchBarFocused = _searchBarFocusNode.hasFocus);
  }

  void _onExploreScroll() {
    if (!_exploreScrollController.hasClients ||
        _navIndex != 1 ||
        _activeGenre == null ||
        !_genreCanLoadMore ||
        _genreLoading ||
        _loadingMoreDiscover) {
      return;
    }
    final position = _exploreScrollController.position;
    if (position.extentAfter > 420 ||
        _lastGenreAutoLoadCount == _genreTracks.length) {
      return;
    }
    _lastGenreAutoLoadCount = _genreTracks.length;
    unawaited(_fetchMoreDiscover(maxAppends: 12));
  }

  void _updateLibraryScrubberVisibility() {
    if (!_libraryScrollController.hasClients) {
      _libraryRowsStartOffset = null;
      _libraryRowsEndOffset = null;
      if (_showLibraryLetterRail && mounted) {
        setState(() => _showLibraryLetterRail = false);
      }
      return;
    }
    final position = _libraryScrollController.position;
    final startContext = _libraryRowsStartKey.currentContext;
    if (startContext != null && startContext.mounted) {
      final renderObject = startContext.findRenderObject();
      if (renderObject != null && renderObject.attached) {
        _libraryRowsStartOffset = RenderAbstractViewport.of(renderObject)
            .getOffsetToReveal(renderObject, 0)
            .offset;
      }
    }
    final endContext = _libraryRowsEndKey.currentContext;
    _libraryRowsEndOffset = null;
    if (endContext != null && endContext.mounted) {
      final renderObject = endContext.findRenderObject();
      if (renderObject != null && renderObject.attached) {
        _libraryRowsEndOffset = RenderAbstractViewport.of(renderObject)
            .getOffsetToReveal(renderObject, 1)
            .offset;
      }
    }
    final isDeviceLibrary = _selectedPlaylistId == null && _libraryIndex == 3;
    final sectionedByTitle = isDeviceLibrary
        ? _deviceSort == _DeviceTrackSort.title
        : _libraryTrackSort == _LibraryTrackSort.title;
    final eligible =
        _navIndex == 2 && sectionedByTitle && _visibleTracks.isNotEmpty;
    final startOffset = _libraryRowsStartOffset;
    final endOffset = _libraryRowsEndOffset;
    final shouldShow =
        eligible &&
        startOffset != null &&
        endOffset != null &&
        position.pixels + position.viewportDimension >= startOffset &&
        position.pixels <= endOffset;
    if (shouldShow != _showLibraryLetterRail && mounted) {
      setState(() => _showLibraryLetterRail = shouldShow);
    }
  }

  void _scheduleLibraryScrubberVisibilityCheck() {
    if (_libraryScrubCheckQueued) return;
    _libraryScrubCheckQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _libraryScrubCheckQueued = false;
      if (mounted) _updateLibraryScrubberVisibility();
    });
  }

  void _resetLibraryScrubberState() {
    _libraryScrubGeneration++;
    _libraryScrubHintTimer?.cancel();
    _libraryScrubHintTimer = null;
    _lastLibraryScrubLetter = null;
    _libraryScrubLetter = null;
    _libraryRowsStartOffset = null;
    _libraryRowsEndOffset = null;
    _showLibraryLetterRail = false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      // Persist queue/current locally as soon as Android backgrounds the app;
      // cloud sync is deliberately not required for an offline session.
      if (_libraryLoaded) unawaited(_saveLibrary(syncCloud: false));
      return;
    }
    if (_googleAccount == null) return;
    unawaited(_refreshCloudLibrary());
    final sync = ref.read(profileSyncRepositoryProvider);
    unawaited(sync.flushPending());
    unawaited(sync.flushPendingReports());
    unawaited(sync.flushPendingPlaylistActions());
  }

  Future<void> _configurePlayer() async {
    await _playback.configure(volume: _volume);
    _playerConfigured = true;
    _playerStateSubscription = _playback.stateChanges.listen((_) {
      if (_listenTogetherView.value.isHost) {
        unawaited(_syncHostListeningRoom(force: true));
      }
      if (!mounted) {
        return;
      }
      final processingState = _playback.activeProcessingState;
      if (processingState != ProcessingState.completed) {
        _handlingCompletedState = false;
      } else {
        // Replacing a completed source stops the standby player first. That
        // emits a state notification while the old primary is still complete;
        // guard the callback so one completion cannot skip multiple tracks.
        if (_playback.isTransitioning ||
            _djMixStarting ||
            _handlingCompletedState) {
          return;
        }
        _handlingCompletedState = true;
        if (_repeat) {
          unawaited(_restartRepeatedTrack());
        } else {
          _step(1);
        }
      }
      setState(() {});
    });
    _playbackPositionSubscription = _playback.positionStream.listen((_) {
      _handleDjMixPosition();
    });
    _playerErrorSubscription = _playback.errorChanges.listen((error) {
      if (!mounted) return;
      setState(
        () => _message =
            'This version could not be played. Try another recording.',
      );
    });
  }

  Future<void> _restartRepeatedTrack() async {
    try {
      await _playback.seek(Duration.zero);
      await _playback.play();
      _handlingCompletedState = false;
    } catch (_) {
      // Keep the completion guard set; repeated completed events should not
      // spin if Android rejects the restart.
    }
  }

  Future<void> _boot() async {
    await _loadUiPreferences();
    if (!mounted) return;
    final profileSync = ref.read(profileSyncRepositoryProvider);
    profileSync.watchForConnection();
    unawaited(profileSync.flushPendingReports());
    unawaited(profileSync.flushPendingPlaylistActions());
    _playCountDeviceId = await ref.read(accountRepositoryProvider).deviceId();
    await _loadSaved();
    await _maybeShowReleaseNotes();
    unawaited(_refreshMaintenanceState());
    _maintenanceTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => unawaited(_refreshMaintenanceState()),
    );
    unawaited(_restoreCloudAccount());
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
          _message = 'The music service could not start.';
        });
      }
      return;
    }
    unawaited(_refreshCommunityPlaylistShelf());
    await _searchOnline(_recent.firstOrNull?.artist ?? 'popular music');
    unawaited(_loadPersonalizedRecommendations(force: true));
    unawaited(_ensureQueueBuffer());
  }

  Future<void> _loadUiPreferences() async {
    final preferences = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _dynamicArtworkColorEnabled =
          preferences.getBool('luma-ui-dynamic-artwork-color') ?? true;
      final savedSeekBarStyle = preferences.getString('luma-ui-seek-bar-style');
      _seekBarStyle = SeekBarStyle.values.firstWhere(
        (style) => style.name == savedSeekBarStyle,
        orElse: () => preferences.getBool('luma-ui-waveform-scrubber') == true
            ? SeekBarStyle.bars
            : SeekBarStyle.line,
      );
      _segmentedCrossfadeEnabled =
          preferences.getBool('luma-ui-segmented-crossfade') ?? true;
      _browseRecentCompact =
          preferences.getBool('luma-ui-browse-recent-compact') ?? false;
      _followedArtistKeys =
          preferences.getStringList('luma-followed-artists')?.toSet() ?? {};
      _uiPreferencesLoaded = true;
    });
    _artworkThemeTrackKey = null;
    _scheduleArtworkThemeUpdate();
  }

  Future<void> _setDynamicArtworkColorEnabled(bool enabled) async {
    setState(() => _dynamicArtworkColorEnabled = enabled);
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool('luma-ui-dynamic-artwork-color', enabled);
    if (!mounted) return;
    _artworkThemeTrackKey = null;
    _scheduleArtworkThemeUpdate();
  }

  Future<void> _setSeekBarStyle(SeekBarStyle style) async {
    setState(() => _seekBarStyle = style);
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString('luma-ui-seek-bar-style', style.name);
    await preferences.setBool(
      'luma-ui-waveform-scrubber',
      style == SeekBarStyle.bars,
    );
  }

  Future<void> _setBrowseRecentCompactEnabled(bool enabled) async {
    setState(() => _browseRecentCompact = enabled);
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool('luma-ui-browse-recent-compact', enabled);
  }

  Future<void> _setSegmentedCrossfadeEnabled(bool enabled) async {
    setState(() => _segmentedCrossfadeEnabled = enabled);
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool('luma-ui-segmented-crossfade', enabled);
  }

  String _artistFollowKey(ArtistDetails artist) => artist.id.trim().isNotEmpty
      ? artist.id.trim()
      : artist.name.trim().toLowerCase();

  Future<void> _toggleFollowArtist(ArtistDetails artist) async {
    final key = _artistFollowKey(artist);
    if (key.isEmpty) return;
    final following = !_followedArtistKeys.contains(key);
    setState(() {
      if (following) {
        _followedArtistKeys.add(key);
      } else {
        _followedArtistKeys.remove(key);
      }
      _message = following
          ? 'Following ${artist.name} on this device.'
          : 'Unfollowed ${artist.name}.';
    });
    final preferences = await SharedPreferences.getInstance();
    await preferences.setStringList(
      'luma-followed-artists',
      _followedArtistKeys.toList(growable: false),
    );
  }

  void _handleSearchTyping(String value) {
    if (value == _lastHapticSearchText) return;
    _lastHapticSearchText = value;
    if (value.isNotEmpty) unawaited(HapticFeedback.lightImpact());
  }

  Future<void> _maybeShowReleaseNotes() async {
    if (!mounted) return;
    final preferences = await SharedPreferences.getInstance();
    const key = 'luma-release-seen:0.6.63';
    if (preferences.getBool(key) == true || !mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Text('What’s new in Luma'),
        content: const Text(
          'Playlist imports now continue through available source pages and show which songs matched, were skipped, or could not be reached.',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    await preferences.setBool(key, true);
  }

  Future<void> _refreshMaintenanceState() async {
    try {
      final state = await ref.read(accountRepositoryProvider).systemStatus();
      if (!mounted) return;
      final enabled = state['enabled'] == true;
      final message = '${state['message'] ?? _maintenanceMessage}'.trim();
      if (enabled != _maintenanceMode || message != _maintenanceMessage) {
        setState(() {
          _maintenanceMode = enabled;
          _maintenanceMessage = message;
        });
      }
    } catch (_) {
      // Keep downloaded and local playback available if the status request fails.
    }
  }

  Future<void> _loadSaved() async {
    final accountRepository = ref.read(accountRepositoryProvider);
    _cloudProfileId = await accountRepository.activeProfileId();
    final snapshot = await _libraryStore.load(profileId: _cloudProfileId);
    _liked = snapshot.liked;
    _removedLikedIds = snapshot.removedLikedIds;
    _likedChanges = snapshot.likedChanges;
    _recent = _recentFromHistory(snapshot.listeningHistory, snapshot.recent);
    _updateBrowseRecentSelection(force: true);
    _recentSearches = snapshot.recentSearches;
    _listeningHistory = snapshot.listeningHistory;
    _profileName = snapshot.profileName;
    _profileAvatar = snapshot.profileAvatar;
    _profileAccent = snapshot.profileAccent;
    _publicProfileEnabled = snapshot.publicProfileEnabled;
    _dismissedRecommendationAt = Map.of(snapshot.dismissedRecommendationAt);
    _pruneDismissedRecommendations();
    _playedTrackIds.addAll(_recent.map((track) => track.id));
    _playedTrackIds.addAll(snapshot.playedIds);
    _playlists = snapshot.playlists;
    _removedPlaylistIds = snapshot.removedPlaylistIds;
    _playlists = _playlists
        .where((playlist) => !_removedPlaylistIds.contains(playlist.id))
        .toList(growable: false);
    final offlineTracks = await ref.read(offlineTracksProvider.future);
    final offlineById = {for (final track in offlineTracks) track.id: track};
    Track? restoreLocal(Track? track) {
      if (track?.source != 'offline') return track;
      return offlineById[track!.id];
    }

    var restoredCurrent = restoreLocal(snapshot.current);
    var restoredQueue = snapshot.queue
        .map((track) => restoreLocal(track))
        .whereType<Track>()
        .toList(growable: true);
    if (restoredCurrent?.isLocal == true) {
      restoredQueue.removeWhere(
        (track) => !track.isLocal || track.source != restoredCurrent!.source,
      );
      final currentIndex = restoredQueue.indexWhere(
        (track) => track.id == restoredCurrent!.id,
      );
      if (currentIndex < 0) {
        final insertion = snapshot.queueIndex.clamp(0, restoredQueue.length);
        restoredQueue.insert(insertion, restoredCurrent!);
      }
    } else if (restoredCurrent != null) {
      restoredQueue.removeWhere((track) => track.isLocal);
      if (restoredQueue.every((track) => track.id != restoredCurrent.id)) {
        final insertion = snapshot.queueIndex.clamp(0, restoredQueue.length);
        restoredQueue.insert(insertion, restoredCurrent);
      }
    }
    _queue = restoredQueue;
    _current = restoredCurrent;
    _queueIndex = _restoredQueueIndex(
      restoredQueue,
      snapshot.queueIndex,
      restoredCurrent,
    );
    _volume = snapshot.volume;
    await _playback.setVolume(_volume);
    _libraryLoaded = true;
    if (mounted) {
      setState(() {});
      _publishQueueSnapshot();
      if (_current?.isLocal == true) _ensureLocalQueueBuffer();
    }
  }

  Future<void> _saveLibrary({bool syncCloud = true}) async {
    final liked = List<Track>.of(_liked);
    final removedLikedIds = Set<String>.of(_removedLikedIds);
    final likedChanges = Map<String, Map<String, dynamic>>.from(
      _likedChanges.map((id, changes) => MapEntry(id, Map.of(changes))),
    );
    final recent = List<Track>.of(_recent);
    final recentSearches = List<String>.of(_recentSearches);
    final playlists = List<Playlist>.of(_playlists);
    final removedPlaylistIds = Set<String>.of(_removedPlaylistIds);
    final listeningHistory = _listeningHistory
        .map((entry) => Map<String, dynamic>.from(entry))
        .toList(growable: false);
    final queue = List<Track>.of(_queue);
    final queueIndex = _currentQueueIndex;
    final current = _current;
    final profileId = _cloudProfileId;
    final profileName = _profileName;
    final profileAvatar = _profileAvatar;
    final profileAccent = _profileAccent;
    final publicProfileEnabled = _publicProfileEnabled;
    final playedIds = Set<String>.of(_playedTrackIds);
    final dismissedRecommendationAt = Map<String, int>.of(
      _dismissedRecommendationAt,
    );
    final save = _librarySaveTail.then(
      (_) => _libraryStore.save(
        liked: liked,
        removedLikedIds: removedLikedIds,
        likedChanges: likedChanges,
        recent: recent,
        recentSearches: recentSearches,
        playlists: playlists,
        removedPlaylistIds: removedPlaylistIds,
        listeningHistory: listeningHistory,
        queue: queue,
        queueIndex: queueIndex,
        current: current,
        playedIds: playedIds,
        dismissedRecommendationAt: dismissedRecommendationAt,
        profileId: profileId,
        profileName: profileName,
        profileAvatar: profileAvatar,
        profileAccent: profileAccent,
        publicProfileEnabled: publicProfileEnabled,
      ),
    );
    _librarySaveTail = save.catchError((Object _) {});
    await save;
    if (syncCloud && profileId != null && _googleAccount != null) {
      final cloudSnapshot = _cloudSnapshot();
      _cloudSaveTimer?.cancel();
      _cloudSaveTimer = Timer(const Duration(milliseconds: 650), () {
        if (!mounted) return;
        final sync = ref.read(profileSyncRepositoryProvider);
        unawaited(sync.saveSnapshot(profileId, cloudSnapshot));
      });
    }
  }

  Map<String, dynamic> _cloudSnapshot() => ProfileSyncRepository.libraryPayload(
    liked: _liked,
    removedLikedIds: _removedLikedIds,
    likedChanges: _likedChanges,
    recent: _recent,
    playlists: _playlists,
    removedPlaylistIds: _removedPlaylistIds,
    listeningHistory: _listeningHistory,
    queue: _queue,
    queueIndex: _queueIndex,
    volume: _volume,
    profileName: _profileName,
    profileAccent: _profileAccent,
    publicProfileEnabled: _publicProfileEnabled,
    profileEmail: _googleAccount?.email,
    profileAvatar: _profileAvatar,
    current: _current,
  );

  List<Track> _recentFromHistory(
    List<Map<String, dynamic>> history,
    List<Track> fallback,
  ) {
    final ordered = [...history]
      ..sort((left, right) {
        final leftTime = (left['lastPlayed'] as num?)?.toInt() ?? 0;
        final rightTime = (right['lastPlayed'] as num?)?.toInt() ?? 0;
        return rightTime.compareTo(leftTime);
      });
    final byId = <String, Track>{};
    for (final item in ordered) {
      final rawTrack = item['track'];
      if (rawTrack is! Map) continue;
      final track = Track.fromJson(Map<String, dynamic>.from(rawTrack));
      if (track.id.isNotEmpty) byId.putIfAbsent(track.id, () => track);
    }
    for (final track in fallback) {
      if (track.id.isNotEmpty) byId.putIfAbsent(track.id, () => track);
    }
    return byId.values.take(100).toList();
  }

  void _updateBrowseRecentSelection({bool force = false}) {
    final ids =
        _recent
            .map((track) => track.id)
            .where((id) => id.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
    final sourceKey = ids.join('|');
    if (!force && sourceKey == _browseRecentSourceKey) return;
    _browseRecentSourceKey = sourceKey;
    final randomized = List<Track>.of(_recent)..shuffle(_random);
    _browseRecentTracks = randomized.take(8).toList(growable: false);
  }

  void _applyCloudSnapshot(Map<String, dynamic> snapshot) {
    final localPlaybackActive =
        _current?.isLocal == true || _queue.any((track) => track.isLocal);
    final removedLikedIds =
        (snapshot['removedLikedIds'] as List<dynamic>? ?? const [])
            .map((item) => '$item')
            .where((id) => id.isNotEmpty)
            .toSet();
    final likedChanges = (snapshot['likedChanges'] as Map? ?? const {}).map(
      (id, raw) => MapEntry(
        '$id',
        raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{},
      ),
    );
    final effectiveRemovedLikedIds = removedLikedIds
        .where((id) => likedChanges[id]?['liked'] != true)
        .toSet();
    final likedTracks = (snapshot['likedTracks'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => Track.fromJson(Map<String, dynamic>.from(item)))
        .where(
          (track) =>
              !track.isLocal &&
              !effectiveRemovedLikedIds.contains(track.id) &&
              likedChanges[track.id]?['liked'] != false,
        )
        .toList(growable: false);
    final recentTracks =
        (snapshot['playbackHistory'] as List<dynamic>? ?? const [])
            .whereType<Map>()
            .map((item) => Track.fromJson(Map<String, dynamic>.from(item)))
            .where((track) => !track.isLocal)
            .toList(growable: false);
    final history = (snapshot['listeningHistory'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    for (final item in _listeningHistory) {
      final rawTrack = item['track'];
      if (rawTrack is! Map) continue;
      final track = Track.fromJson(Map<String, dynamic>.from(rawTrack));
      if (track.isLocal) history.add(item);
    }
    history.sort((left, right) {
      final leftTime = (left['lastPlayed'] as num?)?.toInt() ?? 0;
      final rightTime = (right['lastPlayed'] as num?)?.toInt() ?? 0;
      return rightTime.compareTo(leftTime);
    });
    final orderedRecent = _recentFromHistory(history, [
      ..._recent.where((item) => item.isLocal),
      ...recentTracks,
    ]);
    final removedPlaylistIds = <String>{
      ..._removedPlaylistIds,
      ...((snapshot['removedPlaylistIds'] as List<dynamic>? ?? const [])
          .map((item) => '$item')
          .where((id) => id.isNotEmpty)),
    };
    final playlists = (snapshot['playlists'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => Playlist.fromJson(Map<String, dynamic>.from(item)))
        .where((playlist) => !removedPlaylistIds.contains(playlist.id))
        .toList(growable: false);
    final queue = (snapshot['upNext'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => Track.fromJson(Map<String, dynamic>.from(item)))
        .where((track) => !track.isLocal)
        .toList(growable: false);
    final currentValue = snapshot['current'];
    final cloudCurrent = currentValue is Map
        ? Track.fromJson(Map<String, dynamic>.from(currentValue))
        : null;
    final cloudQueueIndex = (snapshot['historyCursor'] as num?)?.toInt() ?? -1;
    setState(() {
      if (snapshot.containsKey('removedLikedIds')) {
        _removedLikedIds = effectiveRemovedLikedIds;
      }
      if (snapshot.containsKey('likedChanges')) _likedChanges = likedChanges;
      if (likedTracks.isNotEmpty || snapshot.containsKey('likedTracks')) {
        // Cloud snapshots are decoded into fixed-length lists. The library
        // mutates likes when a listener taps the heart, so keep an owned,
        // growable copy in widget state.
        _liked = List<Track>.of(likedTracks);
      }
      if (history.isNotEmpty || snapshot.containsKey('playbackHistory')) {
        _recent = orderedRecent;
        _updateBrowseRecentSelection();
      }
      if (history.isNotEmpty || snapshot.containsKey('listeningHistory')) {
        _listeningHistory = List<Map<String, dynamic>>.of(history);
      }
      if (playlists.isNotEmpty || snapshot.containsKey('playlists')) {
        _playlists = List<Playlist>.of(playlists);
      }
      if (snapshot.containsKey('removedPlaylistIds')) {
        _removedPlaylistIds = removedPlaylistIds;
        _playlists = _playlists
            .where((playlist) => !_removedPlaylistIds.contains(playlist.id))
            .toList(growable: false);
      }
      if (!localPlaybackActive &&
          (queue.isNotEmpty || snapshot.containsKey('upNext'))) {
        _queue = List<Track>.of(queue);
        _queueIndex = _restoredQueueIndex(queue, cloudQueueIndex, cloudCurrent);
      }
      if (!localPlaybackActive &&
          _current == null &&
          cloudCurrent != null &&
          !cloudCurrent.isLocal) {
        _current = cloudCurrent;
      }
      _volume = ((snapshot['volume'] as num?)?.toDouble() ?? _volume)
          .clamp(0.0, 1.0)
          .toDouble();
      _profileName = '${snapshot['profileName'] ?? _profileName}';
      _profileAvatar = '${snapshot['profileAvatar'] ?? _profileAvatar}';
      _profileAccent = '${snapshot['profileAccent'] ?? _profileAccent}';
      if (snapshot['publicProfileEnabled'] is bool) {
        _publicProfileEnabled = snapshot['publicProfileEnabled'] as bool;
      }
      _playedTrackIds.addAll(_recent.map((track) => track.id));
    });
    if (_baseUrl.isNotEmpty) {
      unawaited(_ensureQueueBuffer());
    }
    unawaited(_playback.setVolume(_volume));
  }

  Future<String> _ensureCloudProfile({
    String? requestedId,
    String? googleAccessToken,
    bool joinGoogleGroup = false,
    String? displayName,
  }) async {
    final account = ref.read(accountRepositoryProvider);
    final session = _googleAccount;
    final id = requestedId ?? await account.deviceId();
    try {
      _listenerProfiles = await account.listenerProfiles();
      if (_listenerProfiles.any((profile) => profile.id == id)) return id;
    } catch (_) {}
    final mayUseGoogleAvatar =
        id == session?.profileId ||
        (session?.profileId == null && joinGoogleGroup);
    await account.saveListenerProfile(
      id: id,
      name: displayName ?? session?.name ?? _profileName,
      avatarUrl: _profileAvatar.isNotEmpty
          ? _profileAvatar
          : mayUseGoogleAvatar
          ? session?.avatarUrl ?? ''
          : '',
      profileAccent: _profileAccent,
      googleAccessToken: googleAccessToken,
      joinGoogleGroup: joinGoogleGroup,
    );
    _listenerProfiles = await account.listenerProfiles();
    return id;
  }

  Future<void> _restoreCloudAccount() async {
    final account = ref.read(accountRepositoryProvider);
    try {
      final session = await account.restoreSession();
      if (!mounted || session == null) return;
      final oldProfileId = _cloudProfileId;
      final previousOwner = oldProfileId == null
          ? null
          : await account.profileOwnerEmail(oldProfileId);
      final sameSavedProfile =
          oldProfileId != null && previousOwner == session.email.toLowerCase();
      final ownerChanged =
          previousOwner != null && previousOwner != session.email.toLowerCase();
      var profileId = sameSavedProfile
          ? oldProfileId
          : ownerChanged
          ? _newListenerId()
          : session.profileId ?? oldProfileId;
      profileId ??= await account.deviceId();
      if (ownerChanged) await _loadLocalProfile(profileId);
      _googleAccount = session;
      if (_profileName == 'Luma listener' &&
          session.name.isNotEmpty &&
          profileId == session.profileId) {
        _profileName = session.name;
      }
      if (_profileAvatar.isEmpty && profileId == session.profileId) {
        _profileAvatar = session.avatarUrl;
      }
      profileId = await _ensureCloudProfile(
        requestedId: profileId,
        joinGoogleGroup: session.profileId == null,
      );
      _cloudProfileId = profileId;
      await account.setActiveProfileId(profileId, ownerEmail: session.email);
      _listenerProfiles = await account.listenerProfiles();
      final merged = await ref
          .read(profileSyncRepositoryProvider)
          .mergeOnSignIn(profileId, _cloudSnapshot());
      if (!mounted) return;
      _applyCloudSnapshot(merged);
      await _saveLibrary();
      _startCloudRefresh();
      unawaited(
        ref.read(profileSyncRepositoryProvider).restorePendingOnLaunch(),
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          _accountError = 'Could not load this listener from Google. The saved device profile is still available.';
          _message = _accountError!;
        });
      }
    }
  }

  void _startCloudRefresh() {
    _cloudRefreshTimer?.cancel();
    // Keep likes and playlist edits from the website visible on this device
    // without requiring an app restart. Poll only while Android reports the
    // app as resumed; returning from the background also refreshes immediately.
    unawaited(_refreshCloudLibrary());
    _cloudRefreshTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        unawaited(_refreshCloudLibrary());
        unawaited(ref.read(profileSyncRepositoryProvider).flushPending());
      }
    });
  }

  Future<void> _refreshCloudLibrary() async {
    final profileId = _cloudProfileId;
    if (_cloudRefreshBusy || profileId == null || _googleAccount == null) {
      return;
    }
    _cloudRefreshBusy = true;
    final local = _cloudSnapshot();
    try {
      final merged = await ref
          .read(profileSyncRepositoryProvider)
          .refreshSnapshot(profileId, local);
      if (!mounted || profileId != _cloudProfileId) return;
      if (_cloudSnapshotsEqual(local, merged)) return;
      _applyCloudSnapshot(merged);
      await _saveLibrary(syncCloud: false);
    } catch (_) {
      // Local playback stays available while the account service is offline.
    } finally {
      _cloudRefreshBusy = false;
    }
  }

  bool _cloudSnapshotsEqual(
    Map<String, dynamic> left,
    Map<String, dynamic> right,
  ) =>
      jsonEncode(_canonicalSnapshot(left)) ==
      jsonEncode(_canonicalSnapshot(right));

  Object? _canonicalSnapshot(Object? value) {
    if (value is Map) {
      final keys = value.keys.map((key) => '$key').toList()..sort();
      return {for (final key in keys) key: _canonicalSnapshot(value[key])};
    }
    if (value is Iterable) {
      return value.map(_canonicalSnapshot).toList(growable: false);
    }
    return value;
  }

  Future<void> _connectGoogle() async {
    if (_accountBusy) return;
    setState(() {
      _accountBusy = true;
      _accountError = null;
    });
    try {
      final account = ref.read(accountRepositoryProvider);
      final session = await account.signIn();
      final oldProfileId = _cloudProfileId;
      final previousOwner = oldProfileId == null
          ? null
          : await account.profileOwnerEmail(oldProfileId);
      final sameSavedProfile =
          oldProfileId != null && previousOwner == session.email.toLowerCase();
      final ownerChanged =
          previousOwner != null && previousOwner != session.email.toLowerCase();
      var requestedProfileId = sameSavedProfile
          ? oldProfileId
          : ownerChanged
          ? _newListenerId()
          : session.profileId ?? oldProfileId;
      if (ownerChanged && requestedProfileId != null) {
        await _loadLocalProfile(requestedProfileId);
      }
      _googleAccount = session;
      if (_profileName == 'Luma listener' &&
          session.name.isNotEmpty &&
          requestedProfileId == session.profileId) {
        _profileName = session.name;
      }
      if (_profileAvatar.isEmpty && requestedProfileId == session.profileId) {
        _profileAvatar = session.avatarUrl;
      }
      final profileId = await _ensureCloudProfile(
        requestedId: requestedProfileId,
        googleAccessToken: session.accessToken,
        joinGoogleGroup: session.profileId == null,
        displayName: session.name,
      );
      _cloudProfileId = profileId;
      await account.setActiveProfileId(profileId, ownerEmail: session.email);
      _listenerProfiles = await account.listenerProfiles();
      final merged = await ref
          .read(profileSyncRepositoryProvider)
          .mergeOnSignIn(profileId, _cloudSnapshot());
      if (!mounted) return;
      _applyCloudSnapshot(merged);
      await _saveLibrary();
      _startCloudRefresh();
      final sync = ref.read(profileSyncRepositoryProvider);
      unawaited(sync.restorePendingOnLaunch());
      unawaited(sync.flushPendingReports());
      unawaited(sync.flushPendingPlaylistActions());
      if (mounted) {
        setState(
          () => _message = 'Your library is synced with ${session.email}.',
        );
      }
    } catch (error) {
      if (mounted) {
        final rawError = '$error';
        final message = rawError.contains('Account reauth failed')
            ? 'Google rejected this Android build. Add an Android OAuth client in Google Cloud for package com.lumamusic.app and SHA-1 E9:18:D9:B3:EE:E8:0D:37:77:21:49:41:F4:D1:E0:A4:1D:58:3E:5B.'
            : 'Could not connect to Google. Check your connection and try again.';
        setState(() {
          _accountError = message;
          _message = message;
        });
      }
    } finally {
      if (mounted) setState(() => _accountBusy = false);
    }
  }

  Future<void> _switchListenerProfile(String profileId) async {
    if (_profileSwitching) return;
    final currentId = _cloudProfileId;
    if (currentId == profileId) return;
    final nextProfile = _listenerProfiles
        .where((profile) => profile.id == profileId)
        .firstOrNull;
    setState(() {
      _profileSwitching = true;
      _switchingProfileName = nextProfile?.name ?? 'your listener';
      _switchingProfileAvatar = nextProfile?.avatarUrl ?? '';
      _switchingProfileAccent = nextProfile?.profileAccent ?? _profileAccent;
      _message = 'Loading listener profile…';
      _accountError = null;
    });
    try {
      final account = ref.read(accountRepositoryProvider);
      if (currentId != null && _googleAccount != null) {
        await ref
            .read(profileSyncRepositoryProvider)
            .saveSnapshot(currentId, _cloudSnapshot());
      }

      // Load the local and cloud copies before changing the active ID. A failed
      // cloud request must not relabel the previous listener's data.
      final snapshot = await _libraryStore.load(profileId: profileId);
      final cloud = _googleAccount == null
          ? <String, dynamic>{}
          : await account.loadProfileData(profileId);
      final merged = mergeProfileSnapshots(_localSnapshotFrom(snapshot), cloud);
      if (!mounted) return;

      await account.setActiveProfileId(
        profileId,
        ownerEmail: _googleAccount?.email,
      );
      if (!mounted) return;
      _cloudProfileId = profileId;
      setState(() {
        _liked = snapshot.liked;
        _removedLikedIds = snapshot.removedLikedIds;
        _likedChanges = snapshot.likedChanges;
        _recent = _recentFromHistory(
          snapshot.listeningHistory,
          snapshot.recent,
        );
        _updateBrowseRecentSelection(force: true);
        _recentSearches = snapshot.recentSearches;
        _listeningHistory = snapshot.listeningHistory;
        _dismissedRecommendationAt = Map.of(snapshot.dismissedRecommendationAt);
        _pruneDismissedRecommendations();
        _profileName = snapshot.profileName;
        _profileAvatar = snapshot.profileAvatar;
        _profileAccent = snapshot.profileAccent;
        _playlists = snapshot.playlists;
        _removedPlaylistIds = snapshot.removedPlaylistIds;
        _playlists = _playlists
            .where((playlist) => !_removedPlaylistIds.contains(playlist.id))
            .toList(growable: false);
        _queue = snapshot.queue;
        _current = snapshot.current;
        _queueIndex = _restoredQueueIndex(
          snapshot.queue,
          snapshot.queueIndex,
          snapshot.current,
        );
        _playedTrackIds
          ..clear()
          ..addAll(snapshot.playedIds)
          ..addAll(_recent.map((track) => track.id));
        _volume = snapshot.volume;
        _message = 'Switched to $_profileName.';
      });
      _applyCloudSnapshot(merged);
      await _saveLibrary();
      if (_googleAccount != null) _startCloudRefresh();
    } catch (_) {
      if (mounted) {
        setState(() {
          _accountError = 'Could not load this listener. Your current profile was kept; check the connection and try again.';
          _message = _accountError!;
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _profileSwitching = false;
          _switchingProfileName = '';
          _switchingProfileAvatar = '';
        });
      }
    }
  }

  Future<void> _loadLocalProfile(String profileId) async {
    final snapshot = await _libraryStore.load(profileId: profileId);
    setState(() {
      _cloudProfileId = profileId;
      _liked = snapshot.liked;
      _removedLikedIds = snapshot.removedLikedIds;
      _likedChanges = snapshot.likedChanges;
      _recent = _recentFromHistory(snapshot.listeningHistory, snapshot.recent);
      _updateBrowseRecentSelection(force: true);
      _recentSearches = snapshot.recentSearches;
      _listeningHistory = snapshot.listeningHistory;
      _dismissedRecommendationAt = Map.of(snapshot.dismissedRecommendationAt);
      _pruneDismissedRecommendations();
      _profileName = snapshot.profileName;
      _profileAvatar = snapshot.profileAvatar;
      _profileAccent = snapshot.profileAccent;
      _playlists = snapshot.playlists;
      _queue = snapshot.queue;
      _current = snapshot.current;
      _queueIndex = _restoredQueueIndex(
        snapshot.queue,
        snapshot.queueIndex,
        snapshot.current,
      );
      _playedTrackIds
        ..clear()
        ..addAll(snapshot.playedIds)
        ..addAll(_recent.map((track) => track.id));
      _volume = snapshot.volume;
    });
    await _playback.setVolume(_volume);
  }

  Map<String, dynamic> _localSnapshotFrom(LibrarySnapshot snapshot) =>
      ProfileSyncRepository.libraryPayload(
        liked: snapshot.liked,
        removedLikedIds: snapshot.removedLikedIds,
        likedChanges: snapshot.likedChanges,
        recent: snapshot.recent,
        playlists: snapshot.playlists,
        removedPlaylistIds: snapshot.removedPlaylistIds,
        listeningHistory: snapshot.listeningHistory,
        queue: snapshot.queue,
        queueIndex: snapshot.queueIndex,
        volume: snapshot.volume,
        profileName: snapshot.profileName,
        profileAccent: snapshot.profileAccent,
        profileAvatar: snapshot.profileAvatar,
        current: snapshot.current,
        publicProfileEnabled: snapshot.publicProfileEnabled,
      );

  Future<void> _searchOnline(String query) async {
    if (_maintenanceMode) {
      if (mounted) setState(() => _message = _maintenanceMessage);
      return;
    }
    if (_baseUrl.isEmpty || query.trim().isEmpty) return;
    _genreRequestId++;
    final requestId = ++_searchRequestId;
    setState(() {
      _activeGenre = null;
      _activeGenreParams = null;
      _genreTracks = const [];
      _genreLoading = false;
      _loading = true;
      _message = 'Searching the catalog…';
      // Do not leave results from a previous query visible while this one loads.
      _online = const [];
      _searchArtists = const [];
      _searchAlbums = const [];
    });
    try {
      final bundle = await LumaApi(_client, _baseUrl).searchBundle(query);
      if (!mounted || requestId != _searchRequestId) return;
      setState(() {
        _lastDiscoverQuery = query.trim();
        _online = bundle.tracks;
        _searchArtists = bundle.artists;
        _searchAlbums = bundle.albums;
        _loading = false;
        _message =
            bundle.tracks.isEmpty &&
                bundle.artists.isEmpty &&
                bundle.albums.isEmpty
            ? 'No close matches for “$query”. Try a shorter title or artist name.'
            : '';
      });
    } catch (_) {
      if (mounted && requestId == _searchRequestId) {
        setState(() {
          _loading = false;
          _message = 'Could not load music. Check your connection.';
        });
      }
    }
  }

  List<Track> get _tasteSeedTracks {
    final scores = <String, double>{};
    final representatives = <String, Track>{};
    void add(Track track, double score) {
      if (track.isLocal ||
          track.id.length != 11 ||
          track.artist.trim().isEmpty) {
        return;
      }
      final key = track.artist.trim().toLowerCase();
      scores.update(key, (value) => value + score, ifAbsent: () => score);
      representatives.putIfAbsent(key, () => track);
    }

    for (var index = 0; index < _listeningHistory.length; index++) {
      final entry = _listeningHistory[index];
      final rawTrack = entry['track'];
      if (rawTrack is! Map) continue;
      final plays = (entry['plays'] as num?)?.toInt() ?? 1;
      add(
        Track.fromJson(Map<String, dynamic>.from(rawTrack)),
        plays * 3 + max(0, 4 - index * .35),
      );
    }
    for (var index = 0; index < _recent.length; index++) {
      add(_recent[index], max(1, 3 - index * .3));
    }
    for (final track in _liked) {
      add(track, 8);
    }
    for (final playlist in _playlists) {
      for (final track in playlist.tracks) {
        add(track, 3);
      }
    }
    if (_current case final track?) add(track, 2);

    final artists = scores.keys.toList()
      ..sort((left, right) => scores[right]!.compareTo(scores[left]!));
    return artists
        .take(12)
        .map((artist) => representatives[artist]!)
        .toList(growable: false);
  }

  List<Track> _localTasteSuggestions() {
    final sourceTracks = <Track>[..._offline, if (_deviceLoaded) ..._device];
    final available = <String, Track>{};
    final dismissed = _dismissedRecommendationIds;
    final alreadyQueued = _queue.map(_queueTrackKey).toSet();
    for (final track in sourceTracks) {
      if (!track.isLocal || track.id == _current?.id) continue;
      if (dismissed.contains(_recommendationDismissalKey(track)) ||
          alreadyQueued.contains(_queueTrackKey(track))) {
        continue;
      }
      if (_current?.isLocal == true && track.source != _current!.source) {
        continue;
      }
      available.putIfAbsent(_queueTrackKey(track), () => track);
    }
    if (available.isEmpty) return const <Track>[];
    final anchor =
        _current ?? _tasteSeedTracks.firstOrNull ?? available.values.first;
    return _rankLocalQueueCandidates(
      available.values,
      anchor,
    ).take(24).toList(growable: false);
  }

  static const _recommendationSnoozeDuration = Duration(hours: 24);

  Set<String> get _dismissedRecommendationIds {
    final cutoff = DateTime.now()
        .subtract(_recommendationSnoozeDuration)
        .millisecondsSinceEpoch;
    return _dismissedRecommendationAt.entries
        .where((entry) => entry.value >= cutoff)
        .map((entry) => entry.key)
        .toSet();
  }

  void _pruneDismissedRecommendations() {
    final cutoff = DateTime.now()
        .subtract(_recommendationSnoozeDuration)
        .millisecondsSinceEpoch;
    _dismissedRecommendationAt.removeWhere(
      (_, timestamp) => timestamp < cutoff,
    );
  }

  void _snoozeRemovedTracks(Iterable<Track> tracks) {
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final track in tracks) {
      if (track.id.isNotEmpty) {
        _dismissedRecommendationAt[_recommendationDismissalKey(track)] = now;
      }
    }
    _pruneDismissedRecommendations();
    final dismissedIds = _dismissedRecommendationIds;
    _suggestedTracks = _suggestedTracks
        .where(
          (track) =>
              !dismissedIds.contains(track.id) &&
              !dismissedIds.contains(_recommendationDismissalKey(track)),
        )
        .toList(growable: false);
    _queueRecommendations = _queueRecommendations
        .where(
          (track) =>
              !dismissedIds.contains(track.id) &&
              !dismissedIds.contains(_recommendationDismissalKey(track)),
        )
        .toList(growable: false);
  }

  String _recommendationDismissalKey(Track track) =>
      track.isLocal ? _queueTrackKey(track) : track.id;

  List<Track> get _queueSeedTracks {
    final current = _current;
    if (current == null || current.isLocal) return _tasteSeedTracks;
    final currentArtist = _primaryArtistKey(current);
    final seeds = <Track>[current];
    for (final track in _tasteSeedTracks) {
      if (track.id == current.id ||
          (currentArtist.isNotEmpty &&
              _primaryArtistKey(track) == currentArtist)) {
        continue;
      }
      seeds.add(track);
      if (seeds.length >= 5) break;
    }
    return seeds;
  }

  List<Track> get _discoverSeedTracks {
    if (_navIndex == 1 && _search.text.trim().isNotEmpty) {
      // Search results are relevance-ranked. Use the best result as the
      // related-music anchor instead of blending several loosely matching
      // rows (which can seed recommendations from the wrong artist).
      final bestMatch = _online
          .where((track) => !track.isLocal && track.id.isNotEmpty)
          .firstOrNull;
      if (bestMatch != null) return [bestMatch];
    }
    return _queueSeedTracks;
  }

  String get _queueRecommendationContext {
    final current = _current;
    if (current == null) return 'Picked from your listening';
    if (current.source == 'offline') return 'From your Luma downloads';
    if (current.isLocal) return 'From this device';
    final likedIds = _liked.map((track) => track.id).toSet();
    final upcoming = _queue.skip(_currentQueueIndex + 1).take(5).toList();
    if (upcoming.isNotEmpty &&
        upcoming.every((track) => likedIds.contains(track.id))) {
      return 'Your liked songs play first · related picks can be added after them';
    }
    if (_activeGenre != null &&
        _genreTracks.any((track) => track.id == current.id)) {
      return 'More ${_activeGenre!.toLowerCase()} picks';
    }
    final artist = current.artist.trim();
    return artist.isEmpty
        ? 'Mostly similar tracks · occasional discoveries from your listening'
        : 'Mostly similar to $artist · occasional picks from your listening';
  }

  String _genreKey(String value) =>
      value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

  List<String> _genreAliases(String genre) => switch (_genreKey(genre)) {
    'r b' ||
    'r and b' ||
    'r n b' => const ['r b', 'r and b', 'rhythm and blues', 'rhythm blues'],
    'latin' || 'urban' => const ['latin', 'latino', 'urbano', 'urban'],
    'electronic' => const ['electronic', 'electronica', 'dance'],
    'chill' => const ['chill', 'relax'],
    'workout' => const ['workout', 'fitness', 'gym'],
    final key => [key],
  };

  List<String> _genreFallbackQueries(String genre) =>
      switch (_genreKey(genre)) {
        'r b' => const [
          'R&B songs',
          'popular R&B hits',
          'new R&B music',
          'R&B radio playlist',
          'classic R&B songs',
          'top R&B songs',
        ],
        'latin' => const [
          'Latin songs',
          'popular Latin hits',
          'new Latin music',
          'Latin radio playlist',
          'classic Latin songs',
          'top Latin songs',
        ],
        'urban' => const [
          'Latin urban songs',
          'reggaeton hits',
          'new urbano music',
          'Latin trap playlist',
          'urban Latin radio',
          'top reggaeton songs',
        ],
        'electronic' => const [
          'electronic songs',
          'dance music hits',
          'new electronic music',
          'electronic radio playlist',
          'classic electronic songs',
          'top dance tracks',
        ],
        'indie' => const [
          'indie songs',
          'popular indie music',
          'new indie releases',
          'indie radio playlist',
          'indie classics',
          'top indie songs',
        ],
        'chill' => const [
          'chill songs',
          'chill playlist',
          'relaxing music',
          'chill radio songs',
          'ambient chill music',
          'late night chill songs',
        ],
        'workout' => const [
          'workout songs',
          'gym music',
          'high energy music',
          'workout radio playlist',
          'running songs',
          'top gym tracks',
        ],
        final value => [
          '$value songs',
          'popular $value hits',
          'new $value music',
          '$value radio playlist',
          'classic $value songs',
          'top $value songs',
        ],
      };

  Future<void> _openGenre(String genre) async {
    if (_maintenanceMode) {
      setState(() => _message = _maintenanceMessage);
      return;
    }
    if (_baseUrl.isEmpty) {
      setState(() => _message = 'Connect to Luma to explore this genre.');
      return;
    }

    final requestId = ++_genreRequestId;
    _searchRequestId++;
    _search.clear();
    setState(() {
      _activeGenre = genre;
      _activeGenreParams = null;
      _genrePage = 0;
      _activeChip = genre;
      _genreTracks = const [];
      _genreLoading = true;
      _genreCanLoadMore = true;
      _lastGenreAutoLoadCount = -1;
      _online = const [];
      _searchArtists = const [];
      _searchAlbums = const [];
      _message = '';
      _navIndex = 1;
    });

    try {
      final api = LumaApi(_client, _baseUrl);
      final aliases = _genreAliases(genre);
      String? params;
      try {
        final categories = await api.moodCategories();
        final ranked = categories.map((category) {
          final title = _genreKey(category.title);
          final group = _genreKey(category.group);
          final exact = aliases.contains(title);
          final startsWith = aliases.any(
            (alias) => title.startsWith('$alias ') || group == alias,
          );
          final contains = aliases.any((alias) => title.contains(alias));
          return (
            category: category,
            score: exact
                ? 3
                : startsWith
                ? 2
                : contains
                ? 1
                : 0,
          );
        }).toList()..sort((left, right) => right.score.compareTo(left.score));
        if (ranked.isNotEmpty && ranked.first.score > 0) {
          params = ranked.first.category.id;
        }
      } catch (_) {
        // Search fallback below still gives the selected genre a useful page.
      }

      List<Track> tracks = const [];
      var hasMore = false;
      if (params != null) {
        try {
          final page = await api.moodPlaylistTracks(params);
          tracks = page.tracks;
          hasMore = page.hasMore;
        } catch (_) {
          // Mood parsing can fail upstream. Keep the genre usable through
          // focused search, then continue through its own query pages.
          params = null;
        }
      }
      if (tracks.isEmpty) {
        final queries = _genreFallbackQueries(genre);
        tracks = (await api.searchBundle(
          queries.first,
          trackLimit: 32,
          entityLimit: 0,
        )).tracks;
        hasMore = tracks.isNotEmpty && queries.length > 1;
      }
      if (!mounted || requestId != _genreRequestId) return;
      setState(() {
        _activeGenreParams = params;
        _genreTracks = tracks;
        _online = tracks;
        _genreLoading = false;
        _genreCanLoadMore = hasMore;
        _lastGenreAutoLoadCount = tracks.length;
        _message = tracks.isEmpty
            ? 'No $genre mix is available right now. Try again in a moment.'
            : '';
      });
    } catch (_) {
      if (!mounted || requestId != _genreRequestId) return;
      setState(() {
        _genreLoading = false;
        _genreCanLoadMore = false;
        _message = 'Could not load $genre right now. Check your connection.';
      });
    }
  }

  Future<void> _loadPersonalizedRecommendations({bool force = false}) async {
    if (_maintenanceMode) return;
    if (_baseUrl.isEmpty) {
      final localPicks = _localTasteSuggestions();
      if (mounted) {
        setState(() {
          _suggestedTracks = localPicks;
          _queueRecommendations = const <Track>[];
          _queueRecommendationsKey = null;
        });
      }
      return;
    }
    if (_loadingRecommendations) {
      _recommendationRefreshPending = _recommendationRefreshPending || force;
      return;
    }
    if (!force && _suggestedTracks.isNotEmpty) return;
    final requestId = ++_recommendationRequestId;
    setState(() => _loadingRecommendations = true);
    try {
      final seeds = _tasteSeedTracks;
      final incoming = await LumaApi(_client, _baseUrl).recommend(
        seeds: seeds,
        excluded: [..._suggestedTracks, ..._queue, ..._recent],
        excludedIds: {..._playedTrackIds, ..._dismissedRecommendationIds},
      );
      if (!mounted || requestId != _recommendationRequestId) return;
      final unique = <String>{};
      final dismissedIds = _dismissedRecommendationIds;
      final recommendations = incoming
          .where(
            (track) =>
                !track.isLocal &&
                track.id != _current?.id &&
                !dismissedIds.contains(track.id) &&
                unique.add(track.id),
          )
          .take(24)
          .toList(growable: false);
      // The embedded catalog can be reachable while YouTube Music itself is
      // offline or has no mix for these seeds. An empty 200 response is still
      // a failed recommendation lookup from the listener's perspective.
      final visibleRecommendations = recommendations.isEmpty
          ? _localTasteSuggestions()
          : recommendations;
      setState(() => _suggestedTracks = visibleRecommendations);
      final recommendationKey = seeds.map((track) => track.id).join('|');
      if (recommendationKey ==
          _discoverSeedTracks.map((track) => track.id).join('|')) {
        _queueRecommendationsKey = recommendationKey;
        _queueRecommendations = recommendations.skip(12).toList();
        // The first request has already built the server-side mix. Warm its
        // next page quietly so Browse doesn't wait on another cold lookup.
        unawaited(_prefetchDiscoverRecommendations(seeds, recommendationKey));
      }
    } catch (_) {
      // When the music service is unreachable, use playable library tracks
      // ranked from the same local listening signals instead of generic picks.
      if (mounted && requestId == _recommendationRequestId) {
        setState(() => _suggestedTracks = _localTasteSuggestions());
      }
    } finally {
      if (mounted && requestId == _recommendationRequestId) {
        setState(() => _loadingRecommendations = false);
        if (_recommendationRefreshPending) {
          _recommendationRefreshPending = false;
          _scheduleRecommendationRefresh();
        }
      }
    }
  }

  void _scheduleRecommendationRefresh() {
    _recommendationRefreshTimer?.cancel();
    _recommendationRefreshTimer = Timer(
      const Duration(milliseconds: 450),
      () => unawaited(_loadPersonalizedRecommendations(force: true)),
    );
  }

  Future<void> _prefetchDiscoverRecommendations(
    List<Track> seeds,
    String recommendationKey,
  ) async {
    if (!mounted || seeds.isEmpty || _baseUrl.isEmpty || _maintenanceMode) {
      return;
    }
    final excludedTracks = [..._suggestedTracks, ..._queue, ..._recent];
    try {
      final incoming = await LumaApi(_client, _baseUrl).recommend(
        seeds: seeds,
        excluded: excludedTracks,
        excludedIds: {
          ..._playedTrackIds,
          ..._dismissedRecommendationIds,
          ...excludedTracks.map((track) => track.id),
        },
      );
      if (!mounted ||
          recommendationKey !=
              _discoverSeedTracks.map((track) => track.id).join('|')) {
        return;
      }
      final seen = _queueRecommendations.map((track) => track.id).toSet();
      final excludedIds = excludedTracks.map((track) => track.id).toSet();
      setState(() {
        _queueRecommendations = [
          ..._queueRecommendations,
          ...incoming.where(
            (track) =>
                !track.isLocal &&
                !excludedIds.contains(track.id) &&
                !_playedTrackIds.contains(track.id) &&
                !_dismissedRecommendationIds.contains(track.id) &&
                seen.add(track.id),
          ),
        ].take(120).toList();
        _queueRecommendationsKey = recommendationKey;
      });
    } catch (_) {
      // The visible feed remains usable and the next tap can retry.
    }
  }

  Future<List<Track>> _fetchMoreGenreDiscover({
    bool autoplay = false,
    bool quiet = false,
    int maxAppends = 8,
    bool replaceVisible = false,
  }) async {
    if (_loadingMoreDiscover || _activeGenre == null || _baseUrl.isEmpty) {
      return const <Track>[];
    }
    final genre = _activeGenre!;
    final pageIndex = _genrePage + 1;
    final genreIds = _genreTracks.map((track) => track.id).toSet();
    final currentBelongsToGenre =
        _current != null && genreIds.contains(_current!.id);

    _loadingMoreDiscover = true;
    if (mounted && !quiet) {
      setState(() => _message = 'Finding another $genre mix…');
    }
    var added = const <Track>[];
    var hasMore = false;
    try {
      final api = LumaApi(_client, _baseUrl);
      List<Track> incoming;
      final params = _activeGenreParams;
      if (params != null && params.isNotEmpty) {
        final page = await api.moodPlaylistTracks(params, page: pageIndex);
        incoming = page.tracks;
        hasMore = page.hasMore;
      } else {
        final queries = _genreFallbackQueries(genre);
        final queryIndex = pageIndex.clamp(0, queries.length - 1).toInt();
        incoming = (await api.searchBundle(
          queries[queryIndex],
          trackLimit: 32,
          entityLimit: 0,
        )).tracks;
        hasMore = queryIndex < queries.length - 1;
      }
      if (!mounted || _activeGenre != genre) return const <Track>[];
      final seen = {...genreIds, ..._dismissedRecommendationIds};
      var fresh = incoming.where((track) => seen.add(track.id)).toList();

      // Catalog pages can overlap (especially popular genres). Skip a few
      // exhausted pages in this action so the user gets a useful batch rather
      // than an empty result that requires repeated taps.
      var nextPageIndex = pageIndex;
      for (
        var attempt = 0;
        fresh.isEmpty && hasMore && attempt < 3;
        attempt++
      ) {
        nextPageIndex++;
        if (params != null) {
          final page = await api.moodPlaylistTracks(
            params,
            page: nextPageIndex,
          );
          incoming = page.tracks;
          hasMore = page.hasMore;
        } else {
          final queries = _genreFallbackQueries(genre);
          final queryIndex = nextPageIndex.clamp(0, queries.length - 1).toInt();
          if (queryIndex == pageIndex.clamp(0, queries.length - 1)) {
            hasMore = false;
            break;
          }
          incoming = (await api.searchBundle(
            queries[queryIndex],
            trackLimit: 32,
            entityLimit: 0,
          )).tracks;
          hasMore = queryIndex < queries.length - 1;
        }
        if (!mounted || _activeGenre != genre) return const <Track>[];
        fresh = incoming.where((track) => seen.add(track.id)).toList();
      }
      fresh = fresh.take(maxAppends).toList();
      added = fresh;
      final shouldAdvance =
          !replaceVisible &&
          (autoplay || _advanceWhenBufferReady) &&
          currentBelongsToGenre;
      _advanceWhenBufferReady = false;
      setState(() {
        _genrePage = nextPageIndex;
        _genreTracks = (replaceVisible ? fresh : [..._genreTracks, ...fresh])
            .take(160)
            .toList();
        _online = _genreTracks;
        _genreCanLoadMore = hasMore;
        _message = fresh.isEmpty
            ? 'No new $genre tracks in this batch. Try the next mix.'
            : '';
        if (!replaceVisible && currentBelongsToGenre) {
          final queued = _queue.map(_queueTrackKey).toSet();
          _queue = [
            ..._queue,
            ...fresh.where((track) => queued.add(_queueTrackKey(track))),
          ].take(150).toList();
        }
        _lastGenreAutoLoadCount = _genreTracks.length;
      });
      _publishQueueSnapshot();
      if (shouldAdvance) {
        final nextIndex = _currentQueueIndex + 1;
        if (nextIndex >= 0 && nextIndex < _queue.length) {
          await _play(_queue[nextIndex], _queue);
        }
      } else {
        if (!replaceVisible) _saveLibrary();
        if (fresh.isNotEmpty) unawaited(_prepareNextTrack(fresh.first));
      }
      if (mounted && fresh.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _onExploreScroll());
      }
    } catch (_) {
      if (mounted && _activeGenre == genre && !quiet) {
        setState(
          () => _message = 'Could not load another $genre mix. Try again.',
        );
      }
    } finally {
      _loadingMoreDiscover = false;
      if (mounted) setState(() {});
    }
    return added;
  }

  Future<List<Track>> _fetchMoreDiscover({
    bool autoplay = false,
    bool quiet = false,
    int maxAppends = 8,
    bool queueRequest = false,
  }) async {
    if (_loadingMoreDiscover) {
      _advanceWhenBufferReady = _advanceWhenBufferReady || autoplay;
      return const <Track>[];
    }
    final currentIsGenreTrack =
        _current != null &&
        _genreTracks.any((track) => track.id == _current!.id);
    if (_activeGenre != null &&
        ((!quiet && !autoplay) || currentIsGenreTrack)) {
      return _fetchMoreGenreDiscover(
        autoplay: autoplay,
        quiet: quiet,
        maxAppends: maxAppends,
      );
    }
    final searchContext = _navIndex == 1 && _search.text.trim().isNotEmpty;
    final searchQuery = _search.text.trim();
    final seeds = queueRequest ? _queueSeedTracks : _discoverSeedTracks;
    final recommendationKey = seeds.map((track) => track.id).join('|');
    if (_queueRecommendationsKey != recommendationKey) {
      _queueRecommendations = const <Track>[];
      _queueRecommendationsKey = recommendationKey;
    }
    final alreadyQueued = _queue.map((track) => track.id).toSet();
    final dismissedIds = _dismissedRecommendationIds;
    final stockedRecommendations = _queueRecommendations
        .where(
          (track) =>
              !alreadyQueued.contains(track.id) &&
              !_playedTrackIds.contains(track.id) &&
              !dismissedIds.contains(track.id),
        )
        .take(maxAppends)
        .toList();
    if (_shuffle) stockedRecommendations.shuffle(_random);
    if (stockedRecommendations.isNotEmpty) {
      final shouldAdvance = autoplay || _advanceWhenBufferReady;
      _advanceWhenBufferReady = false;
      setState(() {
        _queue = [..._queue, ...stockedRecommendations].take(150).toList();
        if (_navIndex == 0) {
          final visibleIds = _suggestedTracks.map((track) => track.id).toSet();
          _suggestedTracks = [
            ..._suggestedTracks,
            ...stockedRecommendations.where(
              (track) => visibleIds.add(track.id),
            ),
          ].take(48).toList();
        }
        if (!quiet) _message = '';
      });
      _publishQueueSnapshot();
      if (shouldAdvance) {
        final nextIndex = _currentQueueIndex + 1;
        if (nextIndex < _queue.length) await _play(_queue[nextIndex], _queue);
      } else {
        _saveLibrary();
        unawaited(_prepareNextTrack(stockedRecommendations.first));
      }
      if (!searchContext && !queueRequest) {
        unawaited(_prefetchDiscoverRecommendations(seeds, recommendationKey));
      }
      return stockedRecommendations;
    }
    if (seeds.isEmpty && _current == null && _online.isEmpty) {
      await _searchOnline(_lastDiscoverQuery);
      return const <Track>[];
    }
    _loadingMoreDiscover = true;
    if (mounted && !quiet) setState(() => _message = 'Finding more music…');
    var addedTracks = const <Track>[];
    try {
      final api = LumaApi(_client, _baseUrl);
      final excludedIds = <String>{
        ..._playedTrackIds,
        ..._dismissedRecommendationIds,
        ..._queue.map((track) => track.id),
        ..._recent.map((track) => track.id),
        ..._suggestedTracks.map((track) => track.id),
        if (searchContext) ..._online.map((track) => track.id),
      };
      bool isFresh(Track track) =>
          !excludedIds.contains(track.id) &&
          !_queue.any((existing) => existing.id == track.id);

      var incoming = <Track>[];
      try {
        incoming = await api.recommend(
          seeds: seeds,
          excluded: [..._suggestedTracks, ..._queue, ..._recent],
          excludedIds: excludedIds,
          anchorTrackId: queueRequest ? _current?.id : null,
          timeout: queueRequest
              ? const Duration(seconds: 9)
              : const Duration(seconds: 30),
        );
      } catch (_) {
        if (queueRequest) {
          // Don't chain several long catalog requests when the audio server is
          // offline. Queue controls should return promptly and remain usable.
          incoming = const <Track>[];
        } else {
          // If the recommendation mix fails, keep going to the related-search
          // fallback below instead of making Add songs look like an empty feed.
        }
      }
      incoming = incoming.where(isFresh).toList();

      // Some YouTube Music mixes are empty for a valid track ID. Keep the
      // recommendation algorithm first, then search narrowly around the
      // active song/artist instead of leaving the action with no result.
      final current = _current;
      if (incoming.isEmpty && !queueRequest) {
        final searchSeed = searchContext
            ? _online
                  .where((track) => !track.isLocal && track.id.isNotEmpty)
                  .firstOrNull
            : null;
        final relatedQueries = searchContext
            ? searchSeed != null
                  ? <String>[
                      '${searchSeed.title} ${searchSeed.artist}',
                      '${searchSeed.artist} songs',
                    ]
                  : <String>[
                      '$searchQuery related songs',
                      '$searchQuery similar songs',
                    ]
            : current != null && !current.isLocal
            ? <String>[
                '${current.title} ${current.artist} related songs',
                '${current.artist} songs',
              ]
            : const <String>[];
        for (final query in relatedQueries) {
          final bundle = await api.searchBundle(
            query,
            trackLimit: 32,
            entityLimit: 0,
            timeout: const Duration(seconds: 12),
          );
          incoming = bundle.tracks.where(isFresh).toList();
          if (incoming.isNotEmpty) break;
        }
      }
      final activeRecommendationKey =
          (queueRequest ? _queueSeedTracks : _discoverSeedTracks)
              .map((track) => track.id)
              .join('|');
      if (!mounted || activeRecommendationKey != recommendationKey) {
        return const <Track>[];
      }
      final appended = <Track>[];
      for (final track in incoming) {
        if (_queue.every((existing) => existing.id != track.id) &&
            appended.every((existing) => existing.id != track.id)) {
          appended.add(track);
        }
      }
      final boundedAdds = appended.take(maxAppends).toList();
      if (_shuffle) boundedAdds.shuffle(_random);
      final shouldAdvance = autoplay || _advanceWhenBufferReady;
      _advanceWhenBufferReady = false;
      addedTracks = boundedAdds;
      setState(() {
        _queue = [..._queue, ...boundedAdds].take(150).toList();
        final queuedRecommendationIds = _queueRecommendations
            .map((track) => track.id)
            .toSet();
        _queueRecommendations = [
          ..._queueRecommendations,
          ...boundedAdds.where(
            (track) => queuedRecommendationIds.add(track.id),
          ),
        ].take(120).toList();
        if (!queueRequest && _navIndex == 1 && _search.text.trim().isNotEmpty) {
          _online = [..._online, ...boundedAdds].take(120).toList();
        } else if (!queueRequest && _navIndex == 0) {
          final visibleIds = _suggestedTracks.map((track) => track.id).toSet();
          _suggestedTracks = [
            ..._suggestedTracks,
            ...boundedAdds.where((track) => visibleIds.add(track.id)),
          ].take(48).toList();
        }
        if (!quiet) {
          _loading = false;
          _message = boundedAdds.isEmpty
              ? 'No new recommendations right now. Try another mood or search.'
              : '';
        }
      });
      _publishQueueSnapshot();
      if (shouldAdvance) {
        final nextIndex = _currentQueueIndex + 1;
        if (nextIndex < _queue.length) {
          await _play(_queue[nextIndex], _queue);
        }
      } else {
        _saveLibrary();
        if (boundedAdds.isNotEmpty) {
          unawaited(_prepareNextTrack(boundedAdds.first));
        }
      }
    } catch (_) {
      if (mounted && !quiet) {
        setState(() {
          _loading = false;
          _message = 'We couldn’t load more music. Try again in a moment.';
        });
      }
    } finally {
      _loadingMoreDiscover = false;
      if (mounted && !quiet) setState(() {});
    }
    return addedTracks;
  }

  Future<void> _shufflePlay() async {
    final unique = <String>{};
    var candidates = <Track>[
      ..._suggestedTracks,
      ..._recent,
      ..._liked,
      ..._online,
      ..._offline,
      ..._device,
    ].where((track) => track.id.isNotEmpty && unique.add(track.id)).toList();
    if (candidates.isEmpty) {
      await _loadPersonalizedRecommendations(force: true);
      candidates = List.of(_suggestedTracks);
    }
    if (candidates.isEmpty) {
      if (mounted) {
        setState(() => _message = 'Play a few songs or search to build a mix.');
      }
      return;
    }
    candidates.shuffle(_random);
    setState(() => _shuffle = true);
    await _play(candidates.first, candidates);
  }

  void _toggleShufflePlay() {
    if (_shuffle) {
      setState(() => _shuffle = false);
      return;
    }
    unawaited(_shufflePlay());
  }

  void _togglePlaybackShuffle() {
    if (_playback.isTransitioning) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'Wait for this transition to finish before changing shuffle.',
            ),
          ),
        );
      return;
    }
    final enable = !_shuffle;
    if (enable && _current?.isLocal == true) {
      _ensureLocalQueueBuffer();
    }

    var activeIndex = _currentQueueIndex;
    if (activeIndex < 0 && _current != null) {
      _queue = [
        _current!,
        ..._queue.where(
          (track) => _queueTrackKey(track) != _queueTrackKey(_current!),
        ),
      ];
      activeIndex = 0;
    }
    setState(() {
      _shuffle = enable;
      if (!enable || activeIndex < 0 || activeIndex >= _queue.length) return;

      final previous = _queue.take(activeIndex).toList();
      final current = _queue[activeIndex];
      final upcoming = _queue.skip(activeIndex + 1).toList();
      final previousOrder = upcoming.map(_queueTrackKey).toList();
      upcoming.shuffle(_random);
      if (upcoming.length > 1 &&
          listEquals(previousOrder, upcoming.map(_queueTrackKey).toList())) {
        upcoming.insert(0, upcoming.removeLast());
      }
      _queue = [...previous, current, ...upcoming].take(150).toList();
      _queueIndex = activeIndex;
    });
    _publishQueueSnapshot();
    unawaited(_saveLibrary());
    final nextIndex = _adjacentQueueIndex(
      _currentQueueIndex,
      1,
      localOnly: _current?.isLocal ?? false,
      source: _current?.isLocal == true ? _current!.source : null,
    );
    if (enable && nextIndex < 0) {
      if (_current?.isLocal == true) {
        _ensureLocalQueueBuffer();
      } else {
        unawaited(_ensureQueueBuffer());
      }
    } else if (nextIndex >= 0) {
      unawaited(_prepareNextTrack(_queue[nextIndex]));
    }
    HapticFeedback.selectionClick();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(enable ? 'Shuffle is on' : 'Shuffle is off'),
          duration: const Duration(milliseconds: 1400),
        ),
      );
  }

  Future<void> _startSuggestedMix() async {
    if (_maintenanceMode) {
      setState(() => _message = _maintenanceMessage);
      return;
    }
    if (_suggestedTracks.isEmpty) {
      await _loadPersonalizedRecommendations(force: true);
    }
    if (!mounted) return;
    var tracks = List<Track>.of(_suggestedTracks);
    if (tracks.isEmpty && _baseUrl.isNotEmpty) {
      await _searchOnline('popular music');
      if (!mounted) return;
      tracks = List<Track>.of(_online);
      if (tracks.isNotEmpty) {
        setState(() => _suggestedTracks = tracks.take(24).toList());
      }
    }
    if (tracks.isEmpty) {
      setState(
        () => _message = 'No mix is available right now. Try again shortly.',
      );
      return;
    }
    await _play(tracks.first, tracks);
  }

  String _queueTrackKey(Track track) =>
      '${track.source}\u001f${track.id}\u001f${track.isLocal ? track.uri : ''}';

  String _primaryArtistKey(Track track) => track.artist
      .split(
        RegExp(
          r',|\s+&\s+|\s+feat(?:uring)?\.?\s+|\s+with\s+',
          caseSensitive: false,
        ),
      )
      .first
      .trim()
      .toLowerCase();

  List<Track> _rankLocalQueueCandidates(
    Iterable<Track> candidates,
    Track current,
  ) {
    final artistAffinity = <String, double>{};
    void addAffinity(Track track, double weight) {
      if (track.artist.trim().isEmpty ||
          track.artist.toLowerCase() == 'artista desconocido') {
        return;
      }
      final key = _primaryArtistKey(track);
      if (key.isEmpty) return;
      artistAffinity.update(
        key,
        (value) => value + weight,
        ifAbsent: () => weight,
      );
    }

    for (final track in _liked) {
      addAffinity(track, 2.8);
    }
    for (var index = 0; index < _recent.length; index++) {
      addAffinity(_recent[index], max(.4, 2.2 - index * .12));
    }
    for (var index = 0; index < _listeningHistory.length; index++) {
      final raw = _listeningHistory[index]['track'];
      if (raw is! Map) continue;
      final plays = (_listeningHistory[index]['plays'] as num?)?.toInt() ?? 1;
      addAffinity(
        Track.fromJson(Map<String, dynamic>.from(raw)),
        min(5.0, max(1, plays) * .45) + max(0, 1.2 - index * .06),
      );
    }
    for (final playlist in _playlists) {
      for (final track in playlist.tracks) {
        addAffinity(track, 1.0);
      }
    }

    final currentArtist = _primaryArtistKey(current);
    final currentAlbum = current.album.trim().toLowerCase();
    final recentIds = _recent.take(12).map((track) => track.id).toSet();
    final scored = candidates.map((track) {
      final artist = _primaryArtistKey(track);
      var score = artistAffinity[artist] ?? 0;
      if (artist.isNotEmpty && artist == currentArtist) score += 7;
      if (currentAlbum.isNotEmpty &&
          track.album.trim().toLowerCase() == currentAlbum) {
        score += 4;
      }
      if (_liked.any((liked) => liked.id == track.id)) score += 1.5;
      if (!_playedTrackIds.contains(track.id)) score += 2.5;
      if (recentIds.contains(track.id)) score -= 4;
      if (track.id == current.id) score -= 100;
      return (track: track, score: score, artist: artist);
    }).toList();

    scored.sort((left, right) {
      final byScore = right.score.compareTo(left.score);
      if (byScore != 0) return byScore;
      final byArtist = left.artist.compareTo(right.artist);
      if (byArtist != 0) return byArtist;
      return left.track.title.toLowerCase().compareTo(
        right.track.title.toLowerCase(),
      );
    });
    if (_shuffle && scored.length > 1) {
      final variedPrefix = scored.take(min(scored.length, 18)).toList()
        ..shuffle(_random);
      scored.replaceRange(0, variedPrefix.length, variedPrefix);
    }

    // Let related artists surface, but avoid filling the whole batch with one
    // album or artist when the local library has other suitable tracks.
    final selected = <Track>[];
    final artistCounts = <String, int>{};
    for (final candidate in scored) {
      if (candidate.artist.isNotEmpty &&
          (artistCounts[candidate.artist] ?? 0) >= 2) {
        continue;
      }
      selected.add(candidate.track);
      if (candidate.artist.isNotEmpty) {
        artistCounts.update(
          candidate.artist,
          (value) => value + 1,
          ifAbsent: () => 1,
        );
      }
    }
    if (selected.length < scored.length) {
      final selectedIds = selected.map((track) => track.id).toSet();
      selected.addAll(
        scored
            .map((candidate) => candidate.track)
            .where((track) => selectedIds.add(track.id)),
      );
    }
    return selected;
  }

  int get _currentQueueIndex {
    if (_queue.isEmpty) return -1;
    if (_current != null) {
      final currentKey = _queueTrackKey(_current!);
      final found = _queue.indexWhere(
        (track) => _queueTrackKey(track) == currentKey,
      );
      if (found >= 0) return found;
    }
    if (_queueIndex < 0) return -1;
    return _queueIndex.clamp(0, _queue.length - 1).toInt();
  }

  int _adjacentQueueIndex(
    int fromIndex,
    int direction, {
    bool localOnly = false,
    String? source,
  }) {
    for (
      var index = fromIndex + direction;
      index >= 0 && index < _queue.length;
      index += direction
    ) {
      final track = _queue[index];
      if ((!localOnly || track.isLocal) &&
          (source == null || track.source == source)) {
        return index;
      }
    }
    return -1;
  }

  bool _ensureLocalQueueBuffer({int minimumFutureTracks = 7}) {
    final current = _current;
    if (current == null || !current.isLocal) return false;

    final currentIndex = _currentQueueIndex;
    if (currentIndex < 0) return false;
    final allUpcoming = _queue.skip(currentIndex + 1).toList();
    final existingUpcoming = allUpcoming
        .where((track) => track.isLocal && track.source == current.source)
        .toList();
    if (existingUpcoming.length >= minimumFutureTracks &&
        allUpcoming.every((track) => track.source == current.source)) {
      return true;
    }

    final playedBefore = _queue
        .take(currentIndex)
        .where(
          (track) =>
              track.isLocal &&
              track.source == current.source &&
              _playedTrackIds.contains(track.id),
        )
        .toList();
    final preservedPrevious = playedBefore.isEmpty
        ? const <Track>[]
        : <Track>[playedBefore.last];
    final reservedIds = <String>{
      current.id,
      ...preservedPrevious.map((track) => track.id),
    };

    final sourceLibrary = current.source == 'offline' ? _offline : _device;
    final localLibrary = LocalAudioRepository.merge(
      sourceLibrary.where((track) => track.source == current.source),
      const [],
    );
    final recentIds = _recent.take(12).map((track) => track.id).toSet();
    final seen = <String>{...reservedIds};
    final future = <Track>[];
    for (final track in existingUpcoming) {
      if (seen.add(track.id)) future.add(track);
    }

    final unplayed = localLibrary.where(
      (track) =>
          !reservedIds.contains(track.id) &&
          !_playedTrackIds.contains(track.id) &&
          !recentIds.contains(track.id) &&
          !seen.contains(track.id),
    );
    final available = _rankLocalQueueCandidates(unplayed, current);
    for (final track in available) {
      if (future.length >= minimumFutureTracks) break;
      if (seen.add(track.id)) future.add(track);
    }

    if (future.length < minimumFutureTracks) {
      final fallback = _rankLocalQueueCandidates(
        localLibrary
            .where(
              (track) =>
                  !reservedIds.contains(track.id) && !seen.contains(track.id),
            )
            .toList(),
        current,
      );
      for (final track in fallback) {
        if (future.length >= minimumFutureTracks) break;
        if (seen.add(track.id)) future.add(track);
      }
    }

    final nextQueue = [
      ...preservedPrevious,
      current,
      ...future,
    ].take(150).toList();
    if (listEquals(
      _queue.map((track) => track.id).toList(),
      nextQueue.map((track) => track.id).toList(),
    )) {
      return future.isNotEmpty;
    }
    setState(() {
      _queue = nextQueue;
      _queueIndex = preservedPrevious.length;
    });
    _publishQueueSnapshot();
    unawaited(_saveLibrary());
    return future.isNotEmpty;
  }

  void _publishQueueSnapshot() {
    _queueSnapshot.value = QueueSnapshot(
      current: _current,
      queue: List.unmodifiable(_queue),
      currentIndex: _currentQueueIndex,
      recent: List.unmodifiable(_recent),
      recommendationContext: _queueRecommendationContext,
    );
  }

  int _restoredQueueIndex(List<Track> queue, int savedIndex, Track? current) {
    if (queue.isEmpty) return -1;
    if (current != null) {
      final currentKey = _queueTrackKey(current);
      final currentIndex = queue.indexWhere(
        (track) => _queueTrackKey(track) == currentKey,
      );
      if (currentIndex >= 0) return currentIndex;
    }
    if (savedIndex < 0) return -1;
    return savedIndex.clamp(0, queue.length - 1).toInt();
  }

  Future<void> _ensureQueueBuffer() async {
    if (_current == null) return;
    if (_current!.isLocal) {
      _ensureLocalQueueBuffer();
      return;
    }
    if (_baseUrl.isEmpty) return;
    final currentIndex = _currentQueueIndex;
    final futureCount = currentIndex < 0 ? 0 : _queue.length - currentIndex - 1;
    if (futureCount >= 7 || _loadingMoreDiscover) {
      return;
    }
    unawaited(_fetchMoreDiscover(quiet: true, maxAppends: 7 - futureCount));
  }

  void _toggleDjMix() {
    setState(() => _djMixEnabled = !_djMixEnabled);
    HapticFeedback.selectionClick();
    if (_djMixEnabled) {
      if (_current?.isLocal ?? false) _ensureLocalQueueBuffer();
      _prepareNextTrack();
    }
  }

  void _handleDjMixPosition() {
    if (!_djMixEnabled ||
        _repeat ||
        _current == null ||
        _playback.isTransitioning ||
        _djMixStarting) {
      return;
    }
    final duration = _playback.activeDuration;
    if (duration == null) return;
    final remaining = duration - _playback.activePosition;
    if (remaining > AudioPlaybackService.djPrepareLeadTime) return;

    if (_current!.isLocal) _ensureLocalQueueBuffer();
    var nextIndex = _adjacentQueueIndex(
      _currentQueueIndex,
      1,
      localOnly: _current!.isLocal,
      source: _current!.isLocal ? _current!.source : null,
    );
    if (nextIndex < 0 && _current!.isLocal) {
      _ensureLocalQueueBuffer();
      nextIndex = _adjacentQueueIndex(
        _currentQueueIndex,
        1,
        localOnly: true,
        source: _current!.source,
      );
    }
    if (nextIndex < 0) {
      unawaited(_ensureQueueBuffer());
      return;
    }
    final next = _queue[nextIndex];
    if (!_playback.isPreparedFor(next, baseUrl: _baseUrl)) {
      unawaited(_prepareNextTrack(next));
      return;
    }
    final crossfadeDuration = _segmentedCrossfadeEnabled
        ? AudioPlaybackService.djCrossfadeDuration
        : AudioPlaybackService.quickCrossfadeDuration;
    if (remaining <= crossfadeDuration) {
      unawaited(_startDjTransition(next));
    }
  }

  Future<void> _prepareNextTrack([Track? requested]) async {
    if (_djMixPreparing || _playback.isTransitioning) return;
    final nextIndex = _adjacentQueueIndex(
      _currentQueueIndex,
      1,
      localOnly: _current?.isLocal ?? false,
      source: _current?.isLocal == true ? _current!.source : null,
    );
    if (nextIndex < 0) return;
    final expected = _queue[nextIndex];
    final track = requested ?? expected;
    if (track.id != expected.id) return;
    if ((_current?.isLocal ?? false) &&
        (!track.isLocal || track.source != _current!.source)) {
      return;
    }
    if (!track.isLocal && _baseUrl.isEmpty) return;
    if (_playback.isPreparedFor(track, baseUrl: _baseUrl)) {
      return;
    }
    _djMixPreparing = true;
    final generation = _djTransitionGeneration;
    try {
      if (!track.isLocal) {
        await LumaApi(_client, _baseUrl).prepare(track);
      }
      if (!mounted || generation != _djTransitionGeneration) return;
      await _playback.prepareTransition(track: track, baseUrl: _baseUrl);
      if (!mounted || generation != _djTransitionGeneration) {
        await _playback.discardPreparedTransition();
      }
    } catch (error) {
      developer.log(
        'stage=dj_mix_prepare source=${track.source} track=${track.id} outcome=error',
        name: 'luma.audio.performance',
        error: error,
      );
      if (mounted && generation == _djTransitionGeneration) {
        setState(() {
          _message =
              'DJ Mix could not prepare the next song; it will play normally.';
        });
      }
    } finally {
      _djMixPreparing = false;
    }
  }

  Future<void> _startDjTransition(Track next) async {
    if (_djMixStarting || !_djMixEnabled) return;
    final previous = _current;
    if (previous?.isLocal == true &&
        (!next.isLocal || next.source != previous!.source)) {
      return;
    }
    final previousIndex = _currentQueueIndex;
    _djMixStarting = true;
    final generation = ++_djTransitionGeneration;
    final crossfadeDuration = _segmentedCrossfadeEnabled
        ? AudioPlaybackService.djCrossfadeDuration
        : AudioPlaybackService.quickCrossfadeDuration;
    final started = await _playback.crossfadeTo(
      track: next,
      baseUrl: _baseUrl,
      crossfadeDuration: crossfadeDuration,
      onTransitionStarted: () async {
        if (!mounted) return;
        setState(() {
          _current = next;
          _queueIndex = _queue.indexWhere(
            (track) => _queueTrackKey(track) == _queueTrackKey(next),
          );
          _lyrics = [];
          _lyricsLoading = false;
          _lyricsError = null;
          _lyricsTrackId = next.id;
          _lyricsRequestGeneration++;
          _message = '';
        });
        _updateSystemTrack(next);
        _publishQueueSnapshot();
      },
    );
    if (generation != _djTransitionGeneration) return;
    if (!mounted) return;
    if (started) {
      _recordTrackPlay(next);
      _saveLibrary();
      unawaited(_ensureQueueBuffer());
      if (_current?.isLocal ?? false) _ensureLocalQueueBuffer();
      final upcomingIndex = _adjacentQueueIndex(
        _currentQueueIndex,
        1,
        localOnly: _current?.isLocal ?? false,
        source: _current?.isLocal == true ? _current!.source : null,
      );
      if (upcomingIndex >= 0) {
        unawaited(_prepareNextTrack(_queue[upcomingIndex]));
      }
    } else if (previous != null) {
      setState(() {
        _current = previous;
        _queueIndex = previousIndex;
        _lyrics = [];
      });
      _updateSystemTrack(previous);
      _publishQueueSnapshot();
    }
    _djMixStarting = false;
  }

  void _recordTrackPlay(Track track) {
    setState(() {
      _playedTrackIds.add(track.id);
      _recent = [
        track,
        ..._recent.where((item) => item.id != track.id),
      ].take(100).toList();
      _updateBrowseRecentSelection();
      final now = DateTime.now().millisecondsSinceEpoch;
      final previous = _listeningHistory
          .where(
            (item) =>
                '${(item['track'] as Map?)?['videoId'] ?? ''}' == track.id,
          )
          .firstOrNull;
      final rawDeviceCounts = previous?['playsByDevice'];
      final playsByDevice = <String, int>{};
      if (rawDeviceCounts is Map) {
        for (final entry in rawDeviceCounts.entries) {
          final device = '${entry.key}'.trim();
          final count = entry.value is num
              ? (entry.value as num).toInt()
              : int.tryParse('${entry.value}') ?? 0;
          if (device.isNotEmpty && count > 0) {
            playsByDevice[device.substring(0, min(device.length, 100))] = min(
              10000,
              count,
            );
          }
        }
      } else {
        final legacyPlays = ((previous?['plays'] as num?)?.toInt() ?? 0).clamp(
          0,
          10000,
        );
        if (legacyPlays > 0) playsByDevice['legacy'] = legacyPlays;
      }
      final deviceKey = _playCountDeviceId.isEmpty
          ? 'unknown-device'
          : _playCountDeviceId;
      playsByDevice[deviceKey] = min(
        10000,
        (playsByDevice[deviceKey] ?? 0) + 1,
      );
      final totalPlays = min(
        10000,
        playsByDevice.values.fold<int>(0, (sum, value) => sum + value),
      );
      _listeningHistory = [
        {
          'track': track.toJson(),
          'plays': totalPlays,
          'playsByDevice': playsByDevice,
          'lastPlayed': now,
        },
        ..._listeningHistory.where(
          (item) => '${(item['track'] as Map?)?['videoId'] ?? ''}' != track.id,
        ),
      ].take(100).toList();
    });
    _publishQueueSnapshot();
  }

  void _enqueueTrack(Track track, {bool listenLater = false}) {
    final queuedTrack = _resolvePlayableTrack(track);
    if (_current != null && !_current!.isLocal && queuedTrack.isLocal) {
      setState(
        () => _message = 'Local music has its own queue. Start it from your library to switch sources.',
      );
      return;
    }
    if (_current?.isLocal == true &&
        (!queuedTrack.isLocal || queuedTrack.source != _current!.source)) {
      setState(
        () => _message =
            'Only songs from the active local library can be queued here.',
      );
      return;
    }
    if (_queue.any((item) => item.id == queuedTrack.id)) {
      setState(
        () => _message =
            '${queuedTrack.title} is already in the listening sequence.',
      );
      return;
    }
    setState(() {
      final index = _currentQueueIndex;
      if (index < 0) {
        _queue = [queuedTrack];
        _queueIndex = -1;
      } else if (listenLater) {
        _queue = [..._queue, queuedTrack].take(150).toList();
        _queueIndex = index;
      } else {
        _queue.insert(index + 1, queuedTrack);
        _queueIndex = index;
      }
      _message = listenLater
          ? 'Added ${queuedTrack.title} to the end of the listening sequence.'
          : 'Added ${queuedTrack.title} to play next.';
    });
    _publishQueueSnapshot();
    _saveLibrary();
    unawaited(_ensureQueueBuffer());
  }

  void _reorderQueue(int oldIndex, int newIndex) {
    if (oldIndex <= _currentQueueIndex ||
        newIndex <= _currentQueueIndex ||
        oldIndex >= _queue.length ||
        newIndex >= _queue.length) {
      return;
    }
    setState(() {
      final item = _queue.removeAt(oldIndex);
      _queue.insert(newIndex, item);
      _queueIndex = _currentQueueIndex;
    });
    _publishQueueSnapshot();
    _saveLibrary();
  }

  void _shuffleUpcomingQueue() {
    final start = _currentQueueIndex + 1;
    if (_queue.length - start < 2) return;
    final upcoming = _queue.skip(start).toList()..shuffle(_random);
    setState(() {
      _queue = [..._queue.take(start), ...upcoming];
      _queueIndex = _currentQueueIndex;
      _shuffle = true;
    });
    _publishQueueSnapshot();
    unawaited(_saveLibrary());
  }

  void _removeQueuedTrack(int index) {
    if (index <= _currentQueueIndex || index < 0 || index >= _queue.length) {
      return;
    }
    _snoozeRemovedTracks([_queue[index]]);
    setState(() => _queue.removeAt(index));
    _publishQueueSnapshot();
    _saveLibrary();
    unawaited(_ensureQueueBuffer());
  }

  void _clearUpcoming() {
    final index = _currentQueueIndex;
    final removed = index < 0
        ? List<Track>.of(_queue)
        : _queue.skip(index + 1).toList(growable: false);
    _snoozeRemovedTracks(removed);
    setState(() {
      _queue = index < 0 ? <Track>[] : _queue.take(index + 1).toList();
      _queueIndex = index < 0 ? -1 : index;
    });
    _publishQueueSnapshot();
    _saveLibrary();
  }

  Future<List<Track>> _loadMoreQueueTracks() async {
    final current = _current;
    if (current == null || !current.isLocal) {
      return _fetchMoreDiscover(quiet: true, maxAppends: 7, queueRequest: true);
    }

    final currentIndex = _currentQueueIndex;
    if (currentIndex < 0) return const <Track>[];
    final sourceLibrary = current.source == 'offline' ? _offline : _device;
    final queuedIds = _queue.map(_queueTrackKey).toSet();
    final dismissedIds = _dismissedRecommendationIds;
    final availableById = <String, Track>{};
    for (final track in sourceLibrary) {
      if (track.isLocal &&
          track.source == current.source &&
          track.id != current.id &&
          !queuedIds.contains(_queueTrackKey(track)) &&
          !dismissedIds.contains(_recommendationDismissalKey(track))) {
        availableById.putIfAbsent(_queueTrackKey(track), () => track);
      }
    }
    if (availableById.isEmpty) return const <Track>[];

    final recentIds = _recent.take(12).map((track) => track.id).toSet();
    final unplayed = availableById.values
        .where(
          (track) =>
              !_playedTrackIds.contains(track.id) &&
              !recentIds.contains(track.id),
        )
        .toList();
    final candidates = _rankLocalQueueCandidates(
      unplayed.isNotEmpty ? unplayed : availableById.values,
      current,
    );
    final capacity = (150 - _queue.length).clamp(0, 7);
    final added = candidates.take(capacity).toList(growable: false);
    if (added.isEmpty) return const <Track>[];

    setState(() {
      _queue = [..._queue, ...added];
      _queueIndex = currentIndex;
    });
    _publishQueueSnapshot();
    unawaited(_saveLibrary());
    return added;
  }

  Future<void> _openQueue() async {
    _publishQueueSnapshot();
    final tracksToSave = await showModalBottomSheet<List<Track>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      sheetAnimationStyle: _sheetAnimation(context),
      backgroundColor: LumaColors.surface,
      builder: (sheetContext) => ValueListenableBuilder<Color>(
        valueListenable: widget.artworkAccent,
        builder: (context, accent, _) => Theme(
          data: _themeWithAccent(sheetContext, accent),
          child: SafeArea(
            top: false,
            bottom: false,
            child: QueueSheet(
              snapshot: _queueSnapshot,
              onPlay: (track) => unawaited(_play(track, _queue)),
              onReorder: _reorderQueue,
              onRemove: _removeQueuedTrack,
              onClear: _clearUpcoming,
              onShuffle: _shuffleUpcomingQueue,
              onLoadMore: _loadMoreQueueTracks,
              onSaveAsPlaylist: (tracks) =>
                  Navigator.pop(sheetContext, List<Track>.unmodifiable(tracks)),
            ),
          ),
        ),
      ),
    );
    if (tracksToSave == null || tracksToSave.isEmpty || !mounted) return;
    await _createPlaylist(initialTracks: tracksToSave);
  }

  Future<void> _loadDevice() async {
    setState(() {
      _loading = true;
      _message = 'Reading music on this device…';
    });
    try {
      final tracks = await ref.read(localAudioRepositoryProvider).loadLibrary();
      if (mounted) {
        setState(() {
          _device = _sortDeviceTracks(tracks);
          _deviceLoaded = true;
          _loading = false;
          _message = tracks.isEmpty
              ? 'No recognized music was found. You can choose audio files manually.'
              : '';
        });
      }
    } on PlatformException catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _deviceLoaded = true;
          _message = error.message ?? 'Could not read music on this device.';
        });
      }
    }
  }

  Future<void> _pickDeviceAudio() async {
    setState(() {
      _loading = true;
      _message = 'Choose audio files from your device…';
    });
    try {
      final selected = await ref
          .read(localAudioRepositoryProvider)
          .pickAudioFiles();
      if (!mounted) return;
      final combined = _sortDeviceTracks(
        LocalAudioRepository.merge(_device, selected),
      );
      setState(() {
        _device = combined;
        _deviceLoaded = true;
        _loading = false;
        _message = selected.isEmpty
            ? 'No files were selected.'
            : '${selected.length} ${selected.length == 1 ? 'audio file was' : 'audio files were'} added to this device library.';
      });
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _message = error.message ?? 'Could not import the selected audio.';
      });
    }
  }

  List<Track> _sortDeviceTracks(
    Iterable<Track> tracks, {
    _DeviceTrackSort? sort,
  }) {
    final result = tracks.toList();
    switch (sort ?? _deviceSort) {
      case _DeviceTrackSort.title:
        result.sort((first, second) {
          final titleOrder = first.title.toLowerCase().compareTo(
            second.title.toLowerCase(),
          );
          if (titleOrder != 0) return titleOrder;
          return first.artist.toLowerCase().compareTo(
            second.artist.toLowerCase(),
          );
        });
        break;
      case _DeviceTrackSort.modified:
        result.sort((first, second) {
          if (first.modifiedAtSeconds == 0) {
            return second.modifiedAtSeconds == 0 ? 0 : 1;
          }
          if (second.modifiedAtSeconds == 0) return -1;
          return second.modifiedAtSeconds.compareTo(first.modifiedAtSeconds);
        });
        break;
      case _DeviceTrackSort.manual:
        break;
    }
    return result;
  }

  void _setLibraryTrackSort(_LibraryTrackSort sort) {
    if (_libraryTrackSort == sort) return;
    setState(() {
      _resetLibraryScrubberState();
      _libraryTrackSort = sort;
    });
    _scheduleLibraryScrubberVisibilityCheck();
  }

  List<Track> _sortLibraryTracks(Iterable<Track> tracks) {
    final query = _libraryTrackQuery.trim().toLowerCase();
    final result = tracks.where((track) {
      if (query.isEmpty) return true;
      final searchable = switch (_librarySearchWithin) {
        _LibrarySearchWithin.all =>
          '${track.title} ${track.artist} ${track.album} ${track.year} ${track.genre}',
        _LibrarySearchWithin.artist => track.artist,
        _LibrarySearchWithin.year => track.year,
        _LibrarySearchWithin.genre => track.genre,
      };
      return searchable.toLowerCase().contains(query);
    }).toList();

    int compareText(String first, String second) =>
        first.trim().toLowerCase().compareTo(second.trim().toLowerCase());

    switch (_libraryTrackSort) {
      case _LibraryTrackSort.collection:
        break;
      case _LibraryTrackSort.title:
        result.sort((first, second) {
          final titleOrder = compareText(first.title, second.title);
          return titleOrder != 0
              ? titleOrder
              : compareText(first.artist, second.artist);
        });
      case _LibraryTrackSort.artist:
        result.sort((first, second) {
          final artistOrder = compareText(first.artist, second.artist);
          return artistOrder != 0
              ? artistOrder
              : compareText(first.title, second.title);
        });
      case _LibraryTrackSort.year:
        result.sort((first, second) {
          final firstYear = _yearNumber(first.year);
          final secondYear = _yearNumber(second.year);
          if (firstYear == 0) return secondYear == 0 ? 0 : 1;
          if (secondYear == 0) return -1;
          final yearOrder = secondYear.compareTo(firstYear);
          return yearOrder != 0
              ? yearOrder
              : compareText(first.title, second.title);
        });
      case _LibraryTrackSort.recent:
        int recentOrder(Track track) {
          final index = _recent.indexWhere((item) => item.id == track.id);
          return index < 0 ? 1 << 30 : index;
        }

        result.sort((first, second) {
          final recencyOrder = recentOrder(first)
              .compareTo(recentOrder(second));
          return recencyOrder != 0
              ? recencyOrder
              : compareText(first.title, second.title);
        });
    }
    return result;
  }

  int _yearNumber(String value) {
    final match = RegExp(r'\b\d{4}\b').firstMatch(value);
    return int.tryParse(match?.group(0) ?? '') ?? 0;
  }

  void _clearLibraryTrackSearch() {
    _libraryTrackQuery = '';
    _libraryTrackSearch.clear();
  }

  String _libraryLetter(Track track) {
    final title = track.title.trim();
    if (title.isEmpty) return '#';
    final first = title.substring(0, 1).toUpperCase();
    return RegExp(r'^[A-Z]$').hasMatch(first) ? first : '#';
  }

  GlobalKey _libraryTrackKey(String id) =>
      _libraryTrackKeys.putIfAbsent(id, GlobalKey.new);

  int _libraryHeadersBetween(List<Track> tracks, int first, int last) {
    final start = min(first, last);
    final end = max(first, last);
    var headers = 0;
    for (var index = start + 1; index <= end; index++) {
      if (_libraryLetter(tracks[index]) != _libraryLetter(tracks[index - 1])) {
        headers++;
      }
    }
    return headers;
  }

  double _measuredLibraryRowExtent(List<Track> tracks, bool sectioned) {
    final indexById = <String, int>{
      for (var index = 0; index < tracks.length; index++)
        tracks[index].id: index,
    };
    var total = 0.0;
    var count = 0;
    for (final entry in _libraryTrackKeys.entries) {
      final index = indexById[entry.key];
      final rowContext = entry.value.currentContext;
      if (index == null || rowContext == null || !rowContext.mounted) continue;
      final renderObject = rowContext.findRenderObject();
      if (renderObject is! RenderBox || !renderObject.attached) continue;
      var height = renderObject.size.height;
      if (sectioned &&
          index > 0 &&
          _libraryLetter(tracks[index]) != _libraryLetter(tracks[index - 1])) {
        height -= 34;
      }
      if (height < 52 || height > 140) continue;
      total += height;
      count++;
    }
    return count == 0 ? 82 : total / count;
  }

  Future<void> _scrollLibraryTo(
    double requestedOffset, {
    required bool animate,
  }) async {
    if (!_libraryScrollController.hasClients) return;
    final position = _libraryScrollController.position;
    final target = requestedOffset
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    final distance = (target - position.pixels).abs();
    if (distance < 12) return;
    if (!animate) {
      _libraryScrollController.jumpTo(target);
      return;
    }
    final travelScreens = distance / max(position.viewportDimension, 1);
    final milliseconds = (190 + travelScreens * 85).clamp(190, 440).round();
    await _libraryScrollController.animateTo(
      target,
      duration: LumaMotion.duration(
        context,
        Duration(milliseconds: milliseconds),
      ),
      curve: LumaMotion.enterCurve,
    );
  }

  Future<void> _jumpToLibraryTrack(Track track, {bool animate = true}) async {
    if (!_libraryCollectionTracks.any((item) => item.id == track.id)) return;
    if (!_visibleTracks.any((item) => item.id == track.id) &&
        _libraryTrackQuery.isNotEmpty) {
      setState(_clearLibraryTrackSearch);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
    }
    final currentTracks = _visibleTracks;
    final index = currentTracks.indexWhere((item) => item.id == track.id);
    if (index < 0 || !_libraryScrollController.hasClients) return;
    final builtRowContext = _libraryTrackKey(track.id).currentContext;
    if (builtRowContext != null && builtRowContext.mounted) {
      await Scrollable.ensureVisible(
        builtRowContext,
        alignment: .18,
        duration: animate
            ? LumaMotion.duration(context, const Duration(milliseconds: 300))
            : Duration.zero,
        curve: LumaMotion.enterCurve,
      );
      return;
    }
    final startContext = _libraryRowsStartKey.currentContext;
    if (startContext == null && _libraryRowsStartOffset == null) return;

    final isDeviceLibrary = _selectedPlaylistId == null && _libraryIndex == 3;
    final hasSectionHeaders = isDeviceLibrary
        ? _deviceSort == _DeviceTrackSort.title
        : _libraryTrackSort == _LibraryTrackSort.title;
    final startRenderObject = startContext?.findRenderObject();
    final listStart =
        startContext != null &&
            startContext.mounted &&
            startRenderObject != null &&
            startRenderObject.attached
        ? RenderAbstractViewport.of(startRenderObject)
              .getOffsetToReveal(startRenderObject, 0)
              .offset
        : _libraryRowsStartOffset!;
    final rowExtent = _measuredLibraryRowExtent(
      currentTracks,
      hasSectionHeaders,
    );
    final initialHeaders = hasSectionHeaders
        ? _libraryHeadersBetween(currentTracks, 0, index) + 1
        : 0;
    var estimatedOffset = listStart + index * rowExtent + initialHeaders * 34;
    final indexById = <String, int>{
      for (var itemIndex = 0; itemIndex < currentTracks.length; itemIndex++)
        currentTracks[itemIndex].id: itemIndex,
    };

    // SliverList does not build distant rows. Estimate once, then use the
    // actually rendered row nearest the target as an anchor and refine until
    // the requested row exists in the viewport. This avoids cumulative height
    // error on long collections.
    for (var attempt = 0; attempt < 5; attempt++) {
      if (!mounted || !_libraryScrollController.hasClients) return;
      final rowContext = _libraryTrackKey(track.id).currentContext;
      if (rowContext != null && rowContext.mounted) {
        final rowRenderObject = rowContext.findRenderObject();
        if (rowRenderObject != null && rowRenderObject.attached) {
          final exactOffset = RenderAbstractViewport.of(rowRenderObject)
              .getOffsetToReveal(rowRenderObject, .18)
              .offset;
          await _scrollLibraryTo(exactOffset, animate: animate);
          if (attempt == 0 || !animate) return;
          await WidgetsBinding.instance.endOfFrame;
          if (!mounted) return;
          final finalContext = _libraryTrackKey(track.id).currentContext;
          if (finalContext != null && finalContext.mounted) {
            final finalRenderObject = finalContext.findRenderObject();
            if (finalRenderObject != null && finalRenderObject.attached) {
              final finalOffset = RenderAbstractViewport.of(finalRenderObject)
                  .getOffsetToReveal(finalRenderObject, .18)
                  .offset;
              if (!_libraryScrollController.hasClients ||
                  (finalOffset - _libraryScrollController.position.pixels)
                          .abs() <
                      16) {
                return;
              }
              estimatedOffset = finalOffset;
            }
          }
        }
      }

      var anchorIndex = -1;
      var anchorOffset = 0.0;
      var nearestDistance = currentTracks.length + 1;
      for (final entry in _libraryTrackKeys.entries) {
        final itemIndex = indexById[entry.key];
        final context = entry.value.currentContext;
        if (itemIndex == null || context == null || !context.mounted) continue;
        final itemRenderObject = context.findRenderObject();
        if (itemRenderObject == null || !itemRenderObject.attached) continue;
        final distance = (itemIndex - index).abs();
        if (distance >= nearestDistance) continue;
        nearestDistance = distance;
        anchorIndex = itemIndex;
        anchorOffset = RenderAbstractViewport.of(itemRenderObject)
            .getOffsetToReveal(itemRenderObject, .18)
            .offset;
      }
      if (anchorIndex >= 0) {
        final delta = index - anchorIndex;
        final headerDelta = hasSectionHeaders
            ? _libraryHeadersBetween(currentTracks, anchorIndex, index) * 34
            : 0;
        estimatedOffset =
            anchorOffset +
            delta * rowExtent +
            (delta < 0 ? -headerDelta : headerDelta);
      }
      await _scrollLibraryTo(estimatedOffset, animate: animate && attempt == 0);
      await WidgetsBinding.instance.endOfFrame;
    }
  }

  void _jumpToLibraryLetter(
    String letter,
    List<Track> tracks, {
    bool animate = true,
  }) {
    final track = tracks.cast<Track?>().firstWhere(
      (item) => item != null && _libraryLetter(item) == letter,
      orElse: () => null,
    );
    if (track != null) {
      unawaited(_jumpToLibraryTrack(track, animate: animate));
    }
  }

  void _scrubLibraryLetters(
    double localY,
    double railHeight,
    List<String> letters,
    List<Track> tracks,
  ) {
    if (letters.isEmpty || railHeight <= 0) return;
    const verticalInset = 8.0;
    final contentHeight = max(1.0, railHeight - verticalInset * 2);
    final y = (localY - verticalInset).clamp(0.0, contentHeight - 0.001);
    final index = (y / contentHeight * letters.length).floor().clamp(
      0,
      letters.length - 1,
    );
    final letter = letters[index];
    if (_lastLibraryScrubLetter == letter) return;
    _lastLibraryScrubLetter = letter;
    _libraryScrubHintTimer?.cancel();
    if (mounted) setState(() => _libraryScrubLetter = letter);
    unawaited(HapticFeedback.selectionClick());
    _jumpToLibraryLetter(letter, tracks, animate: false);
    _libraryScrubHintTimer = Timer(const Duration(milliseconds: 420), () {
      if (mounted) setState(() => _libraryScrubLetter = null);
    });
  }

  Widget _libraryTrackItem(
    Track track,
    List<Track> tracks,
    int index, {
    required bool showLetterHeader,
  }) {
    final letter = _libraryLetter(track);
    final startsSection =
        showLetterHeader &&
        (index == 0 || _libraryLetter(tracks[index - 1]) != letter);
    return KeyedSubtree(
      key: _libraryTrackKey(track.id),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (startsSection) _libraryLetterHeading(letter),
          _trackTile(track, tracks),
        ],
      ),
    );
  }

  Widget _libraryLetterHeading(String letter) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 16, 4, 4),
    child: Text(
      letter,
      style: const TextStyle(
        color: LumaColors.ink,
        fontSize: 12,
        fontWeight: FontWeight.w800,
        letterSpacing: .8,
      ),
    ),
  );

  Widget _nowPlayingLibraryCard(Track track) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 8),
    child: Material(
      color: LumaColors.surfaceRaised,
      borderRadius: BorderRadius.circular(LumaRadii.control),
      child: InkWell(
        onTap: () => unawaited(_jumpToLibraryTrack(track)),
        borderRadius: BorderRadius.circular(LumaRadii.control),
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 9, 4, 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(LumaRadii.control),
          ),
          child: Row(
            children: [
              TrackCover(track: track, size: 46, radius: 6),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'NOW PLAYING',
                      style: TextStyle(
                        color: LumaColors.ink,
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        letterSpacing: .8,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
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
              TextButton.icon(
                onPressed: () => unawaited(_jumpToLibraryTrack(track)),
                icon: const Icon(Icons.my_location_rounded, size: 17),
                label: const Text('Locate'),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _libraryLetterRail(List<Track> tracks) {
    final letters = tracks.map(_libraryLetter).toSet().toList()..sort();
    if (letters.isEmpty) return const SizedBox.shrink();
    final railHeight = min(390.0, max(88.0, letters.length * 16.0 + 16));
    final scrubGeneration = _libraryScrubGeneration;
    void scrub(double y) {
      if (scrubGeneration != _libraryScrubGeneration) return;
      _scrubLibraryLetters(y, railHeight, letters, tracks);
    }

    final selectedIndex = letters.indexOf(_libraryScrubLetter ?? '');
    final bubbleTop = selectedIndex < 0
        ? 0.0
        : (railHeight - 44) *
              (letters.length <= 1 ? .5 : selectedIndex / (letters.length - 1));

    return Positioned(
      right: 5,
      top: 0,
      bottom: 0,
      child: Center(
        child: SizedBox(
          width: 32,
          height: railHeight,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: Material(
                  color: LumaColors.surface.withValues(alpha: .94),
                  shape: RoundedRectangleBorder(
                    side: const BorderSide(color: LumaColors.border),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (details) => scrub(details.localPosition.dy),
                    onVerticalDragStart: (details) =>
                        scrub(details.localPosition.dy),
                    onVerticalDragUpdate: (details) =>
                        scrub(details.localPosition.dy),
                    onVerticalDragEnd: (_) {
                      _lastLibraryScrubLetter = null;
                      _libraryScrubHintTimer?.cancel();
                      _libraryScrubHintTimer = null;
                    },
                    onVerticalDragCancel: () {
                      _lastLibraryScrubLetter = null;
                      _libraryScrubHintTimer?.cancel();
                      _libraryScrubHintTimer = null;
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          for (final letter in letters)
                            AnimatedContainer(
                              duration: LumaMotion.duration(
                                context,
                                LumaMotion.press,
                              ),
                              width: 22,
                              height: 14,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: _libraryScrubLetter == letter
                                    ? LumaTokens.of(context).playbackAccent
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                letter,
                                style: TextStyle(
                                  color: _libraryScrubLetter == letter
                                      ? Theme.of(context).colorScheme.onPrimary
                                      : LumaColors.ink,
                                  fontSize: 10,
                                  height: 1,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: -56,
                top: bubbleTop,
                child: IgnorePointer(
                  child: AnimatedScale(
                    scale: selectedIndex >= 0 ? 1 : .72,
                    duration: LumaMotion.duration(context, LumaMotion.press),
                    curve: LumaMotion.enterCurve,
                    child: AnimatedOpacity(
                      opacity: selectedIndex >= 0 ? 1 : 0,
                      duration: LumaMotion.duration(context, LumaMotion.press),
                      child: Container(
                        width: 44,
                        height: 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: LumaTokens.of(context).playbackAccent,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: .28),
                              blurRadius: 12,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Text(
                          _libraryScrubLetter ?? '',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onPrimary,
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _setDeviceSort(_DeviceTrackSort sort) {
    if (_deviceSort == sort) return;
    final currentId = _current?.id;
    setState(() {
      _resetLibraryScrubberState();
      _deviceSort = sort;
      _device = _sortDeviceTracks(_device, sort: sort);
      if (_current?.source == 'device' && currentId != null) {
        final currentIndex = _device.indexWhere(
          (track) => track.id == currentId,
        );
        if (currentIndex >= 0) {
          _queue = List.of(_device);
          _queueIndex = currentIndex;
        }
      }
    });
    _publishQueueSnapshot();
    unawaited(_saveLibrary());
    _scheduleLibraryScrubberVisibilityCheck();
  }

  void _reorderDeviceTracks(int oldIndex, int newIndex) {
    if (oldIndex < 0 ||
        oldIndex >= _device.length ||
        newIndex < 0 ||
        newIndex >= _device.length ||
        oldIndex == newIndex) {
      return;
    }
    final currentId = _current?.id;
    setState(() {
      final track = _device.removeAt(oldIndex);
      _device.insert(newIndex, track);
      _deviceSort = _DeviceTrackSort.manual;
      if (_current?.source == 'device' && currentId != null) {
        final currentIndex = _device.indexWhere((item) => item.id == currentId);
        if (currentIndex >= 0) {
          _queue = List.of(_device);
          _queueIndex = currentIndex;
        }
      }
    });
    _publishQueueSnapshot();
    unawaited(_saveLibrary());
  }

  Future<void> _openCatalogEntity(
    SearchEntity entity, {
    int? parentIndex,
  }) async {
    if (entity.id.isEmpty && entity.title.isEmpty) return;
    final previousEntity = _catalogEntity;
    final previousAlbum = _albumDetails;
    final previousArtist = _artistDetails;
    final previousParentIndex = _catalogParentIndex;
    final shouldPushCurrentRoute =
        previousEntity != null &&
        !_catalogLoading &&
        (previousAlbum != null || previousArtist != null);
    setState(() {
      if (shouldPushCurrentRoute) {
        _catalogHistory.add((
          entity: previousEntity,
          album: previousAlbum,
          artist: previousArtist,
          parentIndex: previousParentIndex,
          error: _catalogError,
        ));
      }
      _catalogEntity = entity;
      _albumDetails = null;
      _artistDetails = null;
      _catalogError = null;
      _catalogLoading = true;
      _catalogParentIndex = parentIndex ?? _navIndex;
      _navIndex = entity.type == 'album' ? 4 : 5;
    });
    try {
      final api = LumaApi(_client, _baseUrl);
      if (entity.type == 'album') {
        if (entity.id.isEmpty) {
          throw const LumaApiException('This album has no catalog ID yet.');
        }
        final details = await api.album(entity.id);
        if (!mounted || _catalogEntity?.id != entity.id) return;
        setState(() {
          _albumDetails = details;
          _catalogLoading = false;
        });
      } else {
        final details = await api.artist(id: entity.id, name: entity.title);
        if (!mounted || _catalogEntity?.title != entity.title) return;
        setState(() {
          _artistDetails = details;
          _catalogLoading = false;
        });
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _catalogLoading = false;
        _catalogError = '$error';
      });
    }
  }

  Future<void> _openAlbumFromTrack(Track track, {int? parentIndex}) async {
    var album = track.album.trim();
    var albumId = track.albumId.trim();
    final missingAlbum =
        album.isEmpty || album.toLowerCase() == 'single' || albumId.isEmpty;
    if (missingAlbum && _baseUrl.isEmpty) return;
    if (missingAlbum) {
      final previousEntity = _catalogEntity;
      final previousAlbum = _albumDetails;
      final previousArtist = _artistDetails;
      final previousParentIndex = _catalogParentIndex;
      final shouldPushCurrentRoute =
          previousEntity != null &&
          !_catalogLoading &&
          (previousAlbum != null || previousArtist != null);
      setState(() {
        if (shouldPushCurrentRoute) {
          _catalogHistory.add((
            entity: previousEntity,
            album: previousAlbum,
            artist: previousArtist,
            parentIndex: previousParentIndex,
            error: _catalogError,
          ));
        }
        _catalogEntity = SearchEntity(
          type: 'album',
          id: '',
          title: album.isEmpty || album.toLowerCase() == 'single'
              ? '${track.artist} albums'
              : album,
          artist: track.artist,
          cover: track.cover,
        );
        _catalogError = null;
        _catalogLoading = true;
        _albumDetails = null;
        _artistDetails = null;
        _catalogParentIndex = parentIndex ?? _navIndex;
      });
      try {
        final api = LumaApi(_client, _baseUrl);
        final artist = await api.artist(name: track.artist);
        String primaryTitle(String value) =>
            _catalogKey(value)
                .replaceFirst(RegExp(r'\b(feat|ft)\b.*$'), '')
                .trim();
        final matchingTrack = artist.topTracks.where((candidate) {
          return candidate.id == track.id ||
              _catalogKey(candidate.title) == _catalogKey(track.title) ||
              primaryTitle(candidate.title) == primaryTitle(track.title);
        }).firstOrNull;
        if (matchingTrack != null && matchingTrack.albumId.isNotEmpty) {
          albumId = matchingTrack.albumId;
          album = matchingTrack.album;
        }

        if (albumId.isEmpty) {
          final artistAlbum = artist.albums.where((candidate) {
            return candidate.title.trim().isNotEmpty &&
                candidate.title.toLowerCase() != 'single' &&
                candidate.title.toLowerCase() == album.toLowerCase();
          }).firstOrNull;
          if (artistAlbum != null) albumId = artistAlbum.id;
        }

        if (albumId.isEmpty &&
            album.isNotEmpty &&
            album.toLowerCase() != 'single') {
          final bundle = await api.searchBundle(
            '${track.artist} $album',
            trackLimit: 2,
            entityLimit: 12,
          );
          final wanted = _catalogKey(album);
          final match = bundle.albums.cast<SearchEntity?>().firstWhere(
            (candidate) =>
                candidate != null && _catalogKey(candidate.title) == wanted,
            orElse: () => null,
          );
          if (match != null) albumId = match.id;
        }
        if (albumId.isEmpty) {
          final bundle = await api.searchBundle(
            '${track.artist} ${track.title} album',
            trackLimit: 1,
            entityLimit: 12,
          );
          final artistAlbum = bundle.albums.where((candidate) {
            final artistKey = _catalogKey(track.artist.split(',').first);
            final candidateArtist = _catalogKey(candidate.artist);
            return candidate.id.isNotEmpty &&
                candidate.title.toLowerCase() != 'single' &&
                (candidateArtist.isEmpty ||
                    candidateArtist.contains(artistKey) ||
                    artistKey.contains(candidateArtist));
          }).firstOrNull;
          if (artistAlbum != null) {
            albumId = artistAlbum.id;
            album = artistAlbum.title;
          }
        }
        if (albumId.isEmpty) {
          throw const LumaApiException(
            'The catalog does not link this song to an album yet.',
          );
        }
        album = album.isEmpty || album.toLowerCase() == 'single'
            ? artist.albums
                      .where((candidate) => candidate.id == albumId)
                      .firstOrNull
                      ?.title ??
                  track.album
            : album;
      } catch (error) {
        if (!mounted) return;
        setState(() {
          _catalogLoading = false;
          _catalogError = '$error';
        });
        return;
      }
    }
    await _openCatalogEntity(
      SearchEntity(
        type: 'album',
        id: albumId,
        title: album,
        artist: track.artist,
        cover: track.cover,
      ),
      parentIndex: parentIndex,
    );
  }

  String _catalogKey(String value) =>
      value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

  String _albumLabel(Track track) {
    final album = track.album.trim();
    return album.isEmpty || album.toLowerCase() == 'single'
        ? track.title
        : album;
  }

  void _closeCatalogDetails() {
    if (_catalogHistory.isNotEmpty) {
      final previous = _catalogHistory.removeLast();
      setState(() {
        _catalogEntity = previous.entity;
        _albumDetails = previous.album;
        _artistDetails = previous.artist;
        _catalogError = previous.error;
        _catalogLoading = false;
        _catalogParentIndex = previous.parentIndex;
        _navIndex = previous.entity.type == 'album' ? 4 : 5;
      });
      return;
    }
    setState(() {
      _catalogEntity = null;
      _albumDetails = null;
      _artistDetails = null;
      _catalogLoading = false;
      _catalogError = null;
      _navIndex = _catalogParentIndex;
    });
  }

  Future<void> _saveOffline(Track track) async {
    if (track.isLocal || _baseUrl.isEmpty) return;
    try {
      await ref
          .read(offlineTracksProvider.notifier)
          .download(track, baseUrl: _baseUrl);
      if (!mounted) return;
      _showFeedback('${track.title} is ready offline.');
    } catch (error) {
      if (mounted) {
        final sourceError = error is OfflineSourceUnavailableException
            ? error
            : null;
        _showFeedback(
          sourceError?.message ?? 'Could not save this song. Check your connection and available storage.',
          actionLabel: sourceError == null ? null : 'Play online',
          onAction: sourceError == null
              ? null
              : () => unawaited(_play(track, [track])),
        );
      }
    }
  }

  void _showFeedback(
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 4),
          action: actionLabel == null || onAction == null
              ? null
              : SnackBarAction(label: actionLabel, onPressed: onAction),
        ),
      );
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
    await ref.read(offlineTracksProvider.notifier).remove(saved);
    _showFeedback('${track.title} was removed from downloads.');
  }

  Track _resolvePlayableTrack(Track requested) => requested.isLocal
      ? requested
      : _offline.where((item) => item.id == requested.id).firstOrNull ??
            requested;

  void _updateSystemTrack(Track track) {
    _audioHandler.updateTrack(track);
    if (_baseUrl.isNotEmpty &&
        Uri.tryParse(track.cover.trim())?.scheme == 'https' &&
        _systemArtworkRequests.add(track.id)) {
      final offlineLibrary = ref.read(offlineTracksProvider.notifier);
      final artwork = track.isOffline
          ? offlineLibrary.ensureArtwork(
              track,
              baseUrl: _baseUrl,
              client: _client,
            )
          : offlineLibrary.cacheArtworkForSystem(
              track,
              baseUrl: _baseUrl,
              client: _client,
            );
      unawaited(
        artwork
            .then((updated) {
              if (!mounted ||
                  _current?.id != track.id ||
                  updated.cover == track.cover) {
                return;
              }
              setState(() => _current = updated);
              _audioHandler.updateTrack(updated);
            })
            .catchError((_) {})
            .whenComplete(() => _systemArtworkRequests.remove(track.id)),
      );
      return;
    }
    if (!track.isLocal || track.cover.trim().isNotEmpty) return;
    unawaited(
      ref
          .read(localAudioRepositoryProvider)
          .artworkFor(track)
          .then((path) {
            if (path == null || !mounted || _current?.id != track.id) return;
            _audioHandler.updateTrack(track, artworkPath: path);
          })
          .catchError((_) {}),
    );
  }

  Future<void> _backfillDownloadedArtwork() async {
    if (_baseUrl.isEmpty) return;
    final candidates = _offline
        .where((track) => Uri.tryParse(track.cover.trim())?.scheme == 'https')
        .take(120)
        .where((track) => _artworkBackfillRequests.add(track.id))
        .toList(growable: false);
    if (candidates.isEmpty) return;

    var nextIndex = 0;
    Future<void> worker() async {
      while (nextIndex < candidates.length) {
        final track = candidates[nextIndex++];
        try {
          final updated = await ref
              .read(offlineTracksProvider.notifier)
              .ensureArtwork(track, baseUrl: _baseUrl, client: _client);
          if (mounted && _current?.id == updated.id) {
            setState(() => _current = updated);
            _audioHandler.updateTrack(updated);
          }
        } catch (_) {
          // A failed artwork request must not block the downloaded audio list.
        } finally {
          _artworkBackfillRequests.remove(track.id);
        }
      }
    }

    await Future.wait(
      List.generate(min(3, candidates.length), (_) => worker()),
    );
  }

  Future<void> _play(Track track, List<Track> queue) async {
    final requestTimer = Stopwatch()..start();
    _djTransitionGeneration++;
    _djMixStarting = false;
    final playable = _resolvePlayableTrack(track);
    if (_maintenanceMode &&
        !playable.isLocal &&
        !_offline.any((item) => item.id == playable.id)) {
      if (mounted) {
        setState(
          () => _message =
              'Maintenance is active. Only downloads and local files can play.',
        );
      }
      return;
    }
    final sequence = <Track>[];
    for (final item in queue) {
      final resolved = _resolvePlayableTrack(item);
      if (sequence.every(
        (existing) => _queueTrackKey(existing) != _queueTrackKey(resolved),
      )) {
        sequence.add(resolved);
      }
    }
    sequence.removeWhere((item) {
      if (playable.isLocal) {
        return !item.isLocal || item.source != playable.source;
      }
      return item.isLocal;
    });
    var activeIndex = sequence.indexWhere(
      (item) => _queueTrackKey(item) == _queueTrackKey(playable),
    );
    if (activeIndex < 0) {
      sequence.add(playable);
      activeIndex = sequence.length - 1;
    }
    setState(() {
      _current = playable;
      _queue = sequence.take(150).toList();
      _queueIndex = activeIndex.clamp(0, _queue.length - 1).toInt();
      _lyrics = [];
      _lyricsLoading = false;
      _lyricsError = null;
      _lyricsTrackId = playable.id;
      _lyricsRequestGeneration++;
      _preparingTrackId = playable.id;
    });
    _updateSystemTrack(playable);
    _recordTrackPlay(playable);
    if (playable.isLocal) _ensureLocalQueueBuffer();
    _saveLibrary();
    try {
      await _playback.playTrack(
        track: playable,
        baseUrl: _baseUrl,
        volume: _volume,
      );
      developer.log(
        'stage=flutter_play_command_returned source=${playable.source} '
        'track=${playable.id} ms=${requestTimer.elapsedMilliseconds}',
        name: 'luma.audio.performance',
      );
      unawaited(_ensureQueueBuffer());
      if (playable.isLocal) _ensureLocalQueueBuffer();
      final nextIndex = _currentQueueIndex + 1;
      if (nextIndex > 0 && nextIndex < _queue.length) {
        unawaited(_prepareNextTrack(_queue[nextIndex]));
      }
    } catch (error) {
      developer.log(
        'stage=playback_failed source=${playable.source} track=${playable.id}',
        name: 'luma.audio.playback',
        error: error,
      );
      _showFeedback(
        '“${playable.title}” could not be played. Its source may be unavailable; check your connection or try another version.',
      );
    } finally {
      if (mounted && _preparingTrackId == playable.id) {
        setState(() => _preparingTrackId = null);
      }
    }
  }

  Future<void> _togglePlayback() async {
    if (_current == null) return;
    if (_playback.isPlaying) {
      await _playback.pause();
    } else if (_player.processingState == ProcessingState.idle) {
      await _play(_current!, _queue.isEmpty ? _visibleTracks : _queue);
    } else {
      await _playback.play();
      if (!_playback.isPlaying && mounted) {
        setState(
          () => _message =
              'Android blocked audio playback. Check the media volume.',
        );
      }
    }
  }

  Track? _previousRecentTrack({String? source}) {
    for (final track in _recent) {
      if (track.id == _current?.id) continue;
      if (source != null && track.source != source) continue;
      return track;
    }
    return null;
  }

  void _playPreviousFromHistory(Track previous) {
    final activeIndex = _currentQueueIndex;
    final beforeActive = activeIndex < 0
        ? const <Track>[]
        : _queue.take(activeIndex).toList();
    final afterActive = activeIndex < 0
        ? _queue
        : _queue.skip(activeIndex + 1).toList();
    final ordered = <Track>[];
    final seen = <String>{};
    void add(Track track) {
      if (seen.add(_queueTrackKey(track))) ordered.add(track);
    }

    for (final track in beforeActive) {
      if (track.id != previous.id) add(track);
    }
    add(previous);
    if (_current case final current?) add(current);
    for (final track in afterActive) {
      if (track.id != previous.id) add(track);
    }

    setState(() {
      _queue = ordered.take(150).toList();
      _queueIndex = _queue.indexWhere(
        (track) => _queueTrackKey(track) == _queueTrackKey(previous),
      );
    });
    _publishQueueSnapshot();
    unawaited(_saveLibrary());
    unawaited(_play(previous, _queue));
  }

  void _step(int direction) {
    if (_current == null) return;
    if (_playback.isTransitioning) {
      // A manual skip is handled by _play(), which cancels the standby player
      // before replacing the active source.
      final index = _adjacentQueueIndex(
        _currentQueueIndex,
        direction.sign,
        localOnly: _current!.isLocal,
        source: _current!.isLocal ? _current!.source : null,
      );
      if (index >= 0) unawaited(_play(_queue[index], _queue));
      if (index < 0 && direction < 0) {
        final previous = _previousRecentTrack(
          source: _current!.isLocal ? _current!.source : null,
        );
        if (previous != null) _playPreviousFromHistory(previous);
      }
      return;
    }
    final currentIndex = _currentQueueIndex;
    if (_current!.isLocal) {
      var localIndex = _adjacentQueueIndex(
        currentIndex,
        direction.sign,
        localOnly: true,
        source: _current!.source,
      );
      if (localIndex < 0 && direction > 0) {
        _ensureLocalQueueBuffer();
        localIndex = _adjacentQueueIndex(
          _currentQueueIndex,
          1,
          localOnly: true,
          source: _current!.source,
        );
      }
      if (localIndex >= 0) {
        unawaited(_play(_queue[localIndex], _queue));
      } else if (direction < 0) {
        final previous = _previousRecentTrack(source: _current!.source);
        if (previous != null) _playPreviousFromHistory(previous);
      } else if (direction > 0 && mounted) {
        setState(() => _message = 'End of this local listening queue.');
      }
      return;
    }
    if (direction < 0) {
      if (currentIndex <= 0) {
        final previous = _previousRecentTrack();
        if (previous != null) _playPreviousFromHistory(previous);
        return;
      }
      final previousIndex = currentIndex - 1;
      unawaited(_play(_queue[previousIndex], _queue));
      return;
    }
    final firstUpcoming = currentIndex + 1;
    if (firstUpcoming >= _queue.length) {
      unawaited(_fetchMoreDiscover(autoplay: true, quiet: true));
      return;
    }
    // Shuffle is applied to the upcoming queue when the mode changes. Advancing
    // sequentially through that reordered list keeps the visible queue and the
    // Previous button aligned with what actually played.
    unawaited(_play(_queue[firstUpcoming], _queue));
  }

  void _toggleLike(Track track) {
    setState(() {
      final liked = List<Track>.of(_liked);
      final removedLikedIds = Set<String>.of(_removedLikedIds);
      final likedChanges = _likedChanges.map(
        (id, change) => MapEntry(id, Map<String, dynamic>.of(change)),
      );
      if (liked.any((item) => item.id == track.id)) {
        liked.removeWhere((item) => item.id == track.id);
        removedLikedIds.add(track.id);
      } else {
        liked.insert(0, track);
        removedLikedIds.remove(track.id);
      }
      final previousTimestamp = likedChanges[track.id]?['updatedAt'];
      final now = DateTime.now().millisecondsSinceEpoch;
      likedChanges[track.id] = {
        'liked': liked.any((item) => item.id == track.id),
        'updatedAt': max(
          now,
          previousTimestamp is num ? previousTimestamp.toInt() + 1 : now,
        ),
      };
      _liked = liked;
      _removedLikedIds = removedLikedIds;
      _likedChanges = likedChanges;
    });
    final profileId = _cloudProfileId;
    // Persist the optimistic change on-device before attempting any network
    // sync. The profile sync repository writes a durable outbox entry before
    // it contacts the backend, so a stopped Docker service cannot lose a like.
    unawaited(
      _saveLibrary(syncCloud: false)
          .then((_) async {
            if (profileId == null || _googleAccount == null) return;
            await ref
                .read(profileSyncRepositoryProvider)
                .saveSnapshot(profileId, _cloudSnapshot());
          })
          .catchError((Object _) {
            if (!mounted) return;
            setState(() {
              _message =
                  'Like is shown, but could not be saved on this device.';
            });
          }),
    );
  }

  bool _isLiked(Track track) => _liked.any((item) => item.id == track.id);

  Future<void> _importPlaylist() async {
    final urlController = TextEditingController();
    final repository = PlaylistImportRepository(_client, _baseUrl);
    final imported = await showDialog<Object>(
      context: context,
      builder: (dialogContext) {
        var busy = false;
        var error = '';
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final spotifyArtistId = PlaylistImportRepository.spotifyArtistId(
              urlController.text,
            );
            final spotify = PlaylistImportRepository.isSpotifyImportUrl(
              urlController.text,
            );
            return AlertDialog(
              title: const Text('Bring music to Luma'),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Paste a Spotify artist link to explore their profile, songs and releases. Spotify tracks and playlists, plus YouTube Music tracks and playlists, can be imported to your library.',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: urlController,
                        autofocus: true,
                        keyboardType: TextInputType.url,
                        textInputAction: TextInputAction.next,
                        onChanged: (_) => setDialogState(() => error = ''),
                        decoration: const InputDecoration(
                          labelText: 'Music link',
                          hintText: 'Spotify artist, track, playlist or YouTube Music track / playlist URL',
                          prefixIcon: Icon(Icons.link_rounded),
                        ),
                      ),
                      if (spotifyArtistId != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          'This opens a Spotify artist profile. Each track is checked against Luma before playback is offered.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ] else if (PlaylistImportRepository.isYouTubeMusicTrackUrl(
                        urlController.text,
                      )) ...[
                        const SizedBox(height: 8),
                        Text(
                          'This YouTube Music track will be saved as a one-song playlist in Luma.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ] else if (spotify) ...[
                        const SizedBox(height: 8),
                        Text(
                          'Spotify imports use public metadata. Luma does not copy Spotify audio; a single track is saved as a one-song playlist.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                      if (busy) ...[
                        const SizedBox(height: 18),
                        const LinearProgressIndicator(),
                        const SizedBox(height: 8),
                        Text(
                          spotifyArtistId != null
                              ? 'Loading Spotify artist and releases…'
                              : spotify
                              ? 'Reading Spotify details and matching tracks…'
                              : PlaylistImportRepository.isYouTubeMusicTrackUrl(
                                  urlController.text,
                                )
                              ? 'Reading track details…'
                              : 'Loading playlist tracks…',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                      if (error.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Text(
                          error,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: busy ? null : () => Navigator.pop(dialogContext),
                  child: const Text('Cancel'),
                ),
                FilledButton.icon(
                  onPressed: busy
                      ? null
                      : () async {
                          if (urlController.text.trim().isEmpty) {
                            setDialogState(
                              () => error = 'Paste a Spotify artist, track or playlist link, or a YouTube Music track or playlist link.',
                            );
                            return;
                          }
                          setDialogState(() {
                            busy = true;
                            error = '';
                          });
                          try {
                            if (spotifyArtistId != null) {
                              final artist = await LumaApi(
                                _client,
                                _baseUrl,
                              ).spotifyArtist(spotifyArtistId);
                              if (dialogContext.mounted) {
                                Navigator.pop(dialogContext, artist);
                              }
                              return;
                            }
                            final result = await repository.importFromUrl(
                              urlController.text,
                            );
                            if (dialogContext.mounted) {
                              Navigator.pop(dialogContext, result);
                            }
                          } catch (cause) {
                            if (dialogContext.mounted) {
                              setDialogState(() {
                                busy = false;
                                error = '$cause';
                              });
                            }
                          }
                        },
                  icon: busy
                      ? const SizedBox.square(
                          dimension: 15,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.file_download_outlined),
                  label: Text(
                    busy
                        ? 'Loading'
                        : PlaylistImportRepository.spotifyArtistId(
                                urlController.text,
                              ) !=
                              null
                        ? 'View artist'
                        : 'Import',
                  ),
                ),
              ],
            );
          },
        );
      },
    );
    urlController.dispose();
    if (imported == null || !mounted) return;

    if (imported is SpotifyArtistDetails) {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (routeContext) => ValueListenableBuilder<Color>(
            valueListenable: widget.artworkAccent,
            builder: (context, accent, _) => Theme(
              data: _themeWithAccent(routeContext, accent),
              child: SpotifyArtistScreen(
                details: imported,
                api: LumaApi(_client, _baseUrl),
                onPlay: _play,
              ),
            ),
          ),
        ),
      );
      return;
    }
    if (imported is! ImportedPlaylist) return;

    if (imported.tracks.isEmpty) {
      await _showPlaylistImportSummary(imported, playlistSaved: false);
      return;
    }

    final importDescription =
        'Imported from ${imported.provider == 'spotify' ? 'Spotify' : 'YouTube Music'} · ${imported.sourceUrl}';
    final existingIndex = _playlists.indexWhere(
      (item) => item.description == importDescription,
    );
    final existing = existingIndex < 0 ? null : _playlists[existingIndex];
    final existingTrackIds = existing == null
        ? <String>{}
        : existing.tracks.map((track) => track.id).toSet();
    final additions = imported.tracks
        .where((track) => existingTrackIds.add(track.id))
        .toList(growable: false);
    final playlist = existing == null
        ? Playlist(
            id: 'import-${DateTime.now().microsecondsSinceEpoch}',
            name: imported.name.substring(0, min(60, imported.name.length)),
            description: importDescription,
            coverUrl: imported.tracks.first.cover,
            tracks: imported.tracks,
            createdAt: DateTime.now(),
          )
        : existing.copyWith(tracks: [...existing.tracks, ...additions]);
    final details = <String>[
      if (existing == null)
        '${imported.matchedCount} ${imported.matchedCount == 1 ? 'song' : 'songs'} imported'
      else
        '${additions.length} new ${additions.length == 1 ? 'song' : 'songs'} added to the existing import',
      if (imported.unmatchedCount > 0)
        '${imported.unmatchedCount} not found in Luma',
      if (imported.duplicateCount > 0)
        '${imported.duplicateCount} duplicates skipped',
      if (imported.unavailableCount > 0)
        '${imported.unavailableCount} unavailable at source',
      if (imported.unsupportedCount > 0)
        '${imported.unsupportedCount} unsupported items skipped',
      if (imported.unprocessedTrackCount > 0)
        '${imported.unprocessedTrackCount} source tracks not returned',
      if (imported.truncated)
        'checked ${imported.checkedTrackCount} of ${imported.sourceTrackCount}',
    ].join(' · ');
    setState(() {
      _playlists = existing == null
          ? [..._playlists, playlist]
          : _playlists
                .map((item) => item.id == playlist.id ? playlist : item)
                .toList(growable: false);
      _selectedPlaylistId = playlist.id;
      _clearLibraryTrackSearch();
      _navIndex = 2;
      _libraryIndex = 4;
      _message = '$details. The imported playlist is ready in Your playlists.';
    });
    await _saveLibrary();
    if (mounted) {
      await _showPlaylistImportSummary(imported, playlistSaved: true);
    }
  }

  Future<void> _showPlaylistImportSummary(
    ImportedPlaylist imported, {
    required bool playlistSaved,
  }) async {
    final diagnosticSections =
        <({String title, int count, List<UnmatchedPlaylistTrack> tracks})>[
          (
            title: 'Not found in Luma',
            count: imported.unmatchedCount,
            tracks: imported.unmatched,
          ),
          (
            title: 'Unavailable from source',
            count: imported.unavailableCount,
            tracks: imported.unavailable,
          ),
          (
            title: 'Unsupported source items',
            count: imported.unsupportedCount,
            tracks: imported.unsupported,
          ),
          (
            title: 'Already in this playlist',
            count: imported.duplicateCount,
            tracks: imported.duplicates,
          ),
        ].where((section) => section.count > 0).toList(growable: false);
    final listHeight = min(360.0, MediaQuery.sizeOf(context).height * .42);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(playlistSaved ? 'Playlist imported' : 'No tracks matched'),
        content: SizedBox(
          width: 460,
          height: min(560.0, MediaQuery.sizeOf(context).height * .68),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  playlistSaved
                      ? '${imported.matchedCount} of ${imported.sourceTrackCount} ${imported.sourceTrackCount == 1 ? 'track' : 'tracks'} were added to Luma.'
                      : 'Luma could not find a playable match for ${imported.sourceTrackCount == 1 ? 'this track' : 'any of the ${imported.sourceTrackCount} tracks'}.',
                ),
                const SizedBox(height: 10),
                Text(
                  'Checked ${imported.checkedTrackCount}: ${imported.matchedCount} imported · ${imported.unmatchedCount} not found · ${imported.duplicateCount} duplicates · ${imported.unavailableCount} unavailable · ${imported.unsupportedCount} unsupported.',
                  style: Theme.of(dialogContext).textTheme.bodySmall,
                ),
                if (imported.unprocessedTrackCount > 0) ...[
                  const SizedBox(height: 10),
                  Text(
                    '${imported.unprocessedTrackCount} source tracks were not returned by the provider. Luma could not inspect them; they are not counted as “not found.”',
                    style: Theme.of(dialogContext).textTheme.bodySmall
                        ?.copyWith(
                          color: Theme.of(dialogContext).colorScheme.tertiary,
                        ),
                  ),
                ],
                if (imported.accountingGapCount > 0) ...[
                  const SizedBox(height: 8),
                  Text(
                    '${imported.accountingGapCount} returned entries could not be classified. They were not marked as imported.',
                    style: Theme.of(dialogContext).textTheme.bodySmall
                        ?.copyWith(
                          color: Theme.of(dialogContext).colorScheme.error,
                        ),
                  ),
                ],
                if (imported.truncated) ...[
                  const SizedBox(height: 8),
                  Text(
                    imported.checkedTrackCount >= 2000
                        ? 'Luma’s import limit is 2,000 tracks per playlist. Checked ${imported.checkedTrackCount} of ${imported.sourceTrackCount} source tracks.'
                        : 'The source returned ${imported.checkedTrackCount} of ${imported.sourceTrackCount} tracks. The import is incomplete; try again later or split the source playlist.',
                  ),
                ],
                for (final section in diagnosticSections) ...[
                  const SizedBox(height: 10),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: EdgeInsets.zero,
                    title: Text('${section.title} (${section.count})'),
                    children: [
                      if (section.tracks.isEmpty)
                        const ListTile(
                          dense: true,
                          title: Text(
                            'The provider did not include song details.',
                          ),
                        )
                      else
                        SizedBox(
                          height: listHeight,
                          child: ListView.separated(
                            itemCount: section.tracks.length,
                            separatorBuilder: (_, _) =>
                                const Divider(height: 1),
                            itemBuilder: (context, index) {
                              final track = section.tracks[index];
                              return ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  track.title.isEmpty
                                      ? 'Track name unavailable'
                                      : track.title,
                                ),
                                subtitle: Text(
                                  [
                                    if (track.artist.isNotEmpty) track.artist,
                                    if (track.reason.isNotEmpty) track.reason,
                                  ].join(' · '),
                                ),
                              );
                            },
                          ),
                        ),
                      if (section.count > section.tracks.length)
                        ListTile(
                          dense: true,
                          title: Text(
                            'The provider returned details for ${section.tracks.length} of ${section.count} items.',
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Playlist? get _selectedPlaylist => _playlists
      .where((playlist) => playlist.id == _selectedPlaylistId)
      .firstOrNull;

  Future<void> _createPlaylist({
    Track? firstTrack,
    List<Track>? initialTracks,
  }) async {
    final playlistTracks =
        initialTracks?.toList(growable: false) ??
        (firstTrack == null ? const <Track>[] : <Track>[firstTrack]);
    final canPublish = playlistTracks.every((track) => !track.isLocal);
    final controller = TextEditingController();
    var accentColorIndex = -1;
    var isPublic = false;
    final draft = await showModalBottomSheet<_NewPlaylistDraft>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      sheetAnimationStyle: _sheetAnimation(context),
      backgroundColor: LumaColors.surface,
      showDragHandle: true,
      builder: (sheetContext) => ValueListenableBuilder<Color>(
        valueListenable: widget.artworkAccent,
        builder: (context, activeAccent, _) => Theme(
          data: _themeWithAccent(sheetContext, activeAccent),
          child: StatefulBuilder(
            builder: (context, setSheetState) {
              final accent = _playlistAccentColor(accentColorIndex);
              final previewTrack =
                  playlistTracks.firstOrNull ?? _current ?? _liked.firstOrNull;
              final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
              void submit() {
                final name = controller.text.trim();
                if (name.isEmpty) return;
                Navigator.pop(sheetContext, (
                  name: name,
                  accentColorIndex: accentColorIndex,
                  isPublic: isPublic,
                ));
              }

              return SafeArea(
                top: false,
                bottom: false,
                child: Padding(
                  padding: EdgeInsets.only(
                    bottom: bottomInset + _sheetBottomClearance(context),
                  ),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 520),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'New playlist',
                                    style: Theme.of(context)
                                        .textTheme
                                        .headlineSmall,
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Close',
                                  onPressed: () => Navigator.pop(sheetContext),
                                  icon: const Icon(Icons.close_rounded),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            AnimatedContainer(
                              duration: LumaMotion.duration(
                                context,
                                const Duration(milliseconds: 180),
                              ),
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: .12),
                                borderRadius: BorderRadius.circular(
                                  LumaRadii.card,
                                ),
                              ),
                              child: Row(
                                children: [
                                  _playlistArtwork(
                                    previewTrack?.cover,
                                    size: 64,
                                    placeholderColor: accent,
                                    fallbackLabel:
                                        controller.text.trim().isEmpty
                                        ? 'Luma'
                                        : controller.text.trim(),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          controller.text.trim().isEmpty
                                              ? 'Playlist name'
                                              : controller.text.trim(),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleMedium,
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          '${_songCount(playlistTracks.length)} · ${isPublic ? 'Public' : 'Private'}',
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall,
                                        ),
                                      ],
                                    ),
                                  ),
                                  Icon(
                                    isPublic
                                        ? Icons.public_rounded
                                        : Icons.lock_outline_rounded,
                                    color: accent,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 18),
                            TextField(
                              controller: controller,
                              autofocus: true,
                              maxLength: 60,
                              textInputAction: TextInputAction.done,
                              onChanged: (_) => setSheetState(() {}),
                              onSubmitted: (_) => submit(),
                              decoration: const InputDecoration(
                                labelText: 'Playlist name',
                                hintText: 'e.g. Night drive',
                                prefixIcon: Icon(Icons.queue_music_rounded),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Color',
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                            const SizedBox(height: 8),
                            SizedBox(
                              height: 52,
                              child: ListView(
                                scrollDirection: Axis.horizontal,
                                children: [
                                  for (final colorIndex in [
                                    -1,
                                    ...List<int>.generate(
                                      LumaColors.profilePalette.length,
                                      (index) => index,
                                    ),
                                  ])
                                    Padding(
                                      padding: const EdgeInsets.only(right: 8),
                                      child: _playlistColorChoice(
                                        color: _playlistAccentColor(colorIndex),
                                        selected:
                                            accentColorIndex == colorIndex,
                                        onTap: () => setSheetState(
                                          () => accentColorIndex = colorIndex,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 8),
                            SwitchListTile.adaptive(
                              contentPadding: EdgeInsets.zero,
                              value: isPublic,
                              activeTrackColor: widget.artworkAccent.value,
                              activeThumbColor: LumaColors.background,
                              onChanged: canPublish
                                  ? (value) =>
                                        setSheetState(() => isPublic = value)
                                  : null,
                              title: const Text('Public playlist'),
                              subtitle: Text(
                                !canPublish
                                    ? 'This sequence includes local files and can only be saved privately.'
                                    : isPublic
                                    ? 'Share it with Luma listeners.'
                                    : 'Only you can see this playlist.',
                              ),
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton(
                                    onPressed: () =>
                                        Navigator.pop(sheetContext),
                                    child: const Text('Cancel'),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: FilledButton.icon(
                                    onPressed: controller.text.trim().isEmpty
                                        ? null
                                        : submit,
                                    icon: const Icon(Icons.add_rounded),
                                    label: const Text('Create playlist'),
                                    style: FilledButton.styleFrom(
                                      backgroundColor:
                                          widget.artworkAccent.value,
                                      foregroundColor: LumaColors.background,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
    unawaited(Future<void>.delayed(LumaMotion.ui, controller.dispose));
    if (draft == null || !mounted) return;
    final cleanName = draft.name.trim();
    if (cleanName.isEmpty) return;
    final playlist = Playlist(
      id: '${DateTime.now().microsecondsSinceEpoch}-${cleanName.hashCode}',
      name: cleanName.substring(0, min(60, cleanName.length)),
      tracks: playlistTracks,
      createdAt: DateTime.now(),
      accentColorIndex: draft.accentColorIndex,
    );
    setState(() {
      _playlists = [..._playlists, playlist];
      _selectedPlaylistId = null;
      _clearLibraryTrackSearch();
      _libraryIndex = 4;
      _navIndex = 2;
      _message = initialTracks != null
          ? '${playlist.name} was created with ${_songCount(playlistTracks.length)} from your queue.'
          : firstTrack == null
          ? '${playlist.name} was created. Find it in Your playlists.'
          : '${playlist.name} was created with ${firstTrack.title}.';
    });
    await _saveLibrary();
    if (draft.isPublic && mounted) {
      await _togglePlaylistPublishing(playlist);
    }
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

  Future<void> _deletePlaylist(Playlist playlist) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete playlist?'),
        content: Text(
          '“${playlist.name}” and its saved track list will be removed from your library${playlist.published ? ' and Community playlists' : ''}.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete playlist'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    var communityRemovalQueued = false;
    if (playlist.published) {
      final account = ref.read(accountRepositoryProvider);
      final sync = ref.read(profileSyncRepositoryProvider);
      final profileId = _cloudProfileId ?? await account.deviceId();
      try {
        await account.publishPlaylist(
          profileId: profileId,
          playlist: playlist.copyWith(published: false).toJson(),
          publish: false,
        );
        await sync.removePendingPlaylistPublication(profileId, playlist.id);
      } on AccountRepositoryException catch (error) {
        final status = error.statusCode;
        if (status != null && status >= 400 && status < 500) {
          if (mounted) {
            setState(
              () => _message =
                  'Could not remove this playlist from Community playlists: $error',
            );
          }
          return;
        }
        await sync.enqueuePlaylistPublication(
          profileId: profileId,
          profileName: _profileName,
          avatarUrl: _profileAvatar,
          joinGoogleGroup: _googleAccount != null,
          playlist: playlist.copyWith(published: false).toJson(),
          publish: false,
        );
        communityRemovalQueued = true;
      } catch (_) {
        await sync.enqueuePlaylistPublication(
          profileId: profileId,
          profileName: _profileName,
          avatarUrl: _profileAvatar,
          joinGoogleGroup: _googleAccount != null,
          playlist: playlist.copyWith(published: false).toJson(),
          publish: false,
        );
        communityRemovalQueued = true;
      }
    }

    setState(() {
      _removedPlaylistIds = {..._removedPlaylistIds, playlist.id};
      if (_removedPlaylistIds.length > 1000) {
        _removedPlaylistIds = _removedPlaylistIds
            .skip(_removedPlaylistIds.length - 1000)
            .toSet();
      }
      _playlists = _playlists
          .where((item) => item.id != playlist.id)
          .toList(growable: false);
      if (_selectedPlaylistId == playlist.id) _selectedPlaylistId = null;
      _message = communityRemovalQueued
          ? '${playlist.name} was deleted here. Its community removal is queued until Luma reconnects.'
          : '${playlist.name} was deleted.';
    });
    await _saveLibrary();
  }

  Future<void> _editPlaylist(Playlist playlist) async {
    final nameController = TextEditingController(text: playlist.name);
    final descriptionController = TextEditingController(
      text: playlist.description,
    );
    final coverController = TextEditingController(
      text: playlist.coverUrl.startsWith('data:') ? '' : playlist.coverUrl,
    );
    var coverDataUrl = playlist.coverUrl.startsWith('data:')
        ? playlist.coverUrl
        : '';
    final updated = await showDialog<Playlist>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Edit playlist'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      _playlistArtwork(
                        coverDataUrl.isNotEmpty
                            ? coverDataUrl
                            : coverController.text,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            try {
                              final image = await _chooseImageDataUrl();
                              if (image != null && context.mounted) {
                                setDialogState(() {
                                  coverDataUrl = image;
                                  coverController.clear();
                                });
                              }
                            } catch (error) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('$error')),
                                );
                              }
                            }
                          },
                          icon: const Icon(
                            Icons.photo_library_outlined,
                            size: 18,
                          ),
                          label: const Text('Choose cover image'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: nameController,
                    maxLength: 60,
                    decoration: const InputDecoration(labelText: 'Name'),
                  ),
                  TextField(
                    controller: descriptionController,
                    maxLength: 180,
                    maxLines: 3,
                    decoration: const InputDecoration(labelText: 'Description'),
                  ),
                  TextField(
                    controller: coverController,
                    onChanged: (_) => setDialogState(() => coverDataUrl = ''),
                    keyboardType: TextInputType.url,
                    maxLength: 500,
                    decoration: const InputDecoration(
                      labelText: 'Cover image URL',
                      hintText: 'https://…',
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final cleanName = nameController.text.trim();
                if (cleanName.isEmpty) return;
                Navigator.pop(
                  dialogContext,
                  playlist.copyWith(
                    name: cleanName,
                    description: descriptionController.text.trim(),
                    coverUrl: coverDataUrl.isNotEmpty
                        ? coverDataUrl
                        : coverController.text.trim(),
                  ),
                );
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (updated == null || !mounted) return;
    setState(() {
      _playlists = _playlists
          .map((item) => item.id == playlist.id ? updated : item)
          .toList(growable: false);
    });
    await _saveLibrary();
  }

  Future<void> _togglePlaylistPublishing(Playlist playlist) async {
    if (!await _ensureGoogleForCommunity()) return;
    final account = ref.read(accountRepositoryProvider);
    final sync = ref.read(profileSyncRepositoryProvider);
    String? profileId = _cloudProfileId;
    final shouldPublish = !playlist.published;
    try {
      profileId ??= await account.deviceId();
      await _ensureCloudProfile(
        requestedId: profileId,
        joinGoogleGroup: _googleAccount != null,
        displayName: _profileName,
      );
      if (_cloudProfileId == null && _googleAccount != null) {
        _cloudProfileId = profileId;
        await account.setActiveProfileId(profileId);
      }
      await account.publishPlaylist(
        profileId: profileId,
        playlist: playlist.copyWith(published: shouldPublish).toJson(),
        publish: shouldPublish,
      );
      await sync.removePendingPlaylistPublication(profileId, playlist.id);
      _setPlaylistPublication(
        playlist,
        shouldPublish,
        message: shouldPublish
            ? '${playlist.name} is now in Community playlists.'
            : '${playlist.name} was removed from Community playlists.',
      );
    } catch (error) {
      if (error is AccountRepositoryException &&
          error.statusCode != null &&
          error.statusCode! >= 400 &&
          error.statusCode! < 500) {
        if (mounted) {
          setState(() => _message = 'Could not update playlist: $error');
        }
        return;
      }
      profileId ??= _cloudProfileId;
      if (profileId == null) return;
      await sync.enqueuePlaylistPublication(
        profileId: profileId,
        profileName: _profileName,
        avatarUrl: _profileAvatar,
        joinGoogleGroup: _googleAccount != null,
        playlist: playlist.copyWith(published: shouldPublish).toJson(),
        publish: shouldPublish,
      );
      _setPlaylistPublication(
        playlist,
        shouldPublish,
        message:
            'Saved on this device. ${playlist.name} will update in Community playlists when you’re back online.',
      );
    }
  }

  Future<bool> _ensureGoogleForCommunity() async {
    if (_googleAccount == null) {
      final connect = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Connect Google to publish'),
          content: const Text(
            'Community playlists are tied to a verified Google listener so other devices can show the right owner and profile.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Not now'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Connect Google'),
            ),
          ],
        ),
      );
      if (connect != true || !mounted) return false;
      await _connectGoogle();
    }
    final session = _googleAccount;
    final profileId = _cloudProfileId;
    if (session == null || profileId == null) return false;

    try {
      _listenerProfiles = await ref
          .read(accountRepositoryProvider)
          .listenerProfiles();
    } catch (_) {
      // The sign-in session itself remains authoritative while the profile list is offline.
    }
    final linked =
        session.profileId == profileId ||
        _listenerProfiles.any(
          (profile) => profile.id == profileId && profile.familySynced,
        );
    if (linked) return true;

    const message =
        'Choose a listener linked to this Google account in Account & sync before publishing.';
    if (mounted) {
      setState(() => _message = message);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text(message)));
    }
    return false;
  }

  void _setPlaylistPublication(
    Playlist playlist,
    bool published, {
    required String message,
  }) {
    if (!mounted) return;
    setState(() {
      _playlists = _playlists
          .map(
            (item) => item.id == playlist.id
                ? item.copyWith(published: published)
                : item,
          )
          .toList(growable: false);
      _message = message;
    });
    unawaited(_saveLibrary());
  }

  Future<void> _saveCollectionOffline(List<Track> tracks, String label) async {
    if (tracks.isEmpty) return;
    if (_baseUrl.isEmpty) {
      if (mounted) {
        setState(() => _message = 'Connect to Luma to download $label.');
      }
      return;
    }
    unawaited(
      ref
          .read(offlineDownloadQueueProvider.notifier)
          .downloadCollection(tracks: tracks, label: label, baseUrl: _baseUrl),
    );
  }

  Future<void> _showTrackActions(Track track) async {
    final action = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      sheetAnimationStyle: _sheetAnimation(context),
      builder: (sheetContext) => SafeArea(
        top: false,
        bottom: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            12,
            0,
            12,
            _sheetBottomClearance(sheetContext),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: double.infinity,
                margin: const EdgeInsets.fromLTRB(4, 2, 4, 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: LumaColors.surfaceRaised,
                  borderRadius: BorderRadius.circular(LumaRadii.card),
                ),
                child: Row(
                  children: [
                    TrackCover(track: track, size: 52, radius: 10),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(sheetContext).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            track.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(sheetContext).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'TRACK OPTIONS',
                            style: Theme.of(sheetContext).textTheme.labelSmall
                                ?.copyWith(letterSpacing: .8),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                leading: Icon(
                  _offline.any((item) => item.id == track.id)
                      ? Icons.download_done_rounded
                      : Icons.download_for_offline_outlined,
                ),
                title: Text(
                  _offline.any((item) => item.id == track.id)
                      ? 'Remove download'
                      : 'Save offline',
                ),
                onTap:
                    track.isLocal &&
                        !_offline.any((item) => item.id == track.id)
                    ? null
                    : () => Navigator.pop(sheetContext, 0),
              ),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                leading: const Icon(Icons.playlist_add_rounded),
                title: const Text('Play next'),
                subtitle: const Text('Add to the listening sequence'),
                onTap: () => Navigator.pop(sheetContext, 1),
              ),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                leading: const Icon(Icons.bookmark_add_outlined),
                title: const Text('Listen later'),
                subtitle: const Text(
                  'Add to the end of the listening sequence',
                ),
                onTap: () => Navigator.pop(sheetContext, 4),
              ),
              const Divider(),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                leading: const Icon(Icons.playlist_add_rounded),
                title: const Text('Add to playlist'),
                subtitle: Text(
                  _playlists.isEmpty
                      ? 'Choose or create a playlist'
                      : '${_playlists.length} ${_playlists.length == 1 ? 'playlist' : 'playlists'} available',
                ),
                onTap: () => Navigator.pop(sheetContext, 2),
              ),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                leading: const Icon(Icons.add_rounded),
                title: const Text('New playlist with this song'),
                onTap: () => Navigator.pop(sheetContext, 3),
              ),
              if (LumaShareLinks.canShareTrack(track)) ...[
                const Divider(),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                  leading: const Icon(Icons.link_rounded),
                  title: const Text('Copy song link'),
                  subtitle: const Text('Open this track on the Luma website'),
                  onTap: () => Navigator.pop(sheetContext, 5),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 0:
        return _toggleOffline(track);
      case 1:
        _enqueueTrack(track);
        return;
      case 2:
        return _showPlaylistPicker(track);
      case 3:
        return _createPlaylist(firstTrack: track);
      case 4:
        _enqueueTrack(track, listenLater: true);
        return;
      case 5:
        return _copyTrackLink(track);
    }
  }

  Future<void> _copyTrackLink(Track track) async {
    try {
      await Clipboard.setData(
        ClipboardData(text: LumaShareLinks.track(track).toString()),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Song link copied')));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This song does not have a web link')),
      );
    }
  }

  Future<void> _copyPlaylistLink(Playlist playlist) async {
    await _copyPublicPlaylistLink(playlist.id);
  }

  Future<void> _copyPublicPlaylistLink(String playlistId) async {
    try {
      await Clipboard.setData(
        ClipboardData(text: LumaShareLinks.playlist(playlistId).toString()),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Playlist link copied')));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not copy the playlist link')),
      );
    }
  }

  Future<void> _showPlaylistPicker(Track track) async {
    const createAction = '__create_playlist__';
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      sheetAnimationStyle: _sheetAnimation(context),
      builder: (sheetContext) => ValueListenableBuilder<Color>(
        valueListenable: widget.artworkAccent,
        builder: (context, accent, _) => Theme(
          data: _themeWithAccent(sheetContext, accent),
          child: SafeArea(
            top: false,
            bottom: false,
            child: SizedBox(
              height: min(MediaQuery.sizeOf(sheetContext).height * .7, 620),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  4,
                  20,
                  _sheetBottomClearance(sheetContext),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Add to playlist',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${track.title} · ${track.artist}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: LumaColors.muted),
                    ),
                    const SizedBox(height: 4),
                    ListTile(
                      leading: const Icon(Icons.add_rounded),
                      title: const Text('New playlist'),
                      onTap: () => Navigator.pop(sheetContext, createAction),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: _playlists.isEmpty
                          ? const Center(
                              child: Text(
                                'Your playlists will appear here.',
                                style: TextStyle(color: LumaColors.muted),
                              ),
                            )
                          : ListView.builder(
                              itemCount: _playlists.length,
                              itemBuilder: (_, index) {
                                final playlist = _playlists[index];
                                final alreadyAdded = playlist.tracks.any(
                                  (item) => item.id == track.id,
                                );
                                return ListTile(
                                  leading: const Icon(
                                    Icons.queue_music_rounded,
                                  ),
                                  title: Text(playlist.name),
                                  subtitle: Text(
                                    _songCount(playlist.tracks.length),
                                  ),
                                  trailing: alreadyAdded
                                      ? const Icon(Icons.check_rounded)
                                      : null,
                                  enabled: !alreadyAdded,
                                  onTap: () =>
                                      Navigator.pop(sheetContext, playlist.id),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == createAction) {
      await _createPlaylist(firstTrack: track);
      return;
    }
    final playlist = _playlists.where((item) => item.id == action).firstOrNull;
    if (playlist == null) return;
    await _addToPlaylist(playlist, track);
    if (mounted) {
      setState(() => _message = 'Added ${track.title} to ${playlist.name}.');
    }
  }

  Future<Track?> _catalogTrackForLyrics(Track track) async {
    if (!track.isLocal) return track;
    if (track.source == 'offline' && track.id.length == 11) return track;
    if (_baseUrl.isEmpty || track.title.trim().isEmpty) return null;

    final bundle = await LumaApi(_client, _baseUrl).searchBundle(
      '${track.title} ${track.artist}'.trim(),
      trackLimit: 12,
      entityLimit: 1,
      timeout: const Duration(seconds: 10),
    );
    String key(String value) =>
        value.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
    final titleKey = key(track.title);
    final artistKey = key(track.artist);
    for (final candidate in bundle.tracks) {
      if (candidate.isLocal || candidate.id.length != 11) continue;
      if (key(candidate.title) != titleKey) continue;
      final candidateArtist = key(candidate.artist);
      final artistMatches =
          candidateArtist == artistKey ||
          (artistKey.length >= 4 && candidateArtist.contains(artistKey)) ||
          (candidateArtist.length >= 4 && artistKey.contains(candidateArtist));
      if (artistMatches) return candidate;
    }
    return null;
  }

  Future<void> _loadLyrics({bool force = false}) async {
    final track = _current;
    if (track == null) return;
    if (!force &&
        _lyricsTrackId == track.id &&
        (_lyricsLoading || _lyrics.isNotEmpty || _lyricsError != null)) {
      return;
    }
    final generation = ++_lyricsRequestGeneration;
    setState(() {
      _lyricsTrackId = track.id;
      _lyrics = [];
      _lyricsError = null;
      _lyricsLoading = true;
    });
    try {
      var lines = <LyricLine>[];
      if (track.source == 'offline') {
        final library = ref.read(offlineLibraryProvider);
        lines = await library.readLyrics(track);
        if (lines.isEmpty) {
          lines = await ref.read(localAudioRepositoryProvider).lyricsFor(track);
        }
      } else if (track.source == 'device' || track.id.startsWith('local:')) {
        lines = await ref.read(localAudioRepositoryProvider).lyricsFor(track);
      }

      final embeddedLyricsNeedSync =
          track.isLocal &&
          lines.isNotEmpty &&
          lines.every((line) => !line.isTimed);
      var selectedCatalogLyrics = false;
      if (lines.isEmpty || embeddedLyricsNeedSync) {
        final connectivity = await Connectivity().checkConnectivity().timeout(
          const Duration(seconds: 3),
        );
        final hasNetwork = connectivity.any(
          (state) => state != ConnectivityResult.none,
        );
        if (hasNetwork && _baseUrl.isNotEmpty) {
          final lyricsTrack = await _catalogTrackForLyrics(track);
          if (lyricsTrack != null) {
            final response = await LumaApi(
              _client,
              _baseUrl,
            ).lyrics(lyricsTrack).timeout(const Duration(seconds: 14));
            final catalogLines = response
                .map(LyricLine.fromJson)
                .where((line) => line.text.isNotEmpty)
                .toList(growable: false);
            if (catalogLines.isNotEmpty &&
                (lines.isEmpty || catalogLines.any((line) => line.isTimed))) {
              lines = catalogLines;
              selectedCatalogLyrics = true;
            }
            if (track.source == 'offline' && selectedCatalogLyrics) {
              await ref.read(offlineLibraryProvider).saveLyrics(track, lines);
            }
          }
        }
      }
      if (mounted &&
          generation == _lyricsRequestGeneration &&
          _current?.id == track.id) {
        setState(() {
          _lyrics = List<LyricLine>.of(lines);
          _lyricsLoading = false;
          _lyricsError = lines.isEmpty
              ? (track.isLocal
                    ? 'No embedded or confidently matched lyrics are available for this track.'
                    : 'Lyrics are not available for this track.')
              : null;
        });
      }
    } on TimeoutException {
      if (mounted && generation == _lyricsRequestGeneration) {
        setState(() {
          _lyricsLoading = false;
          _lyricsError = 'Lyrics took too long to load.';
        });
      }
    } catch (_) {
      if (mounted && generation == _lyricsRequestGeneration) {
        setState(() {
          _lyricsLoading = false;
          _lyricsError = 'Lyrics could not load. Check your connection.';
        });
      }
    }
  }

  List<Track> get _libraryCollectionTracks {
    final playlist = _selectedPlaylist;
    if (playlist != null) return playlist.tracks;
    if (_libraryIndex == 0) return _liked;
    if (_libraryIndex == 1) return _recent;
    if (_libraryIndex == 2) return _offline;
    if (_libraryIndex == 4) return const <Track>[];
    return _device;
  }

  List<Track> get _visibleTracks =>
      _navIndex == 2 ? _sortLibraryTracks(_libraryCollectionTracks) : _online;

  double _bottomScrollClearance(BuildContext context) =>
      kBottomNavigationBarHeight +
      LumaLayout.miniPlayerHeight +
      MediaQuery.viewPaddingOf(context).bottom +
      24;

  double _sheetBottomClearance(BuildContext context) =>
      MediaQuery.paddingOf(context).bottom + 24;

  AnimationStyle _sheetAnimation(BuildContext context) => AnimationStyle(
    curve: LumaMotion.enterCurve,
    duration: LumaMotion.duration(context, LumaMotion.sheet),
    reverseCurve: LumaMotion.exitCurve,
    reverseDuration: LumaMotion.duration(context, LumaMotion.sheetDismiss),
  );

  void _changeNav(int value, {bool fetchBrowseIfEmpty = true}) {
    if (value != _navIndex && value < 4 && _navIndex < 4) {
      _navigationTransitionDirection = value > _navIndex ? 1 : -1;
      if (MediaQuery.disableAnimationsOf(context)) {
        _navigationTransitionController.value = 1;
      } else {
        _navigationTransitionController.forward(from: 0);
      }
    }
    setState(() {
      if (value != 2 || _navIndex != 2) _resetLibraryScrubberState();
      _navIndex = value;
      _message = '';
      _catalogEntity = null;
      _albumDetails = null;
      _artistDetails = null;
      _catalogError = null;
      _catalogHistory.clear();
    });
    if (value == 1 && _search.text.trim().isNotEmpty && _baseUrl.isNotEmpty) {
      _searchOnline(_search.text);
    } else if (fetchBrowseIfEmpty &&
        value == 0 &&
        _online.isEmpty &&
        _baseUrl.isNotEmpty) {
      _searchOnline(_lastDiscoverQuery);
    }
    if (value == 2 && _libraryIndex == 3 && !_deviceLoaded) _loadDevice();
    if (value == 2) _scheduleLibraryScrubberVisibilityCheck();
  }

  void _onCompactNavigationDragStart(DragStartDetails _) {
    _compactNavDragDistance = 0;
  }

  void _onCompactNavigationDragUpdate(DragUpdateDetails details) {
    _compactNavDragDistance += details.delta.dx;
  }

  void _onCompactNavigationDragEnd(DragEndDetails details) {
    if (_playerOpen ||
        _primaryNavigationIndex < 0 ||
        _primaryNavigationIndex > 2 ||
        _search.isOpen) {
      return;
    }

    final distance = _compactNavDragDistance;
    final velocity = details.primaryVelocity ?? 0;
    final isSwipe =
        distance.abs() >= 72 || (distance.abs() >= 28 && velocity.abs() >= 520);
    if (!isSwipe) return;

    final destination = _primaryNavigationIndex + (distance < 0 ? 1 : -1);
    if (destination < 0 || destination > 3) return;
    unawaited(HapticFeedback.selectionClick());
    _changeNav(destination);
  }

  void _goToBrowseHome() {
    _preserveSearchQueryOnClose = false;
    _activeSuggestionQuery = null;
    _searchSuggestionGeneration++;
    final searchWasOpen = _search.isOpen;
    final wasBrowseLanding =
        _navIndex == 0 &&
        !searchWasOpen &&
        _activeGenre == null &&
        _catalogEntity == null;
    if (searchWasOpen) {
      _search.closeView('');
    }
    void navigateHome() {
      if (!mounted) return;
      if (_search.text.isNotEmpty) _search.clear();
      if (!wasBrowseLanding) {
        // Invalidate pending search/genre responses so they cannot repaint
        // their old results after the listener has returned to Browse.
        _searchRequestId++;
        _genreRequestId++;
        setState(() {
          _navIndex = 0;
          _catalogEntity = null;
          _albumDetails = null;
          _artistDetails = null;
          _catalogError = null;
          _catalogHistory.clear();
          _activeGenre = null;
          _activeGenreParams = null;
          _genreTracks = const [];
          _genreLoading = false;
          _genreCanLoadMore = true;
          _online = const [];
          _searchArtists = const [];
          _searchAlbums = const [];
          _loading = false;
          _message = '';
        });
        _navigationTransitionDirection = -1;
        if (MediaQuery.disableAnimationsOf(context)) {
          _navigationTransitionController.value = 1;
        } else {
          _navigationTransitionController.forward(from: 0);
        }
        if (_suggestedTracks.isEmpty && _baseUrl.isNotEmpty) {
          unawaited(_loadPersonalizedRecommendations(force: true));
        }
      }
    }

    if (searchWasOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) => navigateHome());
    } else {
      navigateHome();
    }
  }

  Future<void> _openListenTogetherSheet() async {
    if (_listenTogetherSheetOpen || !mounted) return;
    _listenTogetherSheetOpen = true;
    final track = _current;
    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        sheetAnimationStyle: _sheetAnimation(context),
        backgroundColor: LumaColors.surface,
        builder: (sheetContext) => ValueListenableBuilder<Color>(
          valueListenable: widget.artworkAccent,
          builder: (context, accent, _) => Theme(
            data: _themeWithAccent(sheetContext, accent),
            child: _ListenTogetherSheet(
              track: track,
              roomState: _listenTogetherView,
              onJoinRoom: _joinListeningRoom,
              onCreateRoom: (minutes) =>
                  _createListeningRoom(durationMinutes: minutes),
              onShareRoom: _shareListeningRoom,
              onLeaveRoom: _leaveListeningRoom,
              onShareTrack: track != null && LumaShareLinks.canShareTrack(track)
                  ? () {
                      Navigator.pop(sheetContext);
                      _copyTrackLink(track);
                    }
                  : null,
            ),
          ),
        ),
      );
    } finally {
      _listenTogetherSheetOpen = false;
    }
  }

  void _handleLumaAppLink(Uri uri) {
    if (uri.scheme != 'luma' ||
        uri.host != 'listen' ||
        uri.pathSegments.length != 1) {
      return;
    }
    final code = uri.pathSegments.single;
    if (!RegExp(r'^[A-Za-z0-9_-]{16,64}$').hasMatch(code)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_joinListeningRoom(code));
    });
  }

  Future<void> _joinListeningRoom(String code) async {
    if (_joiningListeningRoomCode == code) return;
    final existing = _listenTogetherView.value;
    if (existing.roomCode == code && existing.isHost) {
      unawaited(_openListenTogetherSheet());
      return;
    }
    _joiningListeningRoomCode = code;
    _listeningRoomTimer?.cancel();
    _listenTogetherView.value = _ListenTogetherViewState(
      roomCode: code,
      isBusy: true,
      message: 'Joining listening room…',
    );
    try {
      final snapshot = await _listeningRoomRepository.join(
        code: code,
        displayName: _profileName,
      );
      _lastListeningRoomParticipantPing = DateTime.now();
      if (!mounted) return;
      _listenTogetherView.value = _ListenTogetherViewState(
        snapshot: snapshot,
        roomCode: code,
        message: 'Following the host’s playback.',
      );
      _startListeningRoomPolling();
      await _applyGuestListeningRoomSnapshot(snapshot);
    } catch (error) {
      if (mounted) _setListeningRoomFailure(error, roomCode: code);
    } finally {
      _joiningListeningRoomCode = null;
      if (mounted) await _openListenTogetherSheet();
    }
  }

  Future<void> _createListeningRoom({int durationMinutes = 30}) async {
    final track = _current;
    if (track == null || track.isLocal) {
      _listenTogetherView.value = const _ListenTogetherViewState(
        error: 'Start an online Luma track before creating a room.',
      );
      return;
    }
    _listenTogetherView.value = const _ListenTogetherViewState(
      isBusy: true,
      message: 'Creating a private invite…',
    );
    try {
      final invite = await _listeningRoomRepository.create(
        track: track,
        positionMs: _playback.activePosition.inMilliseconds,
        isPlaying: _playback.isPlaying,
        durationMinutes: durationMinutes,
        displayName: _profileName,
      );
      if (!mounted) return;
      _lastListeningRoomHostSync = DateTime.now();
      _lastListeningRoomParticipantPing = DateTime.now();
      _listenTogetherView.value = _ListenTogetherViewState(
        snapshot: invite.snapshot,
        roomCode: invite.code,
        inviteLink: invite.link,
        isHost: true,
        message: 'You’re hosting. Guests will follow this device.',
      );
      _startListeningRoomPolling();
    } catch (error) {
      if (mounted) _setListeningRoomFailure(error);
    }
  }

  Future<void> _shareListeningRoom() async {
    final state = _listenTogetherView.value;
    final link = state.inviteLink;
    if (link == null || link.isEmpty) return;
    try {
      await SharePlus.instance.share(
        ShareParams(
          title: 'Listen together on Luma',
          text:
              'Join ${state.snapshot?.track.title ?? 'my listening room'} on Luma Music:\n$link',
        ),
      );
    } catch (error) {
      if (mounted) {
        _listenTogetherView.value = _ListenTogetherViewState(
          snapshot: state.snapshot,
          roomCode: state.roomCode,
          inviteLink: state.inviteLink,
          isHost: state.isHost,
          error: 'Could not open the share sheet: $error',
        );
      }
    }
  }

  Future<void> _leaveListeningRoom() async {
    final state = _listenTogetherView.value;
    _listeningRoomTimer?.cancel();
    _listeningRoomTimer = null;
    if (state.isHost && state.roomCode != null) {
      try {
        await _listeningRoomRepository.close(state.roomCode!);
      } catch (error) {
        if (mounted) {
          setState(
            () => _message = 'The room could not close on the server and will expire automatically.',
          );
        }
      }
    } else if (state.roomCode != null) {
      try {
        await _listeningRoomRepository.leave(code: state.roomCode!);
      } catch (_) {
        // The room still expires automatically if a guest goes offline.
      }
    }
    _lastListeningRoomParticipantPing = null;
    _listenTogetherView.value = const _ListenTogetherViewState();
  }

  void _startListeningRoomPolling() {
    _listeningRoomTimer?.cancel();
    _listeningRoomTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (_listenTogetherView.value.isHost) {
        unawaited(_syncHostListeningRoom());
      } else {
        unawaited(_pollGuestListeningRoom());
      }
    });
  }

  Future<void> _syncHostListeningRoom({bool force = false}) async {
    final state = _listenTogetherView.value;
    final code = state.roomCode;
    final track = _current;
    if (!state.isHost || code == null || track == null || !_playerConfigured) {
      return;
    }
    final now = DateTime.now();
    final lastSync = _lastListeningRoomHostSync;
    if (lastSync != null &&
        now.difference(lastSync) <
            Duration(milliseconds: force ? 1000 : 1500)) {
      return;
    }
    if (_listeningRoomRequestInFlight) return;
    if (track.isLocal) {
      await _leaveListeningRoom();
      return;
    }
    _listeningRoomRequestInFlight = true;
    try {
      final lastParticipantPing = _lastListeningRoomParticipantPing;
      if (lastParticipantPing == null ||
          DateTime.now().difference(lastParticipantPing).inSeconds >= 30) {
        await _listeningRoomRepository.touch(
          code: code,
          displayName: _profileName,
        );
        _lastListeningRoomParticipantPing = DateTime.now();
      }
      final snapshot = await _listeningRoomRepository.syncHost(
        code: code,
        track: track,
        positionMs: _playback.activePosition.inMilliseconds,
        isPlaying: _playback.isPlaying,
      );
      if (!mounted || _listenTogetherView.value.roomCode != code) return;
      _lastListeningRoomHostSync = DateTime.now();
      _listenTogetherView.value = _ListenTogetherViewState(
        snapshot: snapshot,
        roomCode: code,
        inviteLink: state.inviteLink,
        isHost: true,
        message: 'You’re hosting. Guests will follow this device.',
      );
    } catch (error) {
      if (mounted && _listenTogetherView.value.roomCode == code) {
        _setListeningRoomFailure(error, roomCode: code, preserveRoom: true);
      }
    } finally {
      _listeningRoomRequestInFlight = false;
    }
  }

  Future<void> _pollGuestListeningRoom() async {
    final code = _listenTogetherView.value.roomCode;
    if (code == null ||
        _listenTogetherView.value.isHost ||
        _listeningRoomRequestInFlight) {
      return;
    }
    _listeningRoomRequestInFlight = true;
    try {
      final lastParticipantPing = _lastListeningRoomParticipantPing;
      final shouldTouch =
          lastParticipantPing == null ||
          DateTime.now().difference(lastParticipantPing).inSeconds >= 30;
      final snapshot = shouldTouch
          ? await _listeningRoomRepository.touch(
              code: code,
              displayName: _profileName,
            )
          : await _listeningRoomRepository.read(code);
      if (shouldTouch) _lastListeningRoomParticipantPing = DateTime.now();
      if (!mounted || _listenTogetherView.value.roomCode != code) return;
      _listenTogetherView.value = _ListenTogetherViewState(
        snapshot: snapshot,
        roomCode: code,
        message: 'Following the host’s playback.',
      );
      await _applyGuestListeningRoomSnapshot(snapshot);
    } catch (error) {
      if (mounted && _listenTogetherView.value.roomCode == code) {
        _setListeningRoomFailure(error, roomCode: code, preserveRoom: true);
      }
    } finally {
      _listeningRoomRequestInFlight = false;
    }
  }

  Future<void> _applyGuestListeningRoomSnapshot(
    ListeningRoomSnapshot snapshot,
  ) async {
    if (!_playerConfigured || _baseUrl.isEmpty) return;
    final ageMs = DateTime.now().millisecondsSinceEpoch - snapshot.updatedAtMs;
    if (ageMs > 10000) {
      if (_current?.id == snapshot.trackId && _playback.isPlaying) {
        await _playback.pause();
      }
      _setListeningRoomStatus(
        'Host connection lost. Waiting for playback to resume.',
      );
      return;
    }
    if (_current?.id != snapshot.trackId || _current?.isLocal == true) {
      await _play(snapshot.track, [snapshot.track]);
    }
    if (!mounted || _current?.id != snapshot.trackId) return;
    final durationMs =
        _playback.activeDuration?.inMilliseconds ??
        snapshot.track.durationSeconds * 1000;
    final targetPositionMs =
        (snapshot.positionMs + (snapshot.isPlaying ? max(0, ageMs) : 0))
            .clamp(0, durationMs > 0 ? durationMs : 24 * 60 * 60 * 1000)
            .toInt();
    final driftMs = (_playback.activePosition.inMilliseconds - targetPositionMs)
        .abs();
    if (driftMs > 1300) {
      await _playback.seek(Duration(milliseconds: targetPositionMs));
    }
    if (snapshot.isPlaying && !_playback.isPlaying) {
      if (_playback.activeProcessingState != ProcessingState.idle) {
        await _playback.play();
      } else {
        _setListeningRoomStatus('This track is not available on this device.');
        return;
      }
    } else if (!snapshot.isPlaying && _playback.isPlaying) {
      await _playback.pause();
    }
    _setListeningRoomStatus('Following the host’s playback.');
  }

  void _setListeningRoomStatus(String message) {
    final state = _listenTogetherView.value;
    _listenTogetherView.value = _ListenTogetherViewState(
      snapshot: state.snapshot,
      roomCode: state.roomCode,
      inviteLink: state.inviteLink,
      isHost: state.isHost,
      message: message,
    );
  }

  void _setListeningRoomFailure(
    Object error, {
    String? roomCode,
    bool preserveRoom = false,
  }) {
    final previous = _listenTogetherView.value;
    final expired =
        error is AccountRepositoryException && error.statusCode == 410;
    final backendUnavailable =
        error is AccountRepositoryException &&
        (error.statusCode == 502 || error.statusCode == 503);
    final roomEndpointUnavailable =
        error is AccountRepositoryException &&
        error.statusCode == 404 &&
        roomCode == null &&
        previous.roomCode == null;
    final connectionUnavailable =
        error is TimeoutException ||
        error is SocketException ||
        error is http.ClientException;
    if (expired) {
      _listeningRoomTimer?.cancel();
      _listeningRoomTimer = null;
      final expiredCode = roomCode ?? previous.roomCode;
      if (previous.isHost && expiredCode != null) {
        unawaited(_listeningRoomRepository.forgetHostCapability(expiredCode));
      }
    }
    _listenTogetherView.value = _ListenTogetherViewState(
      snapshot: preserveRoom ? previous.snapshot : null,
      roomCode: roomCode ?? previous.roomCode,
      inviteLink: preserveRoom && !expired ? previous.inviteLink : null,
      isHost: preserveRoom && !expired && previous.isHost,
      message: expired
          ? null
          : preserveRoom
          ? 'Reconnecting to the Luma server…'
          : null,
      error: expired
          ? 'This listening link has expired.'
          : preserveRoom
          ? null
          : backendUnavailable
          ? 'Luma’s music service is unavailable. Start the backend container and try again.'
          : roomEndpointUnavailable
          ? 'Listen Together is not available on the current Luma server yet. Deploy the website and backend updates, then try again.'
          : connectionUnavailable
          ? 'Could not reach Luma’s music service. Check the connection and try again.'
          : '$error',
    );
  }

  Widget _moreSectionLabel(BuildContext context, String label) => Text(
    label,
    style: Theme.of(context).textTheme.labelSmall
        ?.copyWith(letterSpacing: 1, fontWeight: FontWeight.w700),
  );

  Widget _moreSwitchTile({
    required BuildContext context,
    required IconData icon,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) => SwitchListTile.adaptive(
    value: value,
    onChanged: (next) {
      HapticFeedback.selectionClick();
      onChanged(next);
    },
    secondary: Icon(icon, color: LumaColors.muted),
    title: Text(title, style: Theme.of(context).textTheme.titleMedium),
    subtitle: Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
    activeTrackColor: widget.artworkAccent.value,
    activeThumbColor: LumaColors.background,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
  );

  Widget _morePreferenceDivider() => Divider(
    height: 1,
    thickness: 1,
    indent: 54,
    endIndent: 12,
    color: LumaColors.ink.withValues(alpha: .06),
  );

  Widget _moreHubCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) => Material(
    color: LumaColors.surface,
    borderRadius: BorderRadius.circular(LumaRadii.control),
    child: InkWell(
      borderRadius: BorderRadius.circular(LumaRadii.control),
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 82),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Icon(icon, size: 21, color: LumaColors.muted),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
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
          ],
        ),
      ),
    ),
  );

  Widget _moreActionGroup() => Material(
    color: LumaColors.surface,
    borderRadius: BorderRadius.circular(LumaRadii.card),
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        _moreActionTile(
          icon: Icons.public_rounded,
          title: 'Community',
          subtitle: 'Shared playlists',
          onTap: () => unawaited(_openCommunityPlaylists()),
        ),
        _morePreferenceDivider(),
        _moreActionTile(
          icon: Icons.feedback_outlined,
          title: 'Feedback',
          subtitle: 'Report an issue',
          onTap: () => unawaited(_openReportComposer()),
        ),
        _morePreferenceDivider(),
        _moreActionTile(
          icon: Icons.headphones_rounded,
          title: 'Listen together',
          subtitle: 'Join a friend or start a temporary room',
          onTap: () => unawaited(_openListenTogetherSheet()),
        ),
      ],
    ),
  );

  Widget _moreActionTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) => InkWell(
    onTap: onTap,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 68),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        child: Row(
          children: [
            Icon(icon, size: 21, color: LumaColors.muted),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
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
            const Icon(Icons.chevron_right_rounded, color: LumaColors.muted),
          ],
        ),
      ),
    ),
  );

  Future<void> _openAccountSettings() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      sheetAnimationStyle: _sheetAnimation(context),
      backgroundColor: LumaColors.surface,
      builder: (sheetContext) => ValueListenableBuilder<Color>(
        valueListenable: widget.artworkAccent,
        builder: (context, accent, _) => Theme(
          data: _themeWithAccent(sheetContext, accent),
          child: SafeArea(
            top: false,
            bottom: false,
            child: SizedBox(
              height: min(MediaQuery.sizeOf(sheetContext).height * .82, 720),
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  20,
                  4,
                  20,
                  _sheetBottomClearance(sheetContext),
                ),
                children: [
                  Text(
                    'Listener profile',
                    style: Theme.of(sheetContext).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Your music, activity, and profiles for this device.',
                    style: TextStyle(color: LumaColors.muted),
                  ),
                  const SizedBox(height: 20),
                  _profileListeningStatsCard(),
                  const SizedBox(height: 16),
                  if (_googleAccount == null) ...[
                    const ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.cloud_off_outlined),
                      title: Text('Saved on this device'),
                      subtitle: Text(
                        'Connect Google to use this library on other devices.',
                      ),
                    ),
                    if (_accountError != null) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Theme.of(sheetContext)
                              .colorScheme
                              .errorContainer
                              .withValues(alpha: .16),
                          borderRadius: BorderRadius.all(
                            Radius.circular(LumaRadii.control),
                          ),
                          border: Border.all(
                            color: Theme.of(sheetContext).colorScheme.error
                                .withValues(alpha: .45),
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.error_outline_rounded,
                              size: 19,
                              color: Theme.of(sheetContext).colorScheme.error,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _accountError!,
                                style: TextStyle(
                                  color: Theme.of(sheetContext)
                                      .colorScheme
                                      .error,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _accountBusy
                          ? null
                          : () async {
                              Navigator.pop(sheetContext);
                              await _connectGoogle();
                              if (mounted) unawaited(_openAccountSettings());
                            },
                      icon: _accountBusy
                          ? const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.login_rounded),
                      label: const Text('Connect Google account'),
                    ),
                  ] else ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: widget.artworkAccent.value.withValues(
                          alpha: .10,
                        ),
                        borderRadius: BorderRadius.circular(LumaRadii.card),
                      ),
                      child: Row(
                        children: [
                          _profileAvatarWidget(
                            avatar: _profileAvatar.isEmpty
                                ? _googleAccount!.avatarUrl
                                : _profileAvatar,
                            name: _profileName,
                            accent: _profileAccent,
                            radius: 21,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'ACTIVE LISTENER',
                                  style: TextStyle(
                                    color: LumaColors.muted,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: .8,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _profileName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  _googleAccount!.email,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: LumaColors.muted,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.check_circle_rounded,
                            color: widget.artworkAccent.value,
                            size: 19,
                          ),
                        ],
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _editProfile(),
                      icon: const Icon(Icons.manage_accounts_outlined),
                      label: const Text('Edit profile'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _accountBusy || _cloudProfileId == null
                          ? null
                          : () async {
                              final id = _cloudProfileId!;
                              await ref
                                  .read(profileSyncRepositoryProvider)
                                  .saveSnapshot(id, _cloudSnapshot());
                              await ref
                                  .read(profileSyncRepositoryProvider)
                                  .flushPendingReports();
                              if (mounted && sheetContext.mounted) {
                                setState(() => _message = 'Sync complete.');
                                Navigator.pop(sheetContext);
                              }
                            },
                      icon: const Icon(Icons.sync_rounded),
                      label: const Text('Sync now'),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Listeners',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () async {
                            Navigator.pop(sheetContext);
                            await _createListenerProfile();
                            if (mounted) unawaited(_openAccountSettings());
                          },
                          icon: const Icon(
                            Icons.person_add_alt_1_rounded,
                            size: 17,
                          ),
                          label: const Text('Add'),
                        ),
                      ],
                    ),
                    if (_listenerProfiles.isEmpty)
                      const Text(
                        'No listener profiles found yet.',
                        style: TextStyle(color: LumaColors.muted),
                      )
                    else
                      SizedBox(
                        height: 108,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _listenerProfiles.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 10),
                          itemBuilder: (context, index) {
                            final profile = _listenerProfiles[index];
                            final active = profile.id == _cloudProfileId;
                            final accent = active
                                ? widget.artworkAccent.value
                                : _accentColor(profile.profileAccent);
                            return SizedBox(
                              width: 168,
                              child: Material(
                                color: active
                                    ? accent.withValues(alpha: .12)
                                    : LumaColors.surfaceRaised,
                                borderRadius: BorderRadius.circular(
                                  LumaRadii.card,
                                ),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(
                                    LumaRadii.card,
                                  ),
                                  onTap: active
                                      ? null
                                      : () async {
                                          Navigator.pop(sheetContext);
                                          await _switchListenerProfile(
                                            profile.id,
                                          );
                                        },
                                  child: AnimatedContainer(
                                    duration: LumaMotion.duration(
                                      context,
                                      LumaMotion.ui,
                                    ),
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: active
                                          ? accent.withValues(alpha: .12)
                                          : LumaColors.surfaceRaised,
                                      borderRadius: BorderRadius.circular(
                                        LumaRadii.card,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        _profileAvatarWidget(
                                          avatar: active
                                              ? _profileAvatar
                                              : profile.avatarUrl,
                                          name: profile.name,
                                          accent: active
                                              ? _profileAccent
                                              : profile.profileAccent,
                                          radius: 19,
                                        ),
                                        const SizedBox(width: 9),
                                        Expanded(
                                          child: Column(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                profile.name,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .labelLarge
                                                    ?.copyWith(
                                                      fontWeight: active
                                                          ? FontWeight.w800
                                                          : FontWeight.w600,
                                                    ),
                                              ),
                                              const SizedBox(height: 4),
                                              Text(
                                                active
                                                    ? 'In use'
                                                    : profile.familySynced
                                                    ? 'Synced profile'
                                                    : 'This device',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .bodySmall,
                                              ),
                                            ],
                                          ),
                                        ),
                                        if (active)
                                          Icon(
                                            Icons.check_circle_rounded,
                                            size: 17,
                                            color: accent,
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    const SizedBox(height: 16),
                    TextButton.icon(
                      onPressed: () async {
                        await ref.read(accountRepositoryProvider).signOut();
                        if (!mounted || !sheetContext.mounted) return;
                        _cloudRefreshTimer?.cancel();
                        setState(() {
                          _googleAccount = null;
                          _listenerProfiles = [];
                          _message = 'Disconnected from Google. Your on-device library is still here.';
                        });
                        Navigator.pop(sheetContext);
                      },
                      icon: const Icon(Icons.logout_rounded),
                      label: const Text('Disconnect Google'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _createListenerProfile() async {
    if (_googleAccount == null) return _connectGoogle();
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Add listener'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 40,
          decoration: const InputDecoration(hintText: 'Listener name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: const Text('Add listener'),
          ),
        ],
      ),
    );
    final cleanName = name?.trim() ?? '';
    if (cleanName.isEmpty || !mounted) return;
    setState(() => _accountBusy = true);
    try {
      final id = _newListenerId();
      await _ensureCloudProfile(
        requestedId: id,
        joinGoogleGroup: true,
        displayName: cleanName,
      );
      await _switchListenerProfile(id);
      if (mounted) {
        setState(
          () => _message = '$cleanName is ready on this Google account.',
        );
      }
    } catch (error) {
      if (mounted) setState(() => _message = '$error');
    } finally {
      if (mounted) setState(() => _accountBusy = false);
    }
  }

  String _newListenerId() {
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((value) => value.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  String _initial(String value) =>
      value.trim().isEmpty ? 'L' : value.trim().substring(0, 1).toUpperCase();

  Color _accentColor(String value) {
    final normalized = value.replaceFirst('#', '').trim();
    final parsed = int.tryParse(normalized, radix: 16);
    return parsed == null
        ? LumaColors.profilePalette.first
        : Color(0xFF000000 | parsed);
  }

  String _colorHex(Color color) =>
      '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

  ImageProvider<Object>? _imageProvider(String value) {
    try {
      if (value.startsWith('data:image/')) {
        final comma = value.indexOf(',');
        if (comma > 0) {
          return MemoryImage(base64Decode(value.substring(comma + 1)));
        }
      }
      if (value.startsWith('https://')) return NetworkImage(value);
    } catch (_) {}
    return null;
  }

  Widget _profileAvatarWidget({
    required String avatar,
    required String name,
    required String accent,
    required double radius,
  }) {
    final mascotId = avatar.startsWith('luma-avatar:')
        ? avatar.substring('luma-avatar:'.length)
        : '';
    final mascot = _profileAvatarChoices
        .where((choice) => choice.id == mascotId && choice.emoji.isNotEmpty)
        .firstOrNull;
    final image = _imageProvider(avatar);
    final color = _accentColor(accent);
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: color, width: 1.5),
      ),
      child: CircleAvatar(
        radius: radius,
        backgroundColor: image == null
            ? color.withValues(alpha: .22)
            : LumaColors.surfaceRaised,
        backgroundImage: image,
        child: image != null
            ? null
            : mascot != null
            ? Text(mascot.emoji, style: TextStyle(fontSize: radius * 1.12))
            : Text(
                _initial(name),
                style: TextStyle(
                  color: LumaColors.ink,
                  fontSize: radius * .82,
                  fontWeight: FontWeight.w700,
                ),
              ),
      ),
    );
  }

  Future<String?> _chooseImageDataUrl() async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 512,
      maxHeight: 512,
      imageQuality: 60,
    );
    if (picked == null) return null;
    final bytes = await picked.readAsBytes();
    if (bytes.length > 130 * 1024) {
      throw StateError(
        'That image is still too large after compression. Choose a smaller photo.',
      );
    }
    final mime = _imageMime(bytes);
    if (mime == null) {
      throw StateError('Choose a JPEG, PNG, or WebP image.');
    }
    return 'data:$mime;base64,${base64Encode(bytes)}';
  }

  Future<String?> _chooseReportScreenshotDataUrl() async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1280,
      maxHeight: 1280,
      imageQuality: 48,
    );
    if (picked == null) return null;
    final bytes = await picked.readAsBytes();
    final compressed = defaultTargetPlatform == TargetPlatform.android
        ? await _native.invokeMethod<Uint8List>('compressScreenshotJpeg', {
            'bytes': Uint8List.fromList(bytes),
          })
        : _imageMime(bytes) == 'image/jpeg'
        ? Uint8List.fromList(bytes)
        : null;
    if (compressed == null) {
      throw StateError('Could not convert the screenshot to JPEG.');
    }
    if (compressed.length > 280 * 1024) {
      throw StateError(
        'That screenshot is over 280 KB after compression. Choose a smaller image.',
      );
    }
    if (_imageMime(compressed) != 'image/jpeg') {
      throw StateError('Report screenshots must be JPEG images.');
    }
    return 'data:image/jpeg;base64,${base64Encode(compressed)}';
  }

  String? _imageMime(List<int> bytes) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xff &&
        bytes[1] == 0xd8 &&
        bytes[2] == 0xff) {
      return 'image/jpeg';
    }
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4e &&
        bytes[3] == 0x47) {
      return 'image/png';
    }
    if (bytes.length >= 12 &&
        String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
        String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP') {
      return 'image/webp';
    }
    return null;
  }

  Future<void> _editProfile() async {
    final nameController = TextEditingController(text: _profileName);
    var avatar = _profileAvatar.isEmpty
        ? _googleAccount?.avatarUrl ?? ''
        : _profileAvatar;
    var accent = _profileAccent;
    var shareListeningStats = _publicProfileEnabled ?? false;
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Edit profile'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 180),
                      child: KeyedSubtree(
                        key: ValueKey('$avatar|$accent|${nameController.text}'),
                        child: _profileAvatarWidget(
                          avatar: avatar,
                          name: nameController.text,
                          accent: accent,
                          radius: 38,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Center(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        try {
                          final dataUrl = await _chooseImageDataUrl();
                          if (dataUrl != null && context.mounted) {
                            setDialogState(() => avatar = dataUrl);
                          }
                        } catch (error) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(
                              context,
                            ).showSnackBar(SnackBar(content: Text('$error')));
                          }
                        }
                      },
                      icon: const Icon(Icons.photo_library_outlined, size: 18),
                      label: const Text('Choose photo'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text('Or choose a character'),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final choice in _profileAvatarChoices)
                        Tooltip(
                          message: choice.label,
                          child: InkWell(
                            onTap: () => setDialogState(
                              () => avatar = 'luma-avatar:${choice.id}',
                            ),
                            borderRadius: BorderRadius.circular(24),
                            child: Container(
                              width: 42,
                              height: 42,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: _accentColor(accent).withValues(
                                  alpha: avatar == 'luma-avatar:${choice.id}'
                                      ? .3
                                      : .12,
                                ),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: avatar == 'luma-avatar:${choice.id}'
                                      ? _accentColor(accent)
                                      : LumaColors.border,
                                  width: avatar == 'luma-avatar:${choice.id}'
                                      ? 2
                                      : 1,
                                ),
                              ),
                              child: choice.emoji.isEmpty
                                  ? Icon(
                                      Icons.person_rounded,
                                      color: _accentColor(accent),
                                    )
                                  : Text(
                                      choice.emoji,
                                      style: const TextStyle(fontSize: 22),
                                    ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: nameController,
                    maxLength: 60,
                    decoration: const InputDecoration(
                      labelText: 'Display name',
                    ),
                    onChanged: (_) => setDialogState(() {}),
                  ),
                  const SizedBox(height: 8),
                  const Text('Profile color'),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final color in LumaColors.profilePalette)
                        InkWell(
                          onTap: () =>
                              setDialogState(() => accent = _colorHex(color)),
                          borderRadius: BorderRadius.circular(20),
                          child: Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: color,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: _colorHex(color) == accent
                                    ? LumaColors.ink
                                    : LumaColors.border,
                                width: _colorHex(color) == accent ? 2 : 1,
                              ),
                            ),
                            child: _colorHex(color) == accent
                                ? Icon(
                                    Icons.check_rounded,
                                    size: 17,
                                    color: LumaColors.ink,
                                  )
                                : null,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Divider(),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    value: shareListeningStats,
                    onChanged: (value) =>
                        setDialogState(() => shareListeningStats = value),
                    title: const Text('Share listening stats'),
                    subtitle: const Text(
                      'Show your most played songs, artists, and albums on your public profile. Email, likes, and private playlists stay private.',
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (nameController.text.trim().isEmpty) return;
                Navigator.pop(dialogContext, true);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    final name = nameController.text.trim();
    if (saved != true || !mounted) return;
    setState(() {
      _profileName = name;
      _profileAvatar = avatar;
      _profileAccent = accent;
      _publicProfileEnabled = shareListeningStats;
    });
    await _saveLibrary();
    if (_cloudProfileId != null) {
      try {
        await ref
            .read(accountRepositoryProvider)
            .saveListenerProfile(
              id: _cloudProfileId!,
              name: _profileName,
              avatarUrl: _profileAvatar,
              profileAccent: _profileAccent,
              joinGoogleGroup: _googleAccount != null,
            );
        await ref
            .read(profileSyncRepositoryProvider)
            .saveSnapshot(_cloudProfileId!, _cloudSnapshot());
        final refreshedProfiles = await ref
            .read(accountRepositoryProvider)
            .listenerProfiles();
        if (mounted) {
          setState(() => _listenerProfiles = refreshedProfiles);
        }
      } catch (error) {
        if (mounted) {
          setState(
            () => _message =
                'Profile saved on this device. Cloud update will retry: $error',
          );
        }
      }
    }
  }

  Future<void> _openCommunityPlaylists() async {
    if (_maintenanceMode) {
      if (mounted) setState(() => _message = _maintenanceMessage);
      return;
    }
    setState(() => _accountBusy = true);
    try {
      _communityPlaylists = await ref
          .read(accountRepositoryProvider)
          .publicPlaylists();
    } catch (error) {
      if (mounted) setState(() => _message = '$error');
    } finally {
      if (mounted) setState(() => _accountBusy = false);
    }
    if (!mounted) return;
    var searchText = '';
    var sortOrder = 'recent';
    var visibleCount = 20;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      sheetAnimationStyle: _sheetAnimation(context),
      backgroundColor: LumaColors.surface,
      builder: (sheetContext) => SafeArea(
        top: false,
        bottom: false,
        child: StatefulBuilder(
          builder: (context, setSheetState) {
            final query = searchText.trim().toLowerCase();
            final items = _communityPlaylists.where((item) {
              if (query.isEmpty) return true;
              return [
                item['name'],
                item['description'],
                item['ownerName'],
              ].any((value) => '$value'.toLowerCase().contains(query));
            }).toList();
            items.sort((left, right) {
              if (sortOrder == 'popular') {
                final countOrder = ((right['trackCount'] as num?)?.toInt() ?? 0)
                    .compareTo((left['trackCount'] as num?)?.toInt() ?? 0);
                if (countOrder != 0) return countOrder;
              } else if (sortOrder == 'az') {
                return '${left['name'] ?? ''}'.toLowerCase().compareTo(
                  '${right['name'] ?? ''}'.toLowerCase(),
                );
              } else {
                int timestamp(Map<String, dynamic> playlist) {
                  final raw = playlist['publishedAt'];
                  if (raw is num) return raw.toInt();
                  return DateTime.tryParse('$raw')?.millisecondsSinceEpoch ?? 0;
                }

                final dateOrder = timestamp(right).compareTo(timestamp(left));
                if (dateOrder != 0) return dateOrder;
              }
              return '${left['name'] ?? ''}'.toLowerCase().compareTo(
                '${right['name'] ?? ''}'.toLowerCase(),
              );
            });
            final shownCount = min(visibleCount, items.length);
            final visibleItems = items.take(shownCount).toList(growable: false);
            return SizedBox(
              height: min(
                MediaQuery.sizeOf(context).height *
                    (_communityPlaylists.length <= 2
                        ? .62
                        : _communityPlaylists.length <= 4
                        ? .76
                        : .84),
                760,
              ),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Community playlists',
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                            ),
                            Text(
                              '${_communityPlaylists.length}',
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(color: LumaColors.muted),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Find a mix by title or listener, then open it to preview or save it.',
                          style: TextStyle(color: LumaColors.muted),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          onChanged: (value) => setSheetState(() {
                            searchText = value;
                            visibleCount = 20;
                          }),
                          decoration: InputDecoration(
                            hintText: 'Search playlists or listeners',
                            prefixIcon: const Icon(Icons.search_rounded),
                            isDense: true,
                            filled: true,
                            fillColor: LumaColors.background,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(
                                LumaRadii.control,
                              ),
                              borderSide: const BorderSide(
                                color: LumaColors.border,
                              ),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(
                                LumaRadii.control,
                              ),
                              borderSide: const BorderSide(
                                color: LumaColors.border,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                _communityPlaylists.isEmpty
                                    ? 'No playlists shared yet'
                                    : 'Showing $shownCount of ${items.length} matches',
                                style: const TextStyle(
                                  color: LumaColors.muted,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                value: sortOrder,
                                isDense: true,
                                items: const [
                                  DropdownMenuItem(
                                    value: 'recent',
                                    child: Text('Recently shared'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'popular',
                                    child: Text('Most songs'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'az',
                                    child: Text('A–Z'),
                                  ),
                                ],
                                onChanged: (value) {
                                  if (value != null) {
                                    setSheetState(() => sortOrder = value);
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: items.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(28),
                              child: Text(
                                _communityPlaylists.isEmpty
                                    ? 'Publish a playlist from your library to start the collection.'
                                    : 'No playlists match “${searchText.trim()}”. Try another title or listener.',
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: LumaColors.muted),
                              ),
                            ),
                          )
                        : ListView.builder(
                            padding: EdgeInsets.fromLTRB(
                              18,
                              0,
                              18,
                              _sheetBottomClearance(sheetContext),
                            ),
                            itemCount:
                                shownCount +
                                (shownCount < items.length ? 1 : 0),
                            itemBuilder: (listContext, index) {
                              if (index == shownCount) {
                                return Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: OutlinedButton.icon(
                                    onPressed: () =>
                                        setSheetState(() => visibleCount += 20),
                                    icon: const Icon(Icons.expand_more_rounded),
                                    label: Text(
                                      'Show 20 more (${items.length - shownCount} left)',
                                    ),
                                  ),
                                );
                              }
                              final item = visibleItems[index];
                              return _communityPlaylistCard(
                                context: sheetContext,
                                item: item,
                              );
                            },
                          ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _refreshCommunityPlaylistShelf() async {
    if (_communityShelfLoading) return;
    if (mounted) {
      setState(() {
        _communityShelfLoading = true;
        _communityShelfError = null;
      });
    }
    try {
      final items = await ref.read(accountRepositoryProvider).publicPlaylists();
      int publishedAt(Map<String, dynamic> item) {
        final raw = item['publishedAt'];
        if (raw is num) return raw.toInt();
        return DateTime.tryParse('$raw')?.millisecondsSinceEpoch ?? 0;
      }

      items.sort((left, right) {
        final recentFirst = publishedAt(right).compareTo(publishedAt(left));
        if (recentFirst != 0) return recentFirst;
        return '${left['name'] ?? ''}'.toLowerCase().compareTo(
          '${right['name'] ?? ''}'.toLowerCase(),
        );
      });
      final day = DateTime.now().difference(DateTime(2024, 1, 1)).inDays;
      final offset = items.isEmpty ? 0 : day % items.length;
      final rotated = items.isEmpty
          ? <Map<String, dynamic>>[]
          : [...items.skip(offset), ...items.take(offset)].take(4).toList();
      if (mounted) {
        setState(() {
          _communityPlaylists = items;
          _communityShelfItems = rotated;
          _communityShelfError = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _communityShelfError = 'Community playlists could not load.',
        );
      }
    } finally {
      if (mounted) setState(() => _communityShelfLoading = false);
    }
  }

  Widget _communityPlaylistShelf() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            child: _sectionTitle(
              'Community playlists',
              subtitle: 'Mixes shared by Luma listeners',
            ),
          ),
          TextButton(
            onPressed: _openCommunityPlaylists,
            child: const Text('View all'),
          ),
        ],
      ),
      const SizedBox(height: 10),
      if (_communityShelfLoading && _communityShelfItems.isEmpty)
        const _LoadingCardRail()
      else if (_communityShelfError != null && _communityShelfItems.isEmpty)
        OutlinedButton.icon(
          onPressed: _refreshCommunityPlaylistShelf,
          icon: const Icon(Icons.refresh_rounded, size: 17),
          label: const Text('Try community playlists again'),
        )
      else if (_communityShelfItems.isEmpty)
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: LumaColors.surfaceRaised,
            borderRadius: BorderRadius.circular(LumaRadii.card),
          ),
          child: const Text(
            'No public playlists yet. Published listener mixes will appear here.',
            style: TextStyle(color: LumaColors.muted, fontSize: 12),
          ),
        )
      else
        SizedBox(
          height: 142,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _communityShelfItems.length,
            separatorBuilder: (_, _) => const SizedBox(width: 9),
            itemBuilder: (context, index) {
              final item = _communityShelfItems[index];
              final ownerName = '${item['ownerName'] ?? 'Luma listener'}';
              final description = '${item['description'] ?? ''}'.trim();
              final trackCount = (item['trackCount'] as num?)?.toInt() ?? 0;
              return SizedBox(
                width: 236,
                child: Material(
                  color: LumaColors.surfaceRaised,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(LumaRadii.card),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => _openCommunityPlaylistDetail(
                      context,
                      item,
                      addToLibrary: false,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(11),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              _playlistArtwork(item['coverUrl'], size: 48),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${item['name'] ?? 'Playlist'}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      description.isEmpty
                                          ? '$trackCount songs'
                                          : description,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: LumaColors.muted,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(Icons.chevron_right_rounded, size: 19),
                            ],
                          ),
                          const Spacer(),
                          Row(
                            children: [
                              _listenerAvatar(
                                item['ownerAvatarUrl'],
                                ownerName,
                                radius: 11,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  ownerName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: LumaColors.muted,
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                              Text(
                                '$trackCount tracks',
                                style: const TextStyle(
                                  color: LumaColors.muted,
                                  fontSize: 10,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
    ],
  );

  Widget _communityPlaylistCard({
    required BuildContext context,
    required Map<String, dynamic> item,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Material(
      color: LumaColors.surfaceRaised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(LumaRadii.control),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () =>
            _openCommunityPlaylistDetail(context, item, addToLibrary: false),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _playlistArtwork(item['coverUrl']),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${item['name'] ?? 'Playlist'}',
                      maxLines: 2,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if ('${item['description'] ?? ''}'.trim().isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        '${item['description']}',
                        maxLines: 2,
                        style: const TextStyle(
                          color: LumaColors.muted,
                          fontSize: 12,
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        _listenerAvatar(
                          item['ownerAvatarUrl'],
                          item['ownerName'],
                          radius: 12,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: TextButton(
                            onPressed: '${item['ownerProfileId'] ?? ''}'.isEmpty
                                ? null
                                : () => _openPublicListenerProfile(
                                    '${item['ownerProfileId']}',
                                  ),
                            style: TextButton.styleFrom(
                              foregroundColor: LumaColors.ink,
                              minimumSize: const Size(44, 36),
                              padding: EdgeInsets.zero,
                              alignment: Alignment.centerLeft,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: Text(
                              '${item['ownerName'] ?? 'Luma listener'}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        Text(
                          '· ${item['trackCount'] ?? 0} songs',
                          style: const TextStyle(
                            color: LumaColors.muted,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Copy playlist link',
                onPressed: () => _copyPublicPlaylistLink('${item['id'] ?? ''}'),
                icon: const Icon(Icons.ios_share_rounded),
              ),
              IconButton(
                tooltip: 'Add to my library',
                onPressed: () => _openCommunityPlaylistDetail(
                  context,
                  item,
                  addToLibrary: true,
                ),
                icon: const Icon(Icons.add_rounded),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Color _playlistAccentColor(int index) => index < 0
      ? widget.artworkAccent.value
      : LumaColors.profilePalette[index
            .clamp(0, LumaColors.profilePalette.length - 1)
            .toInt()];

  Widget _playlistColorChoice({
    required Color color,
    required bool selected,
    required VoidCallback onTap,
  }) => Semantics(
    button: true,
    selected: selected,
    child: InkResponse(
      onTap: onTap,
      radius: 26,
      child: SizedBox(
        width: 44,
        height: 44,
        child: Center(
          child: AnimatedContainer(
            duration: LumaMotion.duration(context, LumaMotion.press),
            width: selected ? 38 : 32,
            height: selected ? 38 : 32,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? LumaColors.ink : Colors.transparent,
                width: 2,
              ),
              boxShadow: selected
                  ? [
                      BoxShadow(
                        color: color.withValues(alpha: .34),
                        blurRadius: 10,
                      ),
                    ]
                  : const [],
            ),
            child: selected
                ? Icon(
                    Icons.check_rounded,
                    size: 18,
                    color:
                        ThemeData.estimateBrightnessForColor(color) ==
                            Brightness.dark
                        ? LumaColors.ink
                        : LumaColors.background,
                  )
                : null,
          ),
        ),
      ),
    ),
  );

  Widget _playlistArtwork(
    Object? rawUrl, {
    double size = 52,
    Color? placeholderColor,
    String? fallbackLabel,
  }) {
    final url = '$rawUrl'.trim();
    final image = _imageProvider(url);
    if (image != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(5),
        child: Image(
          image: image,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => _playlistPlaceholder(
            size: size,
            color: placeholderColor,
            label: fallbackLabel,
          ),
        ),
      );
    }
    return _playlistPlaceholder(
      size: size,
      color: placeholderColor,
      label: fallbackLabel,
    );
  }

  Widget _playlistPlaceholder({
    double size = 52,
    Color? color,
    String? label,
  }) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: (color ?? LumaColors.surface).withValues(alpha: .22),
      borderRadius: BorderRadius.circular(5),
    ),
    alignment: Alignment.center,
    child: label != null && label.trim().isNotEmpty
        ? Text(
            _initial(label),
            style: TextStyle(
              color: color ?? LumaColors.ink,
              fontSize: size * .42,
              fontWeight: FontWeight.w800,
            ),
          )
        : Icon(
            Icons.queue_music_rounded,
            color: color ?? LumaColors.muted,
            size: size * .48,
          ),
  );

  Widget _listenerAvatar(
    Object? rawUrl,
    Object? rawName, {
    double radius = 18,
  }) {
    final image = _imageProvider('${rawUrl ?? ''}'.trim());
    final name = '${rawName ?? 'Luma listener'}';
    Widget fallback() => Center(
      child: Text(
        _initial(name),
        style: TextStyle(
          color: LumaColors.ink,
          fontSize: radius < 16 ? 9 : 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
    return CircleAvatar(
      radius: radius,
      backgroundColor: LumaColors.surfaceRaised,
      child: image == null
          ? fallback()
          : Image(
              image: image,
              width: radius * 2,
              height: radius * 2,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => fallback(),
            ),
    );
  }

  Future<void> _openPublicListenerProfile(String profileId) async {
    if (profileId.isEmpty) return;
    final profileFuture = ref
        .read(accountRepositoryProvider)
        .publicListenerProfile(profileId);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      sheetAnimationStyle: _sheetAnimation(context),
      backgroundColor: LumaColors.surface,
      builder: (sheetContext) => SafeArea(
        top: false,
        bottom: false,
        child: FutureBuilder<Map<String, dynamic>>(
          future: profileFuture,
          builder: (context, snapshot) {
            final height = min(MediaQuery.sizeOf(context).height * .88, 820.0);
            if (snapshot.connectionState != ConnectionState.done) {
              return SizedBox(
                height: height,
                child: const Center(child: CircularProgressIndicator()),
              );
            }
            if (snapshot.hasError || snapshot.data == null) {
              return SizedBox(
                height: height,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'This listener profile could not be loaded. Check your connection and try again.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(color: LumaColors.muted),
                    ),
                  ),
                ),
              );
            }

            final profile = snapshot.data!;
            final displayName = '${profile['displayName'] ?? 'Luma listener'}';
            final playlists =
                (profile['publicPlaylists'] as List<dynamic>? ?? const [])
                    .whereType<Map>()
                    .map((item) => Map<String, dynamic>.from(item))
                    .toList(growable: false);
            final sharesStats = profile['sharesListeningStats'] == true;
            final topSongs = (profile['topSongs'] as List<dynamic>? ?? const [])
                .whereType<Map>()
                .map((item) => Map<String, dynamic>.from(item))
                .toList(growable: false);
            final topArtists =
                (profile['topArtists'] as List<dynamic>? ?? const [])
                    .whereType<Map>()
                    .map((item) => Map<String, dynamic>.from(item))
                    .toList(growable: false);
            final topAlbums =
                (profile['topAlbums'] as List<dynamic>? ?? const [])
                    .whereType<Map>()
                    .map((item) => Map<String, dynamic>.from(item))
                    .toList(growable: false);

            Widget sectionHeading(String title, IconData icon) => Padding(
              padding: const EdgeInsets.only(top: 20, bottom: 8),
              child: Row(
                children: [
                  Icon(icon, size: 17, color: LumaColors.muted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                ],
              ),
            );

            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: SizedBox(
                  height: height,
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: LumaColors.surfaceRaised,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  _listenerAvatar(
                                    profile['avatarUrl'],
                                    displayName,
                                    radius: 32,
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        const Text(
                                          'LISTENER PROFILE',
                                          style: TextStyle(
                                            color: LumaColors.muted,
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                            letterSpacing: 1.1,
                                          ),
                                        ),
                                        const SizedBox(height: 5),
                                        Text(
                                          displayName,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleLarge
                                              ?.copyWith(
                                                fontWeight: FontWeight.w700,
                                                height: 1.1,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  _profileMetric(
                                    Icons.queue_music_rounded,
                                    '${playlists.length}',
                                    playlists.length == 1
                                        ? 'public playlist'
                                        : 'public playlists',
                                  ),
                                  if (sharesStats)
                                    _profileMetric(
                                      Icons.music_note_rounded,
                                      '${topSongs.length}',
                                      'shared songs',
                                    ),
                                  if (sharesStats)
                                    _profileMetric(
                                      Icons.person_outline_rounded,
                                      '${topArtists.length}',
                                      'top artists',
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      const Divider(height: 1),
                      Expanded(
                        child: ListView(
                          padding: EdgeInsets.fromLTRB(
                            16,
                            8,
                            16,
                            _sheetBottomClearance(context),
                          ),
                          children: [
                            if (sharesStats) ...[
                              sectionHeading(
                                'Most played songs',
                                Icons.music_note_rounded,
                              ),
                              if (topSongs.isEmpty)
                                const Text(
                                  'No listening history to share yet.',
                                  style: TextStyle(color: LumaColors.muted),
                                ),
                              for (final song in topSongs.take(5))
                                Builder(
                                  builder: (context) {
                                    final track = Track.fromJson(song);
                                    return ListTile(
                                      contentPadding: EdgeInsets.zero,
                                      leading: TrackCover(
                                        track: track,
                                        size: 44,
                                        radius: 5,
                                      ),
                                      title: Text(
                                        track.title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      subtitle: Text(
                                        '${track.artist} · ${song['plays'] ?? 0} plays',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      trailing: const Icon(
                                        Icons.play_arrow_rounded,
                                      ),
                                      onTap: () {
                                        Navigator.pop(sheetContext);
                                        unawaited(_play(track, [track]));
                                      },
                                    );
                                  },
                                ),
                              sectionHeading(
                                'Top artists',
                                Icons.person_outline,
                              ),
                              if (topArtists.isEmpty)
                                const Text(
                                  'Top artists will appear as this listener plays more music.',
                                  style: TextStyle(color: LumaColors.muted),
                                ),
                              for (final artist in topArtists.take(5))
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: _listenerAvatar(
                                    artist['cover'],
                                    artist['name'],
                                    radius: 20,
                                  ),
                                  title: Text(
                                    '${artist['name'] ?? 'Artist'}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(
                                    '${artist['plays'] ?? 0} plays',
                                  ),
                                ),
                              sectionHeading(
                                'Top albums',
                                Icons.album_outlined,
                              ),
                              if (topAlbums.isEmpty)
                                const Text(
                                  'No albums to show yet.',
                                  style: TextStyle(color: LumaColors.muted),
                                ),
                              for (final album in topAlbums.take(5))
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: _playlistArtwork(album['cover']),
                                  title: Text(
                                    '${album['name'] ?? 'Album'}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(
                                    '${album['artist'] ?? 'Artist'} · ${album['plays'] ?? 0} plays',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ] else ...[
                              Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: LumaColors.surfaceRaised,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: const Text(
                                  'This listener shares public playlists but keeps listening stats private.',
                                  style: TextStyle(color: LumaColors.muted),
                                ),
                              ),
                            ],
                            sectionHeading(
                              'Public playlists',
                              Icons.queue_music_rounded,
                            ),
                            if (playlists.isEmpty)
                              const Text(
                                'No public playlists yet.',
                                style: TextStyle(color: LumaColors.muted),
                              ),
                            for (final playlist in playlists)
                              Card(
                                color: LumaColors.surfaceRaised,
                                child: ListTile(
                                  leading: _playlistArtwork(
                                    playlist['coverUrl'],
                                  ),
                                  title: Text(
                                    '${playlist['name'] ?? 'Playlist'}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(
                                    '${playlist['description'] ?? ''} · ${playlist['trackCount'] ?? 0} songs',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  trailing: const Icon(
                                    Icons.chevron_right_rounded,
                                  ),
                                  onTap: () => _openCommunityPlaylistDetail(
                                    sheetContext,
                                    playlist,
                                    addToLibrary: false,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  int _profilePlayCount(Map<String, dynamic> record) {
    final counts = record['playsByDevice'];
    if (counts is Map && counts.isNotEmpty) {
      return min(
        10000,
        counts.values.fold<int>(0, (sum, value) {
          final count = value is num
              ? value.toInt()
              : int.tryParse('$value') ?? 0;
          return sum + count.clamp(0, 10000).toInt();
        }),
      );
    }
    return ((record['plays'] as num?)?.toInt() ?? 0).clamp(0, 10000).toInt();
  }

  Widget _profileListeningStatsCard() {
    final records = _listeningHistory
        .where((record) => record['track'] is Map)
        .toList(growable: false);
    final totalPlays = records.fold<int>(
      0,
      (sum, record) => sum + _profilePlayCount(record),
    );
    final artistCounts = <String, int>{};
    for (final record in records) {
      final track = record['track'] as Map;
      final artist = '${track['artist'] ?? ''}'.trim();
      if (artist.isNotEmpty) {
        artistCounts[artist] =
            (artistCounts[artist] ?? 0) + _profilePlayCount(record);
      }
    }
    final topArtists = artistCounts.entries.toList()
      ..sort((left, right) => right.value.compareTo(left.value));
    final topTracks = [...records]
      ..sort(
        (left, right) =>
            _profilePlayCount(right).compareTo(_profilePlayCount(left)),
      );

    final accent = widget.artworkAccent.value;
    final avatar = _profileAvatar.isNotEmpty
        ? _profileAvatar
        : (_googleAccount?.avatarUrl ?? '');
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            accent.withValues(alpha: .08),
            LumaColors.surfaceRaised,
            LumaColors.surface,
          ],
        ),
        borderRadius: BorderRadius.circular(LumaRadii.card),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: LumaEffects.djGlowOpacity),
            blurRadius: LumaEffects.djGlowBlur,
          ),
        ],
      ),
      child: AnimatedSize(
        duration: LumaMotion.duration(
          context,
          const Duration(milliseconds: 180),
        ),
        curve: LumaMotion.enterCurve,
        alignment: Alignment.topCenter,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _profileAvatarWidget(
                  avatar: avatar,
                  name: _profileName,
                  accent: _profileAccent,
                  radius: 20,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'YOUR LISTENING',
                        style: TextStyle(
                          color: LumaColors.muted,
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _profileName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 2),
                      const Text(
                        'Stats for this listener profile',
                        style: TextStyle(color: LumaColors.muted, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.graphic_eq_rounded, color: accent, size: 22),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _profileMetric(
                    Icons.play_arrow_rounded,
                    '$totalPlays',
                    'recorded plays',
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _profileMetric(
                    Icons.favorite_border_rounded,
                    '${_liked.length}',
                    'liked',
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _profileMetric(
                    Icons.queue_music_rounded,
                    '${_playlists.length}',
                    'lists',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            _weeklyActivityChart(records, accent),
            if (records.isEmpty) ...[
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: LumaColors.surface,
                  borderRadius: BorderRadius.circular(LumaRadii.control),
                ),
                child: const Text(
                  'Your top songs and artists will appear as you listen.',
                  style: TextStyle(color: LumaColors.muted, fontSize: 12),
                ),
              ),
            ] else ...[
              const SizedBox(height: 16),
              if (topArtists.isNotEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: .09),
                    borderRadius: BorderRadius.circular(LumaRadii.control),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.mic_rounded, color: accent, size: 17),
                      const SizedBox(width: 9),
                      const Text(
                        'Top artist',
                        style: TextStyle(color: LumaColors.muted, fontSize: 11),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          topArtists.first.key,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 10),
              for (final record in topTracks.take(2))
                Builder(
                  builder: (context) {
                    final trackData = Map<String, dynamic>.from(
                      record['track'] as Map,
                    );
                    final track = Track.fromJson(trackData);
                    return Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(
                        children: [
                          TrackCover(track: track, size: 40, radius: 6),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  track.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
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
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: LumaColors.surface,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              '${_profilePlayCount(record)} plays',
                              style: const TextStyle(
                                color: LumaColors.muted,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
            ],
          ],
        ),
      ),
    );
  }

  DateTime? _historyLastPlayed(Map<String, dynamic> record) {
    final raw = record['lastPlayed'];
    if (raw is num) {
      return DateTime.fromMillisecondsSinceEpoch(raw.toInt());
    }
    final parsedNumber = int.tryParse('$raw');
    if (parsedNumber != null) {
      return DateTime.fromMillisecondsSinceEpoch(parsedNumber);
    }
    return DateTime.tryParse('$raw');
  }

  Widget _weeklyActivityChart(
    List<Map<String, dynamic>> records,
    Color accent,
  ) {
    final today = DateUtils.dateOnly(DateTime.now());
    final days = List<DateTime>.generate(
      7,
      (index) => today.subtract(Duration(days: 6 - index)),
    );
    final counts = List<int>.filled(days.length, 0);
    for (final record in records) {
      final playedAt = _historyLastPlayed(record);
      if (playedAt == null) continue;
      final day = DateUtils.dateOnly(playedAt);
      final index = day.difference(days.first).inDays;
      if (index >= 0 && index < counts.length) counts[index]++;
    }
    final maxCount = counts.fold<int>(
      0,
      (largest, count) => count > largest ? count : largest,
    );
    String weekday(int value) => switch (value) {
      DateTime.monday => 'Mo',
      DateTime.tuesday => 'Tu',
      DateTime.wednesday => 'We',
      DateTime.thursday => 'Th',
      DateTime.friday => 'Fr',
      DateTime.saturday => 'Sa',
      _ => 'Su',
    };

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      decoration: BoxDecoration(
        color: LumaColors.surface,
        borderRadius: BorderRadius.circular(LumaRadii.control),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Tracks last played · 7 days',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: 3),
          Text(
            'One saved history entry per track, grouped by its latest play.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 74,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var index = 0; index < days.length; index++)
                  Expanded(
                    child: Semantics(
                      label:
                          '${weekday(days[index].weekday)}, ${counts[index]} tracks',
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Text(
                              counts[index].toString(),
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(
                                    fontFeatures: LumaTypography.tabularFigures,
                                  ),
                            ),
                            const SizedBox(height: 4),
                            Expanded(
                              child: Align(
                                alignment: Alignment.bottomCenter,
                                child: AnimatedContainer(
                                  duration: LumaMotion.duration(
                                    context,
                                    LumaMotion.ui,
                                  ),
                                  curve: LumaMotion.enterCurve,
                                  width: 18,
                                  height: maxCount == 0
                                      ? 5
                                      : 5.0 + (40 * counts[index] / maxCount),
                                  decoration: BoxDecoration(
                                    color: counts[index] == 0
                                        ? LumaColors.border
                                        : accent.withValues(
                                            alpha:
                                                .45 +
                                                .55 * counts[index] / maxCount,
                                          ),
                                    borderRadius: BorderRadius.circular(
                                      LumaRadii.signalBar,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              weekday(days[index].weekday),
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _profileMetric(IconData icon, String value, String label) => Container(
    constraints: const BoxConstraints(minHeight: 58),
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
    decoration: BoxDecoration(
      color: LumaColors.surface,
      borderRadius: BorderRadius.circular(LumaRadii.control),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.max,
      children: [
        Icon(icon, size: 16, color: LumaColors.muted),
        const SizedBox(width: 6),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  fontFeatures: LumaTypography.tabularFigures,
                ),
              ),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: LumaColors.muted, fontSize: 10),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Future<void> _openCommunityPlaylistDetail(
    BuildContext sheetContext,
    Map<String, dynamic> summary, {
    required bool addToLibrary,
  }) async {
    final id = '${summary['id'] ?? ''}';
    if (id.isEmpty) return;
    try {
      final payload = await ref
          .read(accountRepositoryProvider)
          .publicPlaylist(id);
      final tracks = (payload['tracks'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((item) => Track.fromJson(Map<String, dynamic>.from(item)))
          .where((track) => !track.isLocal && track.id.isNotEmpty)
          .toList(growable: false);
      if (!mounted || tracks.isEmpty) return;
      if (addToLibrary) {
        final playlist = Playlist(
          id: _newListenerId(),
          name: '${payload['name'] ?? summary['name'] ?? 'Community playlist'}',
          description: '${payload['description'] ?? ''}',
          coverUrl: '${payload['coverUrl'] ?? ''}',
          tracks: tracks,
          createdAt: DateTime.now(),
        );
        setState(() => _playlists = [..._playlists, playlist]);
        await _saveLibrary();
        if (mounted) {
          setState(() => _message = 'Added ${playlist.name} to your library.');
        }
      } else {
        setState(() => _navIndex = 0);
        await _play(tracks.first, tracks);
      }
      if (sheetContext.mounted) Navigator.pop(sheetContext);
    } catch (error) {
      if (mounted) setState(() => _message = 'Could not open playlist: $error');
    }
  }

  Future<void> _openReportComposer() async {
    if (_maintenanceMode) {
      if (mounted) {
        setState(() => _message = 'Reports are paused during maintenance.');
      }
      return;
    }
    final titleController = TextEditingController();
    final detailsController = TextEditingController();
    var category = 'bug';
    var sending = false;
    var screenshot = '';
    final submitted = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      sheetAnimationStyle: _sheetAnimation(context),
      backgroundColor: LumaColors.surface,
      builder: (sheetContext) => SafeArea(
        top: false,
        bottom: false,
        child: StatefulBuilder(
          builder: (context, setSheetState) => SizedBox(
            height: min(MediaQuery.sizeOf(context).height * .9, 820),
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                20,
                4,
                20,
                max(
                  20,
                  MediaQuery.viewInsetsOf(context).bottom +
                      _sheetBottomClearance(context),
                ),
              ),
              children: [
                Text(
                  'Send a report',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 6),
                Text(
                  'Your note goes to the Luma report inbox. It is reviewed before any code changes.',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: LumaColors.muted),
                ),
                const SizedBox(height: 14),
                Card(
                  color: LumaColors.surfaceRaised,
                  child: ListTile(
                    leading: _listenerAvatar(
                      _profileAvatar.isNotEmpty
                          ? _profileAvatar
                          : _googleAccount?.avatarUrl,
                      _profileName,
                      radius: 21,
                    ),
                    title: const Text('Reporting as'),
                    subtitle: Text(
                      _googleAccount?.email ?? _profileName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                const Text('What is this about?'),
                const SizedBox(height: 6),
                DropdownButtonFormField<String>(
                  initialValue: category,
                  items: const [
                    DropdownMenuItem(
                      value: 'bug',
                      child: Text('A bug or something broken'),
                    ),
                    DropdownMenuItem(
                      value: 'suggestion',
                      child: Text('An idea for Luma'),
                    ),
                    DropdownMenuItem(
                      value: 'preference',
                      child: Text('A product preference'),
                    ),
                  ],
                  onChanged: sending
                      ? null
                      : (value) =>
                            setSheetState(() => category = value ?? 'bug'),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: titleController,
                  maxLength: 100,
                  decoration: const InputDecoration(
                    labelText: 'Short title',
                    hintText: 'For example: Queue does not keep my order',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: detailsController,
                  minLines: 5,
                  maxLines: 8,
                  maxLength: 2400,
                  decoration: const InputDecoration(
                    labelText: 'What happened?',
                    hintText: 'What did you do, what did you expect, and what happened instead?',
                    alignLabelWithHint: true,
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  color: LumaColors.surfaceRaised,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.image_outlined, size: 18),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'Screenshot (optional)',
                                style: TextStyle(fontWeight: FontWeight.w600),
                              ),
                            ),
                            if (screenshot.isEmpty)
                              OutlinedButton.icon(
                                onPressed: sending
                                    ? null
                                    : () async {
                                        try {
                                          final image =
                                              await _chooseReportScreenshotDataUrl();
                                          if (image != null &&
                                              context.mounted) {
                                            setSheetState(
                                              () => screenshot = image,
                                            );
                                          }
                                        } catch (error) {
                                          if (context.mounted) {
                                            ScaffoldMessenger.of(
                                              context,
                                            ).showSnackBar(
                                              SnackBar(content: Text('$error')),
                                            );
                                          }
                                        }
                                      },
                                icon: const Icon(
                                  Icons.add_photo_alternate_outlined,
                                ),
                                label: const Text('Add image'),
                              )
                            else
                              IconButton(
                                tooltip: 'Remove screenshot',
                                onPressed: sending
                                    ? null
                                    : () =>
                                          setSheetState(() => screenshot = ''),
                                icon: const Icon(Icons.close_rounded),
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          screenshot.isEmpty
                              ? 'JPEG · compressed to 280 KB · avoid passwords or private information.'
                              : 'Screenshot attached · compressed before upload.',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: LumaColors.muted),
                        ),
                        if (screenshot.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(5),
                            child: Image.memory(
                              base64Decode(
                                screenshot.substring(
                                  screenshot.indexOf(',') + 1,
                                ),
                              ),
                              height: 150,
                              width: double.infinity,
                              fit: BoxFit.cover,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: sending
                      ? null
                      : () async {
                          final title = titleController.text.trim();
                          final description = detailsController.text.trim();
                          if (title.length < 8 || description.length < 20) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Add a title of at least 8 characters and details of at least 20 characters.',
                                ),
                              ),
                            );
                            return;
                          }
                          setSheetState(() => sending = true);
                          final account = ref.read(accountRepositoryProvider);
                          try {
                            final profileId =
                                _cloudProfileId ??
                                _googleAccount?.profileId ??
                                await account.deviceId();
                            final joinGoogleGroup = _googleAccount != null;
                            if (_cloudProfileId == null) {
                              _cloudProfileId = profileId;
                              await account.setActiveProfileId(profileId);
                            }
                            final report = {
                              'profileId': profileId,
                              'profileName': _profileName,
                              'category': category,
                              'title': title,
                              'description': description,
                              'pagePath': '/android',
                              'joinGoogleGroup': joinGoogleGroup,
                              if (screenshot.isNotEmpty)
                                'screenshot': screenshot,
                            };
                            try {
                              await _ensureCloudProfile(
                                requestedId: profileId,
                                joinGoogleGroup: joinGoogleGroup,
                                displayName: _profileName,
                              );
                              await account.submitReport(
                                profileId: profileId,
                                category: category,
                                title: title,
                                description: description,
                                pagePath: '/android',
                                screenshot: screenshot,
                              );
                            } on AccountRepositoryException catch (error) {
                              if (error.statusCode != null &&
                                  error.statusCode! < 500) {
                                rethrow;
                              }
                              await ref
                                  .read(profileSyncRepositoryProvider)
                                  .enqueueReport(report);
                            } catch (_) {
                              await ref
                                  .read(profileSyncRepositoryProvider)
                                  .enqueueReport(report);
                            }
                            if (context.mounted) Navigator.pop(context, true);
                          } catch (error) {
                            setSheetState(() => sending = false);
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Could not prepare the report: $error',
                                  ),
                                ),
                              );
                            }
                          }
                        },
                  icon: sending
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send_rounded),
                  label: Text(sending ? 'Sending…' : 'Send report'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (submitted == true && mounted) {
      setState(
        () => _message = 'Report sent. If you were offline, Luma will send it when the connection returns.',
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _searchHintTimer?.cancel();
    _listeningRoomTimer?.cancel();
    _appLinkSubscription?.cancel();
    _playerStateSubscription?.cancel();
    _playerErrorSubscription?.cancel();
    _playbackPositionSubscription?.cancel();
    _cloudSaveTimer?.cancel();
    _cloudRefreshTimer?.cancel();
    _recommendationRefreshTimer?.cancel();
    _maintenanceTimer?.cancel();
    _libraryScrubHintTimer?.cancel();
    _searchHint.dispose();
    _searchBarFocusNode
      ..removeListener(_handleSearchBarFocusChange)
      ..dispose();
    _listenTogetherView.dispose();
    _search.dispose();
    _libraryTrackSearch.dispose();
    _exploreScrollController.dispose();
    _libraryScrollController.dispose();
    _queueSnapshot.dispose();
    _navigationTransitionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _scheduleArtworkThemeUpdate();
    ref.watch(offlineTracksProvider);
    final downloadProgress = ref.watch(offlineDownloadQueueProvider);
    return PopScope<Object?>(
      canPop:
          _navIndex == 0 &&
          _selectedPlaylistId == null &&
          _catalogEntity == null,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || !mounted) return;
        if (_catalogEntity != null) {
          _closeCatalogDetails();
          return;
        }
        setState(() {
          if (_navIndex == 2 && _selectedPlaylistId != null) {
            _selectedPlaylistId = null;
            _clearLibraryTrackSearch();
          } else {
            _navIndex = 0;
            _selectedPlaylistId = null;
            _clearLibraryTrackSearch();
          }
          _message = '';
        });
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final sizeClass = windowSizeClassFor(constraints.maxWidth);
          final compact = sizeClass.isCompact;
          // Each view owns a SearchAnchor connected to the shared controller.
          // Keep only one page subtree mounted so back navigation cannot leave
          // two search routes attached during an AnimatedSwitcher transition.
          final content = ValueListenableBuilder<Color>(
            valueListenable: widget.artworkAccent,
            builder: (context, accent, _) {
              final activeView = _activeView();
              return Theme(
                data: _themeWithAccent(context, accent),
                child: compact
                    ? activeView
                    : Row(
                        children: [
                          _wideNavigation(constraints.maxWidth),
                          const VerticalDivider(width: 1, thickness: 1),
                          Expanded(
                            child: Center(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 1440,
                                ),
                                child: activeView,
                              ),
                            ),
                          ),
                        ],
                      ),
              );
            },
          );

          return Stack(
            fit: StackFit.expand,
            children: [
              Scaffold(
                // Keep the scrollable viewport above the mini-player and nav bar.
                // Extending behind them hid the last rows and genre actions.
                extendBody: false,
                body: DecoratedBox(
                  decoration: const BoxDecoration(color: LumaColors.background),
                  child: SafeArea(
                    bottom: !compact,
                    child: Column(
                      children: [
                        if (_maintenanceMode)
                          Material(
                            color: const Color(0xFF3B2A12),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.build_circle_outlined,
                                    color: Color(0xFFFFD166),
                                    size: 18,
                                  ),
                                  const SizedBox(width: 9),
                                  Expanded(
                                    child: Text(
                                      _maintenanceMessage,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Color(0xFFFFE8B0),
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () => setState(() {
                                      _navIndex = 2;
                                      _libraryIndex = 2;
                                    }),
                                    child: const Text('Downloads'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        if (downloadProgress != null)
                          _downloadProgressBanner(downloadProgress),
                        Expanded(
                          child: compact
                              ? GestureDetector(
                                  behavior: HitTestBehavior.deferToChild,
                                  onHorizontalDragStart:
                                      _onCompactNavigationDragStart,
                                  onHorizontalDragUpdate:
                                      _onCompactNavigationDragUpdate,
                                  onHorizontalDragEnd:
                                      _onCompactNavigationDragEnd,
                                  child: AnimatedBuilder(
                                    animation: _navigationTransitionController,
                                    child: content,
                                    builder: (context, child) {
                                      final progress = LumaMotion.enterCurve
                                          .transform(
                                            _navigationTransitionController
                                                .value,
                                          );
                                      final offset =
                                          _navigationTransitionDirection *
                                          (1 - progress) *
                                          18;
                                      return Transform.translate(
                                        offset: Offset(offset, 0),
                                        child: child,
                                      );
                                    },
                                  ),
                                )
                              : content,
                        ),
                      ],
                    ),
                  ),
                ),
                bottomNavigationBar: compact ? _bottomArea() : _widePlayerBar(),
              ),
              Positioned.fill(
                child: AnimatedSwitcher(
                  duration: LumaMotion.duration(context, LumaMotion.ui),
                  switchInCurve: LumaMotion.enterCurve,
                  switchOutCurve: LumaMotion.exitCurve,
                  transitionBuilder: (child, animation) =>
                      FadeTransition(opacity: animation, child: child),
                  child: _profileSwitching
                      ? KeyedSubtree(
                          key: ValueKey('switch-$_switchingProfileName'),
                          child: _listenerSwitchLoadingOverlay(context),
                        )
                      : const SizedBox.shrink(key: ValueKey('profile-ready')),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  void _scheduleArtworkThemeUpdate() {
    if (!_uiPreferencesLoaded) return;
    final track = _current;
    final key = track == null
        ? null
        : '${track.albumId.isEmpty ? 'track:${track.source}:${track.id}' : 'album:${track.albumId}'}|${track.cover.trim()}';
    if (_artworkThemeTrackKey == key) return;
    _artworkThemeTrackKey = key;
    if (!_dynamicArtworkColorEnabled) {
      widget.onArtworkAccentChanged(LumaColors.lime);
      return;
    }
    final generation = ++_artworkThemeGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _artworkThemeGeneration) return;
      if (track == null) {
        widget.onArtworkAccentChanged(LumaColors.lime);
        return;
      }
      final cached = _artworkAccentCache[key];
      if (cached != null) {
        widget.onArtworkAccentChanged(cached);
        return;
      }
      unawaited(_extractArtworkAccent(track, key!, generation));
    });
  }

  Future<void> _extractArtworkAccent(
    Track track,
    String key,
    int generation,
  ) async {
    Color? accent;
    for (final provider in await _artworkImageCandidates(track)) {
      try {
        accent = await extractArtworkAccent(provider);
        if (accent != null) break;
      } catch (_) {
        // Artwork is optional; retain the Luma lime fallback when unavailable.
      }
    }
    if (!mounted || generation != _artworkThemeGeneration) return;
    if (accent == null) {
      widget.onArtworkAccentChanged(LumaColors.lime);
      return;
    }
    _artworkAccentCache[key] = accent;
    if (_artworkAccentCache.length > 64) {
      _artworkAccentCache.remove(_artworkAccentCache.keys.first);
    }
    widget.onArtworkAccentChanged(accent);
  }

  Future<List<ImageProvider<Object>>> _artworkImageCandidates(
    Track track,
  ) async {
    final candidates = <ImageProvider<Object>>[];
    final cover = track.cover.trim();
    if (cover.startsWith('data:image/')) {
      final comma = cover.indexOf(',');
      if (comma >= 0) {
        try {
          candidates.add(MemoryImage(base64Decode(cover.substring(comma + 1))));
        } on FormatException {
          // Ignore malformed artwork and try the track's other sources.
        }
      }
    } else if (cover.isNotEmpty) {
      final uri = Uri.tryParse(cover);
      if (uri?.scheme == 'http' || uri?.scheme == 'https') {
        candidates.add(NetworkImage(cover));
      } else {
        try {
          final path = uri?.scheme == 'file' ? uri!.toFilePath() : cover;
          final file = File(path);
          if (await file.exists()) candidates.add(FileImage(file));
        } catch (_) {
          // Synced library entries can refer to a file on another device.
        }
      }
    }

    if (track.isLocal && track.uri.isNotEmpty) {
      try {
        final path = await ref
            .read(localAudioRepositoryProvider)
            .artworkFor(track);
        if (path != null && await File(path).exists()) {
          candidates.add(FileImage(File(path)));
        }
      } catch (_) {
        // Embedded artwork extraction must never delay audio or navigation.
      }
    }
    if (candidates.isEmpty && track.id.length == 11 && !track.isLocal) {
      candidates.add(
        NetworkImage('https://i.ytimg.com/vi/${track.id}/hqdefault.jpg'),
      );
    }
    return candidates;
  }

  Widget _listenerSwitchLoadingOverlay(BuildContext context) {
    final accent = _accentColor(_switchingProfileAccent);
    return Material(
      color: LumaColors.background.withValues(alpha: .98),
      child: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: accent.withValues(alpha: .6)),
                    boxShadow: [
                      BoxShadow(
                        color: accent.withValues(alpha: .12),
                        blurRadius: 28,
                      ),
                    ],
                  ),
                  child: _profileAvatarWidget(
                    avatar: _switchingProfileAvatar,
                    name: _switchingProfileName,
                    accent: _switchingProfileAccent,
                    radius: 34,
                  ),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.4,
                    color: accent,
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  'Switching to ${_switchingProfileName.isEmpty ? 'your listener' : _switchingProfileName}',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                Text(
                  'Loading this listener’s likes, playlists, and listening history.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: LumaColors.muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  int get _primaryNavigationIndex => switch (_navIndex) {
    4 || 5 => 1,
    final value => min(value, 3),
  };

  ThemeData _themeWithAccent(BuildContext context, Color accent) {
    final theme = Theme.of(context);
    final extensions = theme.extensions.values
        .where((extension) => extension is! LumaTokens)
        .toList();
    extensions.add(LumaTokens.of(context).copyWith(playbackAccent: accent));
    return theme.copyWith(
      colorScheme: theme.colorScheme.copyWith(
        primary: accent,
        onPrimary: LumaColors.background,
      ),
      extensions: extensions,
    );
  }

  Widget _activeView() => switch (_navIndex) {
    0 => _homeView(),
    1 => _exploreView(),
    2 => _libraryView(),
    3 => _moreView(),
    4 => _catalogEntity == null ? _albumsView() : _catalogDetailView(),
    5 => _catalogEntity == null ? _artistsView() : _catalogDetailView(),
    _ => _homeView(),
  };

  Widget _moreView() => Column(
    children: [
      _topBar(),
      Expanded(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                18,
                8,
                18,
                _bottomScrollClearance(context),
              ),
              children: [
                Text('More', style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 4),
                Text(
                  'Your listener, shared music, and playback preferences.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 16),
                Material(
                  color: LumaColors.surfaceRaised,
                  borderRadius: BorderRadius.circular(LumaRadii.card),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(LumaRadii.card),
                    onTap: () => unawaited(_openAccountSettings()),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          _profileAvatarWidget(
                            avatar: _profileAvatar.isEmpty
                                ? _googleAccount?.avatarUrl ?? ''
                                : _profileAvatar,
                            name: _profileName,
                            accent: _profileAccent,
                            radius: 25,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _profileName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium,
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  _googleAccount?.email ??
                                      'Saved on this device',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Active listener · manage profiles and sync',
                                  style: Theme.of(context).textTheme.labelSmall
                                      ?.copyWith(color: LumaColors.muted),
                                ),
                              ],
                            ),
                          ),
                          const Icon(
                            Icons.chevron_right_rounded,
                            color: LumaColors.muted,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                _moreSectionLabel(context, 'COMMUNITY'),
                const SizedBox(height: 8),
                _moreActionGroup(),
                const SizedBox(height: 20),
                _moreSectionLabel(context, 'PLAYBACK & APPEARANCE'),
                const SizedBox(height: 8),
                Material(
                  color: LumaColors.surfaceRaised,
                  borderRadius: BorderRadius.circular(LumaRadii.card),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      _moreSwitchTile(
                        context: context,
                        icon: Icons.palette_outlined,
                        title: 'Dynamic color',
                        subtitle: 'Tint controls from the current album cover',
                        value: _dynamicArtworkColorEnabled,
                        onChanged: (value) =>
                            unawaited(_setDynamicArtworkColorEnabled(value)),
                      ),
                      _morePreferenceDivider(),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.graphic_eq_rounded,
                                  color: widget.artworkAccent.value,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Seek bar style',
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium,
                                      ),
                                      Text(
                                        'Choose how playback progress is drawn',
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            SizedBox(
                              width: double.infinity,
                              child: SegmentedButton<SeekBarStyle>(
                                showSelectedIcon: false,
                                segments: const [
                                  ButtonSegment(
                                    value: SeekBarStyle.wave,
                                    label: Text('Wave'),
                                  ),
                                  ButtonSegment(
                                    value: SeekBarStyle.bars,
                                    label: Text('Bars'),
                                  ),
                                  ButtonSegment(
                                    value: SeekBarStyle.line,
                                    label: Text('Line'),
                                  ),
                                ],
                                selected: {_seekBarStyle},
                                onSelectionChanged: (selection) {
                                  if (selection.isEmpty) return;
                                  unawaited(_setSeekBarStyle(selection.first));
                                },
                                style: ButtonStyle(
                                  backgroundColor:
                                      WidgetStateProperty.resolveWith((states) {
                                        if (states.contains(
                                          WidgetState.selected,
                                        )) {
                                          return widget.artworkAccent.value
                                              .withValues(alpha: .18);
                                        }
                                        return LumaColors.surfaceRaised;
                                      }),
                                  foregroundColor:
                                      WidgetStateProperty.resolveWith((states) {
                                        if (states.contains(
                                          WidgetState.selected,
                                        )) {
                                          return widget.artworkAccent.value;
                                        }
                                        return LumaColors.muted;
                                      }),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      _morePreferenceDivider(),
                      _moreSwitchTile(
                        context: context,
                        icon: Icons.view_agenda_outlined,
                        title: 'Compact recents',
                        subtitle:
                            'Use compact rows in Browse · Recently played',
                        value: _browseRecentCompact,
                        onChanged: (value) =>
                            unawaited(_setBrowseRecentCompactEnabled(value)),
                      ),
                      _morePreferenceDivider(),
                      _moreSwitchTile(
                        context: context,
                        icon: Icons.compare_arrows_rounded,
                        title: 'Segmented crossfade',
                        subtitle: _segmentedCrossfadeEnabled
                            ? 'DJ Mix blends the next track over 6 seconds'
                            : 'DJ Mix uses a short 0.9 second handoff',
                        value: _segmentedCrossfadeEnabled,
                        onChanged: (value) =>
                            unawaited(_setSegmentedCrossfadeEnabled(value)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                _moreSectionLabel(context, 'EXPLORE'),
                const SizedBox(height: 8),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final cards = [
                      _moreHubCard(
                        icon: Icons.album_outlined,
                        title: 'Albums',
                        subtitle: 'From your listening',
                        onTap: () => _changeNav(4),
                      ),
                      _moreHubCard(
                        icon: Icons.person_outline_rounded,
                        title: 'Artists',
                        subtitle: 'In your rotation',
                        onTap: () => _changeNav(5),
                      ),
                    ];
                    return constraints.maxWidth < 440
                        ? Column(
                            children: [
                              cards[0],
                              const SizedBox(height: 8),
                              cards[1],
                            ],
                          )
                        : Row(
                            children: [
                              Expanded(child: cards[0]),
                              const SizedBox(width: 10),
                              Expanded(child: cards[1]),
                            ],
                          );
                  },
                ),
                const SizedBox(height: 18),
                Text(
                  'Playlists, likes, downloads, and music on this device are in Library.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ),
    ],
  );

  Widget _wideNavigation(double availableWidth) {
    final sizeClass = windowSizeClassFor(availableWidth);
    if (sizeClass.isLarge) {
      return SizedBox(
        width: min(300, availableWidth * .24),
        child: NavigationDrawer(
          selectedIndex: _primaryNavigationIndex,
          onDestinationSelected: _changeNav,
          children: const [
            Padding(
              padding: EdgeInsets.fromLTRB(24, 24, 24, 18),
              child: Text(
                'LUMA',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 4,
                ),
              ),
            ),
            NavigationDrawerDestination(
              icon: Icon(Icons.explore_outlined),
              selectedIcon: Icon(Icons.explore_rounded),
              label: Text('Browse'),
            ),
            NavigationDrawerDestination(
              icon: Icon(Icons.search_rounded),
              selectedIcon: Icon(Icons.search_rounded),
              label: Text('Search'),
            ),
            NavigationDrawerDestination(
              icon: Icon(Icons.library_music_outlined),
              selectedIcon: Icon(Icons.library_music_rounded),
              label: Text('Library'),
            ),
            NavigationDrawerDestination(
              icon: Icon(Icons.more_horiz_rounded),
              selectedIcon: Icon(Icons.more_horiz_rounded),
              label: Text('More'),
            ),
          ],
        ),
      );
    }

    final extended = sizeClass == WindowSizeClass.expanded;
    return NavigationRail(
      extended: extended,
      labelType: extended ? null : NavigationRailLabelType.all,
      selectedIndex: _primaryNavigationIndex,
      onDestinationSelected: _changeNav,
      destinations: const [
        NavigationRailDestination(
          icon: Icon(Icons.explore_outlined),
          selectedIcon: Icon(Icons.explore_rounded),
          label: Text('Browse'),
        ),
        NavigationRailDestination(
          icon: Icon(Icons.search_rounded),
          selectedIcon: Icon(Icons.search_rounded),
          label: Text('Search'),
        ),
        NavigationRailDestination(
          icon: Icon(Icons.library_music_outlined),
          selectedIcon: Icon(Icons.library_music_rounded),
          label: Text('Library'),
        ),
        NavigationRailDestination(
          icon: Icon(Icons.more_horiz_rounded),
          selectedIcon: Icon(Icons.more_horiz_rounded),
          label: Text('More'),
        ),
      ],
    );
  }

  Widget _widePlayerBar() => _current == null
      ? const SizedBox.shrink()
      : Material(
          color: LumaColors.background,
          child: SafeArea(top: false, child: _miniPlayer()),
        );

  Future<SearchBundle> _searchSuggestions(String query, int generation) async {
    final key = query.trim().toLowerCase();
    final cached = _searchSuggestionCache[key];
    if (cached != null) return cached;
    final existingRequest = _searchSuggestionRequests[key];
    if (existingRequest != null) return existingRequest;

    // Cancel stale prefixes before they reach the relatively expensive music
    // catalog, and share the in-flight request while SearchAnchor rebuilds.
    late final Future<SearchBundle> request;
    request = _fetchSearchSuggestions(query, key, generation).whenComplete(() {
      if (identical(_searchSuggestionRequests[key], request)) {
        _searchSuggestionRequests.remove(key);
      }
    });
    _searchSuggestionRequests[key] = request;
    return request;
  }

  void _rememberSearchQuery(String query) {
    final term = query.trim();
    if (term.length < 2) return;
    final key = term.toLowerCase();
    setState(() {
      _recentSearches = [
        term,
        ..._recentSearches.where((item) => item.toLowerCase() != key),
      ].take(12).toList(growable: false);
    });
    unawaited(_saveLibrary(syncCloud: false));
  }

  void _removeRecentSearch(String query) {
    setState(() {
      _recentSearches = _recentSearches
          .where((item) => item.toLowerCase() != query.toLowerCase())
          .toList(growable: false);
    });
    unawaited(_saveLibrary(syncCloud: false));
  }

  void _clearRecentSearches() {
    if (_recentSearches.isEmpty) return;
    setState(() => _recentSearches = const <String>[]);
    unawaited(_saveLibrary(syncCloud: false));
  }

  Future<SearchBundle> _fetchSearchSuggestions(
    String query,
    String key,
    int generation,
  ) async {
    await Future<void>.delayed(_searchDebounce);
    if (generation != _searchSuggestionGeneration) {
      return const SearchBundle(tracks: [], artists: [], albums: []);
    }
    final result = await LumaApi(_client, _baseUrl).suggest(query);
    if (generation == _searchSuggestionGeneration) {
      _searchSuggestionCache[key] = result;
      if (result.tracks.isNotEmpty) {
        _queueAudioWarmup(result.tracks.first);
      }
      while (_searchSuggestionCache.length > 24) {
        _searchSuggestionCache.remove(_searchSuggestionCache.keys.first);
      }
    }
    return result;
  }

  void _queueAudioWarmup(Track track) {
    if (track.isLocal ||
        track.id.length != 11 ||
        _warmedAudioTrackIds.contains(track.id) ||
        _warmingAudioTrackIds.contains(track.id)) {
      return;
    }
    _pendingAudioWarmup = track;
    if (!_audioWarmupRunning) unawaited(_drainAudioWarmups());
  }

  Future<void> _drainAudioWarmups() async {
    if (_audioWarmupRunning || _baseUrl.isEmpty) return;
    _audioWarmupRunning = true;
    try {
      while (mounted && _pendingAudioWarmup != null) {
        final track = _pendingAudioWarmup!;
        _pendingAudioWarmup = null;
        if (_warmedAudioTrackIds.contains(track.id) ||
            !_warmingAudioTrackIds.add(track.id)) {
          continue;
        }
        try {
          await LumaApi(_client, _baseUrl).prepare(track);
          _warmedAudioTrackIds.add(track.id);
          if (_warmedAudioTrackIds.length > 160) {
            _warmedAudioTrackIds.remove(_warmedAudioTrackIds.first);
          }
        } catch (_) {
          // Warming is opportunistic; normal playback still resolves on demand.
        } finally {
          _warmingAudioTrackIds.remove(track.id);
        }
      }
    } finally {
      _audioWarmupRunning = false;
      if (mounted && _pendingAudioWarmup != null) {
        unawaited(_drainAudioWarmups());
      }
    }
  }

  Iterable<Widget> _buildSearchSuggestions(
    BuildContext context,
    SearchController controller,
  ) {
    final query = controller.text.trim();
    if (_activeSuggestionQuery != query) {
      _activeSuggestionQuery = query;
      _activeSuggestionGeneration = ++_searchSuggestionGeneration;
    }
    final generation = _activeSuggestionGeneration;
    if (query.isEmpty) {
      final recent = <String, Track>{};
      final recommended = <String, Track>{};
      for (final track in _recent) {
        recent.putIfAbsent(track.id, () => track);
      }
      for (final track in [..._suggestedTracks, ..._online]) {
        recommended.putIfAbsent(track.id, () => track);
      }
      if (_recentSearches.isEmpty && recent.isEmpty && recommended.isEmpty) {
        return [_searchGenreTiles(controller), const _SearchWelcomePanel()];
      }
      return [
        const _SearchSectionLabel(label: 'Explore by mood'),
        _searchGenreTiles(controller),
        if (_recentSearches.isNotEmpty) ...[
          Row(
            children: [
              const Expanded(
                child: _SearchSectionLabel(label: 'Recent searches'),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: TextButton(
                  onPressed: _clearRecentSearches,
                  child: const Text('Clear all'),
                ),
              ),
            ],
          ),
          SizedBox(
            height: 40,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              scrollDirection: Axis.horizontal,
              itemCount: _recentSearches.take(8).length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final item = _recentSearches[index];
                return InputChip(
                  label: Text(
                    item,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  avatar: const Icon(Icons.history_rounded, size: 16),
                  onPressed: () => _submitSearch(item),
                  onDeleted: () => _removeRecentSearch(item),
                  deleteButtonTooltipMessage:
                      'Remove $item from recent searches',
                  backgroundColor: LumaColors.surfaceRaised,
                  side: BorderSide.none,
                  shape: const StadiumBorder(),
                );
              },
            ),
          ),
        ],
        if (recent.isNotEmpty) ...[
          const _SearchSectionLabel(label: 'Pick up where you left off'),
          _searchTrackShelf(
            recent.values.take(8).toList(growable: false),
            controller,
            queue: _recent,
          ),
        ],
        if (recommended.isNotEmpty) ...[
          const _SearchSectionLabel(label: 'Made for your next listen'),
          _searchTrackShelf(
            recommended.values.take(8).toList(growable: false),
            controller,
            queue: _suggestedTracks.isNotEmpty ? _suggestedTracks : _online,
          ),
        ],
      ];
    }

    if (query.length < 2) {
      return const [_SearchHintPanel()];
    }

    if (_baseUrl.isEmpty) {
      return const [_SearchLoadingPanel(label: 'Connecting to Luma…')];
    }

    return [
      FutureBuilder<SearchBundle>(
        future: _searchSuggestions(query, generation),
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return _searchStateTransition(
              'loading',
              const _SearchLoadingPanel(
                label: 'Searching songs, artists, and albums…',
              ),
            );
          }
          if (snapshot.hasError) {
            return _searchStateTransition(
              'error',
              const _SearchMessagePanel(
                icon: Icons.wifi_off_rounded,
                title: 'Search is unavailable right now',
                detail: 'Check your connection or try the search again.',
              ),
            );
          }

          final bundle =
              snapshot.data ??
              const SearchBundle(tracks: [], artists: [], albums: []);
          final count =
              bundle.tracks.length +
              bundle.artists.length +
              bundle.albums.length;
          if (count == 0) {
            return _searchStateTransition(
              'empty',
              const _SearchMessagePanel(
                icon: Icons.search_rounded,
                title: 'No close matches yet',
                detail: 'Try another spelling or browse the full results.',
              ),
            );
          }

          return _searchStateTransition(
            'results',
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _SearchSectionLabel(label: 'Results', count: count),
                if (bundle.tracks.isNotEmpty) ...[
                  _SearchSectionLabel(
                    label: 'Search',
                    count: bundle.tracks.length,
                  ),
                  _bestTrackSearchSuggestion(
                    bundle.tracks.first,
                    controller,
                    queue: bundle.tracks,
                  ),
                  if (bundle.tracks.length > 1) ...[
                    for (final track in bundle.tracks.skip(1).take(3))
                      _trackSearchSuggestion(
                        track,
                        controller,
                        queue: bundle.tracks,
                        detail: [
                          track.artist,
                          track.album,
                        ].where((part) => part.trim().isNotEmpty).join(' · '),
                      ),
                  ],
                ],
                if (bundle.artists.isNotEmpty) ...[
                  _SearchSectionLabel(
                    label: 'Artists',
                    count: bundle.artists.length,
                  ),
                  _searchEntityShelf(
                    bundle.artists.take(8).toList(growable: false),
                    controller,
                    circular: true,
                  ),
                ],
                if (bundle.albums.isNotEmpty)
                  _SearchSectionLabel(
                    label: 'Albums',
                    count: bundle.albums.length,
                  ),
                for (final album in bundle.albums.take(4))
                  _entitySearchSuggestion(album, controller),
              ],
            ),
          );
        },
      ),
    ];
  }

  Widget _searchGenreTiles(SearchController controller) {
    const genres = <(String, IconData)>[
      ('Pop', Icons.auto_awesome_rounded),
      ('Latin', Icons.graphic_eq_rounded),
      ('R&B', Icons.nightlight_round),
      ('Electronic', Icons.bolt_rounded),
      ('Indie', Icons.spa_rounded),
      ('Rock', Icons.music_note_rounded),
    ];
    final artwork = <Track>[
      ..._suggestedTracks,
      ..._recent,
      ..._liked,
      ..._online,
    ];
    return SizedBox(
      height: 108,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        scrollDirection: Axis.horizontal,
        itemCount: genres.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          final (genre, icon) = genres[index];
          final track = artwork.isEmpty
              ? null
              : artwork[index % artwork.length];
          final accent = LumaColors
              .profilePalette[index % LumaColors.profilePalette.length];
          return SizedBox(
            width: 154,
            child: Material(
              color: LumaColors.surface,
              borderRadius: BorderRadius.circular(LumaRadii.card),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () {
                  HapticFeedback.selectionClick();
                  controller.closeView(null);
                  _openGenre(genre);
                },
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomLeft,
                          end: Alignment.topRight,
                          colors: [
                            LumaColors.background,
                            accent.withValues(alpha: .24),
                          ],
                        ),
                      ),
                    ),
                    if (track != null)
                      Positioned(
                        right: 12,
                        top: 12,
                        child: Transform.rotate(
                          angle: .14,
                          child: TrackCover(track: track, size: 54, radius: 8),
                        ),
                      )
                    else
                      Positioned(
                        right: 16,
                        top: 14,
                        child: Icon(icon, size: 42, color: accent),
                      ),
                    Positioned(
                      left: 12,
                      right: 6,
                      bottom: 10,
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              genre,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                          const Icon(Icons.arrow_outward_rounded, size: 15),
                        ],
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
  }

  Widget _searchSuggestionsView(Iterable<Widget> suggestions) {
    final children = suggestions.toList(growable: false);
    final query = _search.text.trim();
    final showAllResults = query.length >= 2;

    return Builder(
      builder: (context) {
        final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
        final safeBottomInset = MediaQuery.viewPaddingOf(context).bottom;
        final bottomInset = max(keyboardInset, safeBottomInset);

        return Stack(
          fit: StackFit.expand,
          children: [
            ListView(
              padding: EdgeInsets.only(
                bottom:
                    bottomInset +
                    _bottomScrollClearance(context) +
                    (showAllResults ? 84 : 16),
              ),
              children: children,
            ),
            if (showAllResults)
              Positioned(
                left: 0,
                right: 0,
                bottom: bottomInset,
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    color: LumaColors.background,
                    border: Border(top: BorderSide(color: LumaColors.border)),
                  ),
                  child: _viewAllSearchResults(_search, query),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _searchStateTransition(String state, Widget child) => AnimatedSwitcher(
    duration: LumaMotion.duration(context, LumaMotion.artworkSwap),
    switchInCurve: LumaMotion.enterCurve,
    switchOutCurve: LumaMotion.exitCurve,
    transitionBuilder: (child, animation) =>
        FadeTransition(opacity: animation, child: child),
    child: KeyedSubtree(key: ValueKey(state), child: child),
  );

  Widget _searchTrackShelf(
    List<Track> tracks,
    SearchController controller, {
    required Iterable<Track> queue,
  }) => SizedBox(
    height: 154,
    child: ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      scrollDirection: Axis.horizontal,
      itemCount: tracks.length,
      separatorBuilder: (_, _) => const SizedBox(width: 10),
      itemBuilder: (context, index) {
        final track = tracks[index];
        return SizedBox(
          width: 112,
          child: Material(
            color: LumaColors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(LumaRadii.control),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () {
                _rememberSearchQuery(controller.text);
                controller.closeView(track.title);
                setState(() => _navIndex = 0);
                unawaited(_play(track, queue.toList(growable: false)));
              },
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TrackCover(track: track, size: 82, radius: 4),
                    const SizedBox(height: 7),
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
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
          ),
        );
      },
    ),
  );

  Widget _searchEntityShelf(
    List<SearchEntity> entities,
    SearchController controller, {
    required bool circular,
  }) => SizedBox(
    height: 94,
    child: ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      scrollDirection: Axis.horizontal,
      itemCount: entities.length,
      separatorBuilder: (_, _) => const SizedBox(width: 10),
      itemBuilder: (context, index) {
        final entity = entities[index];
        return SizedBox(
          width: 176,
          child: Material(
            color: LumaColors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(LumaRadii.control),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(LumaRadii.control),
              onTap: () {
                _rememberSearchQuery(controller.text);
                controller.closeView(entity.title);
                _search.text = entity.title;
                setState(() => _navIndex = 1);
                unawaited(_openCatalogEntity(entity, parentIndex: 1));
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    _SearchEntityCover(
                      entity: entity,
                      circular: circular,
                      size: 48,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            entity.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              height: 1.15,
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Artist',
                            style: TextStyle(
                              color: LumaColors.muted,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: LumaColors.muted,
                      size: 20,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ),
  );

  Widget _bestTrackSearchSuggestion(
    Track track,
    SearchController controller, {
    required Iterable<Track> queue,
  }) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
    child: Material(
      color: LumaColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(LumaRadii.control),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(LumaRadii.control),
        onTap: () {
          _rememberSearchQuery(controller.text);
          controller.closeView(track.title);
          setState(() => _navIndex = 0);
          unawaited(_play(track, queue.toList(growable: false)));
        },
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              TrackCover(track: track, size: 64, radius: 4),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'TOP MATCH',
                      style: TextStyle(
                        color: LumaColors.muted,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      track.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        height: 1.15,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      [
                        track.artist,
                        track.album,
                      ].where((part) => part.trim().isNotEmpty).join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: LumaColors.muted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const SizedBox.square(
                dimension: 44,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: LumaColors.surfaceRaised,
                    borderRadius: BorderRadius.all(
                      Radius.circular(LumaRadii.control),
                    ),
                  ),
                  child: Icon(Icons.play_arrow_rounded, color: LumaColors.ink),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _trackSearchSuggestion(
    Track track,
    SearchController controller, {
    required Iterable<Track> queue,
    required String detail,
  }) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
    child: Material(
      color: LumaColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(LumaRadii.control),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(LumaRadii.control),
        onTap: () {
          _rememberSearchQuery(controller.text);
          controller.closeView(track.title);
          setState(() => _navIndex = 0);
          final nextQueue = <Track>[
            track,
            ...queue.where((item) => item.id != track.id),
          ];
          unawaited(_play(track, nextQueue));
        },
        child: Padding(
          padding: const EdgeInsets.all(9),
          child: Row(
            children: [
              TrackCover(track: track, size: 48, radius: 4),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                        height: 1.15,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      detail,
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
              const SizedBox(width: 8),
              const Icon(
                Icons.play_arrow_rounded,
                color: LumaColors.muted,
                size: 22,
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _entitySearchSuggestion(
    SearchEntity entity,
    SearchController controller,
  ) {
    final artist = entity.artist.trim();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
      child: Material(
        color: LumaColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(LumaRadii.control),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(LumaRadii.control),
          onTap: () {
            _rememberSearchQuery(controller.text);
            controller.closeView(entity.title);
            _search.text = entity.title;
            setState(() => _navIndex = 1);
            unawaited(_openCatalogEntity(entity, parentIndex: 1));
          },
          child: Padding(
            padding: const EdgeInsets.all(9),
            child: Row(
              children: [
                _SearchEntityCover(entity: entity, circular: false, size: 52),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(
                            Icons.album_outlined,
                            color: LumaColors.muted,
                            size: 14,
                          ),
                          SizedBox(width: 5),
                          Text(
                            'ALBUM',
                            style: TextStyle(
                              color: LumaColors.muted,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              letterSpacing: .7,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        entity.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                          height: 1.15,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        artist.isEmpty ? 'Album' : artist,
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
                const SizedBox(width: 8),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: LumaColors.muted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _viewAllSearchResults(SearchController controller, String query) =>
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
        child: SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () {
              _rememberSearchQuery(query);
              _preserveSearchQueryOnClose = true;
              controller.closeView(query);
              setState(() => _navIndex = 1);
              unawaited(_searchOnline(query));
            },
            icon: const Icon(Icons.search_rounded, size: 18),
            label: const Text('See all results'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              foregroundColor: LumaColors.ink,
              side: const BorderSide(color: LumaColors.border),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
            ),
          ),
        ),
      );

  void _submitSearch(String query) {
    final term = query.trim();
    if (term.isEmpty) return;
    _rememberSearchQuery(term);
    _preserveSearchQueryOnClose = true;
    _search.closeView(term);
    setState(() => _navIndex = 1);
    unawaited(_searchOnline(term));
  }

  Widget _topBar() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final sizeClass = windowSizeClassFor(constraints.maxWidth);
        return Row(
          children: [
            Semantics(
              button: true,
              label: 'Luma Music home',
              child: Tooltip(
                message: 'Luma Music home',
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(LumaRadii.control),
                    onTap: _goToBrowseHome,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _LumaMark(
                            size: LumaLayout.brandMarkSize,
                            accent: widget.artworkAccent,
                          ),
                          if (!sizeClass.isCompact) ...[
                            SizedBox(width: LumaLayout.brandMarkTextGap),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'LUMA',
                                  style: Theme.of(context).textTheme.labelLarge
                                      ?.copyWith(fontWeight: FontWeight.w900),
                                ),
                                Text(
                                  'Your frequency',
                                  style: Theme.of(context).textTheme.labelSmall
                                      ?.copyWith(color: LumaColors.muted),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (_navIndex == 1) ...[
              SizedBox(
                width: sizeClass.isCompact
                    ? LumaLayout.compactBrandSearchGap
                    : LumaLayout.brandSearchGap,
              ),
              Expanded(
                child: SearchAnchor(
                  searchController: _search,
                  isFullScreen: true,
                  viewLeading: IconButton(
                    tooltip: 'Go to Luma home',
                    onPressed: _goToBrowseHome,
                    icon: _LumaMark(size: 25, accent: widget.artworkAccent),
                  ),
                  viewTrailing: [
                    ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _search,
                      builder: (context, value, _) => value.text.isEmpty
                          ? const SizedBox.shrink()
                          : IconButton(
                              tooltip: 'Clear search',
                              onPressed: _search.clear,
                              icon: const Icon(Icons.close_rounded, size: 18),
                            ),
                    ),
                  ],
                  viewHintText: 'Find a song, artist, or album',
                  textInputAction: TextInputAction.search,
                  textCapitalization: TextCapitalization.none,
                  viewOnChanged: _handleSearchTyping,
                  viewOnSubmitted: _submitSearch,
                  viewBuilder: _searchSuggestionsView,
                  viewOnClose: () {
                    if (!_preserveSearchQueryOnClose && _navIndex != 1) {
                      _search.clear();
                      _activeSuggestionQuery = null;
                      _searchSuggestionGeneration++;
                      if (_online.isNotEmpty && mounted) {
                        setState(() => _online = []);
                      }
                    }
                    _preserveSearchQueryOnClose = false;
                  },
                  suggestionsBuilder: _buildSearchSuggestions,
                  viewBackgroundColor: LumaColors.background,
                  viewElevation: 0,
                  viewSide: BorderSide.none,
                  viewShape: const StadiumBorder(),
                  headerHeight: 60,
                  headerTextStyle: const TextStyle(
                    color: LumaColors.ink,
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                  headerHintStyle: const TextStyle(
                    color: LumaColors.muted,
                    fontSize: 14,
                  ),
                  dividerColor: LumaColors.border,
                  builder: (context, controller) =>
                      ValueListenableBuilder<String>(
                        valueListenable: _searchHint,
                        builder: (context, hint, _) => AnimatedScale(
                          scale: _searchBarFocused ? 1.015 : 1,
                          duration: LumaMotion.duration(context, LumaMotion.ui),
                          curve: LumaMotion.enterCurve,
                          child: SearchBar(
                            focusNode: _searchBarFocusNode,
                            controller: controller,
                            hintText: hint,
                            onTap: controller.openView,
                            onChanged: _handleSearchTyping,
                            onSubmitted: _submitSearch,
                            textInputAction: TextInputAction.search,
                            textCapitalization: TextCapitalization.none,
                            leading: const Icon(Icons.search_rounded, size: 20),
                            trailing: [
                              ValueListenableBuilder<TextEditingValue>(
                                valueListenable: controller,
                                builder: (context, value, _) =>
                                    value.text.isEmpty
                                    ? const SizedBox.shrink()
                                    : IconButton(
                                        tooltip: 'Clear search',
                                        onPressed: controller.clear,
                                        icon: const Icon(
                                          Icons.close_rounded,
                                          size: 18,
                                        ),
                                      ),
                              ),
                            ],
                            constraints: const BoxConstraints.tightFor(
                              height: 48,
                            ),
                            padding: const WidgetStatePropertyAll(
                              EdgeInsets.symmetric(horizontal: 16),
                            ),
                            backgroundColor: const WidgetStatePropertyAll(
                              LumaColors.surfaceRaised,
                            ),
                            overlayColor: const WidgetStatePropertyAll(
                              Colors.transparent,
                            ),
                            elevation: const WidgetStatePropertyAll(0),
                            side: const WidgetStatePropertyAll(BorderSide.none),
                            shape: const WidgetStatePropertyAll(
                              StadiumBorder(),
                            ),
                            textStyle: const WidgetStatePropertyAll(
                              TextStyle(color: LumaColors.ink, fontSize: 13),
                            ),
                            hintStyle: const WidgetStatePropertyAll(
                              TextStyle(color: LumaColors.muted, fontSize: 13),
                            ),
                          ),
                        ),
                      ),
                ),
              ),
            ] else
              const Spacer(),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              tooltip: 'Listen together',
              visualDensity: VisualDensity.compact,
              onPressed: () => unawaited(_openListenTogetherSheet()),
              icon: const Icon(Icons.headphones_rounded, size: 19),
            ),
            const SizedBox(width: 4),
            Semantics(
              button: true,
              label:
                  'Active listener: $_profileName. Open profiles and account.',
              child: Tooltip(
                message: 'Listening as $_profileName · Profiles and account',
                child: Material(
                  color: _accentColor(_profileAccent).withValues(alpha: .12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: InkWell(
                    onTap: _openAccountSettings,
                    borderRadius: BorderRadius.circular(24),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 5,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _profileAvatarWidget(
                            avatar: _profileAvatar.isEmpty
                                ? _googleAccount?.avatarUrl ?? ''
                                : _profileAvatar,
                            name: _profileName,
                            accent: _profileAccent,
                            radius: 13,
                          ),
                          const SizedBox(width: 6),
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: sizeClass.isCompact ? 96 : 128,
                            ),
                            child: Text(
                              _profileName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );

  Future<void> _refreshBrowse() async {
    await _refreshCloudLibrary();
    if (!mounted) return;
    setState(() {
      _artistRotation++;
      _updateBrowseRecentSelection(force: true);
    });
    await Future.wait([
      _loadPersonalizedRecommendations(force: true),
      _refreshCommunityPlaylistShelf(),
    ]);
  }

  Widget _homeView() => RefreshIndicator(
    onRefresh: _refreshBrowse,
    color: LumaColors.ink,
    backgroundColor: LumaColors.surface,
    child: CustomScrollView(
      key: const ValueKey('browse'),
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(child: _topBar()),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            18,
            16,
            18,
            _bottomScrollClearance(context),
          ),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Browse',
                          style: Theme.of(context).textTheme.displayMedium,
                        ),
                        const SizedBox(height: 5),
                        Text(
                          'A mix shaped by what you play.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: _toggleShufflePlay,
                    icon: const Icon(Icons.shuffle_rounded, size: 17),
                    label: Text(_shuffle ? 'Shuffle on' : 'Shuffle'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: LumaColors.ink,
                      side: const BorderSide(color: LumaColors.border),
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 11),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),
              if (_current != null) ...[
                _hero(_current!),
                const SizedBox(height: 28),
              ],
              _recentTracksSection(limit: 6, browse: true),
              const SizedBox(height: 28),
              _sectionTitle(
                'Suggested songs',
                subtitle: _baseUrl.isEmpty && _suggestedTracks.isNotEmpty
                    ? 'Offline picks from your downloads and this device'
                    : _tasteSeedTracks.isEmpty
                    ? 'A few popular picks to get started'
                    : 'Based on your listening, likes, and playlists',
              ),
              const SizedBox(height: 12),
              if (_loadingRecommendations && _suggestedTracks.isEmpty)
                const _LoadingCardRail()
              else
                _horizontalCards(
                  _suggestedTracks.take(12).toList(),
                  emptyMessage: 'Play or like tracks to shape your mix.',
                  emptyActionLabel: 'Play a mix',
                  onEmptyAction: _startSuggestedMix,
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: _loadingMoreDiscover
                      ? null
                      : () => _fetchMoreDiscover(),
                  icon: _loadingMoreDiscover
                      ? const SizedBox.square(
                          dimension: 15,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.add_rounded, size: 18),
                  label: Text(
                    _loadingMoreDiscover ? 'Loading songs…' : 'Load more songs',
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: LumaColors.ink,
                    backgroundColor: LumaColors.surface,
                    side: const BorderSide(color: LumaColors.border),
                    minimumSize: const Size(0, 42),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                ),
              ),
              const SizedBox(height: 28),
              Row(
                children: [
                  Expanded(
                    child: _sectionTitle(
                      'Artists in your rotation',
                      subtitle: 'Picked from the music you return to.',
                    ),
                  ),
                  IconButton(
                    tooltip: 'Refresh artist picks',
                    onPressed: () => setState(() => _artistRotation++),
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _artistRail(_artistPicks),
              const SizedBox(height: 28),
              if (_albumPicks.isNotEmpty) ...[
                _sectionTitle('Albums for you'),
                const SizedBox(height: 14),
                _horizontalCards(_albumPicks, useAlbumTitle: true),
              ],
              const SizedBox(height: 28),
              _communityPlaylistShelf(),
              const SizedBox(height: 30),
              _moodGenreSection(),
              if (_message.isNotEmpty && _message != 'Finding more music…')
                _messageBox(),
            ]),
          ),
        ),
      ],
    ),
  );

  List<Track> get _artistPicks {
    final seen = <String>{};
    final ranked =
        <Track>[
              ..._recent,
              ..._liked,
              ..._playlists.expand((playlist) => playlist.tracks),
              ..._suggestedTracks,
              ..._online,
            ]
            .where((track) {
              final artist = track.artist.trim();
              return artist.isNotEmpty && seen.add(_catalogKey(artist));
            })
            .toList(growable: false);
    if (ranked.length <= 4) return ranked;
    final familiar = ranked.take(3).toList(growable: false);
    final discovery = ranked.skip(3).toList(growable: false);
    final offset = _artistRotation % discovery.length;
    return [...familiar, ...discovery.skip(offset), ...discovery.take(offset)];
  }

  List<Track> get _albumPicks {
    final seen = <String>{};
    return [
          ..._recent,
          ..._liked,
          ..._playlists.expand((item) => item.tracks),
          ..._suggestedTracks,
          ..._online,
        ]
        .where((track) {
          final album = track.album.trim().toLowerCase();
          final albumId = track.albumId.trim();
          return track.id.length == 11 &&
              albumId.isNotEmpty &&
              album.isNotEmpty &&
              album != 'youtube music' &&
              seen.add(albumId);
        })
        .take(10)
        .toList();
  }

  void _openRecentLibrary() {
    setState(() {
      _libraryIndex = 1;
      _selectedPlaylistId = null;
      _clearLibraryTrackSearch();
      _libraryTrackSort = _LibraryTrackSort.collection;
    });
    _changeNav(2);
  }

  Widget _recentTracksSection({int limit = 10, bool browse = false}) {
    final tracks =
        (browse && _browseRecentShuffled ? _browseRecentTracks : _recent)
            .take(limit)
            .toList(growable: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: _sectionTitle(
                'Recently played',
                subtitle: browse && _browseRecentShuffled
                    ? 'Shuffled from your listening history'
                    : 'Your latest listening, newest first',
              ),
            ),
            if (_recent.isNotEmpty)
              TextButton(
                onPressed: _openRecentLibrary,
                child: Text('All history · ${_recent.length}'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (browse) ...[
          Row(
            children: [
              Expanded(
                child: SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: false, label: Text('Standard')),
                    ButtonSegment(value: true, label: Text('Compact')),
                  ],
                  selected: {_browseRecentCompact},
                  onSelectionChanged: (selection) {
                    if (selection.isEmpty) return;
                    unawaited(_setBrowseRecentCompactEnabled(selection.first));
                  },
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: _browseRecentShuffled
                    ? 'Show latest first'
                    : 'Shuffle recent picks',
                onPressed: () => setState(() {
                  _browseRecentShuffled = !_browseRecentShuffled;
                  if (_browseRecentShuffled) {
                    _updateBrowseRecentSelection(force: true);
                  }
                }),
                icon: Icon(
                  _browseRecentShuffled
                      ? Icons.sort_rounded
                      : Icons.shuffle_rounded,
                  size: 20,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
        ],
        if (tracks.isEmpty)
          _emptyMusicShelf('Songs you play will appear here.')
        else
          AnimatedSize(
            duration: LumaMotion.duration(context, LumaMotion.ui),
            curve: LumaMotion.enterCurve,
            alignment: Alignment.topCenter,
            child: Column(
              children: [
                for (var index = 0; index < tracks.length; index++)
                  browse && _browseRecentCompact
                      ? _compactRecentRow(tracks[index])
                      : _recentTrackRow(
                          tracks[index],
                          index: index,
                          isLast: index == tracks.length - 1,
                          showTimeline: true,
                        ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _compactRecentRow(Track track) => Column(
    children: [
      Material(
        color: _current?.id == track.id
            ? LumaColors.surfaceRaised
            : Colors.transparent,
        child: InkWell(
          onTap: () => unawaited(_play(track, _recent)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              child: Row(
                children: [
                  TrackCover(track: track, size: 40, radius: 4),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          track.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    _current?.id == track.id && _playback.isPlaying
                        ? Icons.graphic_eq_rounded
                        : Icons.play_arrow_rounded,
                    size: 19,
                    color: LumaColors.ink,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      const Padding(
        padding: EdgeInsets.only(left: 58),
        child: Divider(height: 1, thickness: .5),
      ),
    ],
  );
  String _recentTimeLabel(Track track) {
    final record = _listeningHistory
        .where(
          (item) => '${(item['track'] as Map?)?['videoId'] ?? ''}' == track.id,
        )
        .firstOrNull;
    final timestamp = (record?['lastPlayed'] as num?)?.toInt() ?? 0;
    if (timestamp <= 0) return 'Recently played';

    final playedAt = DateTime.fromMillisecondsSinceEpoch(timestamp);
    final now = DateTime.now();
    final elapsed = now.difference(playedAt);
    if (elapsed.isNegative) return 'Recently played';
    if (elapsed.inMinutes < 1) return 'Just now';
    if (elapsed.inHours < 1) return '${elapsed.inMinutes} min ago';

    final localizations = MaterialLocalizations.of(context);
    final time = localizations.formatTimeOfDay(
      TimeOfDay.fromDateTime(playedAt),
    );
    if (DateUtils.isSameDay(playedAt, now)) return 'Today · $time';
    if (DateUtils.isSameDay(playedAt, now.subtract(const Duration(days: 1)))) {
      return 'Yesterday · $time';
    }
    return '${localizations.formatShortDate(playedAt)} · $time';
  }

  Widget _recentTrackRow(
    Track track, {
    required int index,
    required bool isLast,
    bool showTimeline = true,
  }) => Material(
    color: Colors.transparent,
    child: InkWell(
      onTap: () => unawaited(_play(track, _recent)),
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: SizedBox(
          height: 68,
          child: Row(
            children: [
              if (showTimeline)
                SizedBox(
                  width: 18,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Positioned(
                        top: index == 0 ? 34 : 0,
                        bottom: isLast ? 34 : 0,
                        child: Container(width: 1, color: LumaColors.border),
                      ),
                      Container(
                        width: 7,
                        height: 7,
                        decoration: const BoxDecoration(
                          color: LumaColors.muted,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ),
                )
              else
                const SizedBox(width: 18),
              TrackCover(track: track, size: 44, radius: 4),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: LumaColors.ink,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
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
              const SizedBox(width: 8),
              SizedBox(
                width: 82,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      _recentTimeLabel(track),
                      maxLines: 2,
                      textAlign: TextAlign.end,
                      style: const TextStyle(
                        color: LumaColors.muted,
                        fontSize: 9,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Icon(
                      _current?.id == track.id && _playback.isPlaying
                          ? Icons.equalizer_rounded
                          : Icons.play_arrow_rounded,
                      color: LumaColors.ink,
                      size: 19,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _artistRail(List<Track> artists) => SizedBox(
    height: 158,
    child: artists.isEmpty
        ? const Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Artists will show up as you listen.',
              style: TextStyle(color: LumaColors.muted, fontSize: 13),
            ),
          )
        : ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: artists.length,
            separatorBuilder: (_, _) => const SizedBox(width: 14),
            itemBuilder: (context, index) {
              final track = artists[index];
              return SizedBox(
                width: 108,
                child: InkWell(
                  onTap: () => _openCatalogEntity(
                    SearchEntity(
                      type: 'artist',
                      id: '',
                      title: track.artist,
                      artist: '',
                      cover: track.cover,
                    ),
                    parentIndex: 0,
                  ),
                  borderRadius: BorderRadius.circular(6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: ClipOval(
                          child: TrackCover(track: track, size: 88, radius: 44),
                        ),
                      ),
                      const SizedBox(height: 9),
                      Text(
                        track.artist,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
  );

  Widget _moodGenreSection() {
    const moods = <String>[
      'Pop',
      'Latin',
      'R&B',
      'Electronic',
      'Indie',
      'Chill',
      'Workout',
      'Rock',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('Moods & genres'),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: moods.map((genre) {
            final selected = _activeChip == genre;
            return OutlinedButton(
              onPressed: () => _openGenre(genre),
              style: OutlinedButton.styleFrom(
                foregroundColor: selected ? LumaColors.ink : LumaColors.muted,
                backgroundColor: selected
                    ? LumaTokens.of(context).playbackAccent
                          .withValues(alpha: .14)
                    : LumaColors.surfaceRaised,
                side: BorderSide.none,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 11,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              child: Text(genre),
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _hero(Track track) => LayoutBuilder(
    builder: (context, constraints) {
      final narrow = constraints.maxWidth < 480;
      final coverSize = narrow ? 104.0 : 136.0;
      return Material(
        color: LumaColors.surfaceRaised,
        borderRadius: BorderRadius.circular(LumaRadii.card),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _openPlayer,
          child: Padding(
            padding: EdgeInsets.all(narrow ? 12 : 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Hero(
                      tag: 'cover-${track.id}',
                      child: TrackCover(
                        track: track,
                        size: coverSize,
                        radius: 6,
                      ),
                    ),
                    SizedBox(width: narrow ? 12 : 18),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Text(
                            'CONTINUE LISTENING',
                            style: TextStyle(
                              color: LumaColors.muted,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.1,
                            ),
                          ),
                          const SizedBox(height: 7),
                          Text(
                            track.title,
                            maxLines: narrow ? 3 : 4,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: narrow ? 17 : 21,
                              fontWeight: FontWeight.w800,
                              height: 1.12,
                              letterSpacing: -.4,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            track.artist,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              FilledButton.icon(
                                onPressed: _togglePlayback,
                                icon: Icon(
                                  _player.playing
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                  size: 18,
                                ),
                                label: Text(_player.playing ? 'Pause' : 'Play'),
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size(0, 44),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(
                                      LumaRadii.control,
                                    ),
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: _isLiked(track)
                                    ? 'Remove from liked songs'
                                    : 'Like song',
                                onPressed: () => _toggleLike(track),
                                icon: Icon(
                                  _isLiked(track)
                                      ? Icons.favorite_rounded
                                      : Icons.favorite_border_rounded,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                StreamBuilder<Duration>(
                  stream: _playback.positionStream,
                  builder: (context, snapshot) {
                    final duration =
                        _playback.activeDuration?.inMilliseconds ??
                        (track.durationSeconds * 1000);
                    final position = snapshot.data?.inMilliseconds ?? 0;
                    final progress = duration <= 0
                        ? 0.0
                        : (position / duration).clamp(0.0, 1.0);
                    return LinearProgressIndicator(
                      value: progress,
                      minHeight: 3,
                      color: LumaTokens.of(context).playbackAccent,
                      backgroundColor: LumaColors.border,
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
  Widget _horizontalCards(
    List<Track> tracks, {
    bool useAlbumTitle = false,
    String emptyMessage = 'Play something and it will show up here.',
    String? emptyActionLabel,
    VoidCallback? onEmptyAction,
  }) => AnimatedSize(
    duration: LumaMotion.duration(context, LumaMotion.ui),
    curve: LumaMotion.enterCurve,
    alignment: Alignment.topCenter,
    child: tracks.isEmpty
        ? _emptyMusicShelf(
            emptyMessage,
            actionLabel: emptyActionLabel,
            onAction: onEmptyAction,
          )
        : SizedBox(
            height: 232,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: tracks.length,
              separatorBuilder: (_, _) => const SizedBox(width: 13),
              itemBuilder: (_, index) {
                final track = tracks[index];
                return _StaggerReveal(
                  index: index,
                  child: SizedBox(
                    width: 148,
                    child: _PressScale(
                      onTap: useAlbumTitle
                          ? () => _openAlbumFromTrack(track)
                          : () => _play(track, tracks),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TrackCover(track: track, size: 144, radius: 6),
                          const SizedBox(height: 10),
                          Text(
                            useAlbumTitle && _albumLabel(track) != track.title
                                ? _albumLabel(track)
                                : track.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            track.artist,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
  );

  Widget _emptyMusicShelf(
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
  }) => Card(
    color: LumaColors.surface,
    clipBehavior: Clip.antiAlias,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: LumaColors.surfaceRaised,
              borderRadius: BorderRadius.circular(LumaRadii.control),
            ),
            child: const Icon(
              Icons.graphic_eq_rounded,
              color: LumaColors.muted,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: LumaColors.muted,
                fontSize: 12,
                height: 1.25,
              ),
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(width: 8),
            TextButton(onPressed: onAction, child: Text(actionLabel)),
          ],
        ],
      ),
    ),
  );

  Widget _albumsView() {
    final query = _search.text.trim();
    final isSearch = query.isNotEmpty;
    final albums = _albumPicks;
    return CustomScrollView(
      key: const ValueKey('albums'),
      slivers: [
        SliverToBoxAdapter(child: _topBar()),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 0),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              Text('Albums', style: Theme.of(context).textTheme.displayMedium),
              const SizedBox(height: 6),
              Text(
                isSearch
                    ? 'Records matching “$query”.'
                    : 'A shelf of records from your listening.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 18),
              _catalogTabs(),
              const SizedBox(height: 20),
            ]),
          ),
        ),
        if (isSearch && _loading && _searchAlbums.isEmpty)
          const SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: 18),
            sliver: SliverToBoxAdapter(child: _LoadingRows()),
          )
        else if (isSearch && _searchAlbums.isEmpty)
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            sliver: SliverToBoxAdapter(
              child: _catalogEmptyState('No albums match “$query”.'),
            ),
          )
        else if (isSearch)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              18,
              0,
              18,
              _bottomScrollClearance(context),
            ),
            sliver: SliverList.builder(
              itemCount: _searchAlbums.length,
              itemBuilder: (context, index) =>
                  _catalogEntityTile(_searchAlbums[index]),
            ),
          )
        else if (albums.isEmpty)
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            sliver: SliverToBoxAdapter(
              child: _catalogEmptyState(
                'Albums will appear as you listen or like songs.',
              ),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              18,
              0,
              18,
              _bottomScrollClearance(context),
            ),
            sliver: SliverGrid.builder(
              itemCount: albums.length,
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 220,
                mainAxisExtent: 268,
                crossAxisSpacing: 14,
                mainAxisSpacing: 16,
              ),
              itemBuilder: (context, index) => _albumGridCard(albums[index]),
            ),
          ),
      ],
    );
  }

  Widget _artistsView() {
    final query = _search.text.trim();
    final isSearch = query.isNotEmpty;
    final artists = _artistPicks;
    return CustomScrollView(
      key: const ValueKey('artists'),
      slivers: [
        SliverToBoxAdapter(child: _topBar()),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 0),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              Text('Artists', style: Theme.of(context).textTheme.displayMedium),
              const SizedBox(height: 6),
              Text(
                isSearch
                    ? 'Artists matching “$query”.'
                    : 'People behind the music you return to.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 18),
              _catalogTabs(),
              const SizedBox(height: 20),
            ]),
          ),
        ),
        if (isSearch && _loading && _searchArtists.isEmpty)
          const SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: 18),
            sliver: SliverToBoxAdapter(child: _LoadingRows()),
          )
        else if (isSearch && _searchArtists.isEmpty)
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            sliver: SliverToBoxAdapter(
              child: _catalogEmptyState('No artists match “$query”.'),
            ),
          )
        else if (isSearch)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              18,
              0,
              18,
              _bottomScrollClearance(context),
            ),
            sliver: SliverList.builder(
              itemCount: _searchArtists.length,
              itemBuilder: (context, index) =>
                  _catalogEntityTile(_searchArtists[index]),
            ),
          )
        else if (artists.isEmpty)
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            sliver: SliverToBoxAdapter(
              child: _catalogEmptyState(
                'Artists will appear here as your listening history grows.',
              ),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              18,
              0,
              18,
              _bottomScrollClearance(context),
            ),
            sliver: SliverGrid.builder(
              itemCount: artists.length,
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 196,
                mainAxisExtent: 224,
                crossAxisSpacing: 12,
                mainAxisSpacing: 14,
              ),
              itemBuilder: (context, index) => _artistGridCard(artists[index]),
            ),
          ),
      ],
    );
  }

  Widget _catalogEmptyState(String message) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 34),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(message, style: const TextStyle(color: LumaColors.muted)),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => setState(() => _navIndex = 1),
          icon: const Icon(Icons.search_rounded),
          label: const Text('Search the catalog'),
        ),
      ],
    ),
  );

  Widget _albumGridCard(Track track) => Card(
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: () => _openAlbumFromTrack(track),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) => Center(
                  child: TrackCover(
                    track: track,
                    size: min(constraints.maxWidth, constraints.maxHeight),
                    radius: LumaRadii.control,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              _albumLabel(track),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              track.artist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    ),
  );

  Widget _artistGridCard(Track track) => Card(
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: () => _openCatalogEntity(
        SearchEntity(
          type: 'artist',
          id: '',
          title: track.artist,
          artist: '',
          cover: track.cover,
        ),
        parentIndex: _navIndex,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: ClipOval(
                  child: TrackCover(track: track, size: 124, radius: 62),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              track.artist,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text('Artist', style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    ),
  );

  Widget _catalogDetailView() {
    final album = _albumDetails;
    final artist = _artistDetails;
    final entity = _catalogEntity;
    final title =
        album?.title ?? artist?.name ?? entity?.title ?? 'Catalog details';
    if (!_catalogLoading && _catalogError == null) {
      if (album != null) return _albumDetailView(album);
      if (artist != null) return _artistDetailView(artist);
    }
    return CustomScrollView(
      key: ValueKey(
        'catalog-detail-${entity?.type}-${entity?.id}-${entity?.title}',
      ),
      slivers: [
        SliverToBoxAdapter(child: _topBar()),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            18,
            8,
            18,
            _bottomScrollClearance(context),
          ),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _closeCatalogDetails,
                  icon: const Icon(Icons.arrow_back_rounded, size: 18),
                  label: const Text('Back'),
                ),
              ),
              if (_catalogLoading) ...[
                const SizedBox(height: 44),
                const Center(child: CircularProgressIndicator(strokeWidth: 2)),
                const SizedBox(height: 16),
                const Center(
                  child: Text(
                    'Loading catalog details…',
                    style: TextStyle(color: LumaColors.muted),
                  ),
                ),
              ] else if (_catalogError != null) ...[
                const SizedBox(height: 32),
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _catalogError!,
                  style: const TextStyle(color: LumaColors.muted),
                ),
                const SizedBox(height: 16),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: entity == null
                        ? null
                        : () => _openCatalogEntity(
                            entity,
                            parentIndex: _catalogParentIndex,
                          ),
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Try again'),
                  ),
                ),
              ] else if (album != null) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    TrackCover(
                      track: Track(
                        id: album.id,
                        title: album.title,
                        artist: album.artist,
                        album: album.title,
                        albumId: album.id,
                        cover: album.cover,
                        source: 'catalog',
                        uri: '',
                        durationSeconds: 0,
                      ),
                      size: 136,
                      radius: 6,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'ALBUM',
                            style: TextStyle(
                              color: LumaColors.muted,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.3,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            album.title,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 25,
                              height: 1.05,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -.7,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            [album.artist, album.year]
                                .where((part) => part.trim().isNotEmpty)
                                .join(' · '),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: LumaColors.muted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: album.tracks.isEmpty
                        ? null
                        : () => _play(album.tracks.first, album.tracks),
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: Text(
                      album.tracks.isEmpty
                          ? 'No playable tracks'
                          : 'Play album',
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                _sectionTitle(
                  'Tracks',
                  subtitle: _songCount(album.tracks.length),
                ),
                const SizedBox(height: 10),
                if (album.tracks.isEmpty)
                  const Text(
                    'No playable tracks are available for this album.',
                    style: TextStyle(color: LumaColors.muted),
                  )
                else
                  ..._animatedTrackTiles(album.tracks),
              ] else if (artist != null) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    ClipOval(
                      child: TrackCover(
                        track: Track(
                          id: artist.id,
                          title: artist.name,
                          artist: artist.name,
                          album: '',
                          cover: artist.cover,
                          source: 'catalog',
                          uri: '',
                          durationSeconds: 0,
                        ),
                        size: 112,
                        radius: 56,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'ARTIST',
                            style: TextStyle(
                              color: LumaColors.muted,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.3,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            artist.name,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 27,
                              height: 1.05,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -.7,
                            ),
                          ),
                          if (artist.subscribers.isNotEmpty) ...[
                            const SizedBox(height: 5),
                            Text(
                              '${artist.subscribers} YouTube Music subscribers',
                              style: const TextStyle(
                                color: LumaColors.muted,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                if (artist.topTracks.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: () =>
                          _play(artist.topTracks.first, artist.topTracks),
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: const Text('Play top songs'),
                    ),
                  ),
                  const SizedBox(height: 18),
                  _sectionTitle('Popular songs'),
                  const SizedBox(height: 10),
                  ..._animatedTrackTiles(artist.topTracks),
                ],
                if (artist.collaborations.isNotEmpty) ...[
                  const SizedBox(height: 22),
                  _sectionTitle('Collaborations'),
                  const SizedBox(height: 10),
                  ..._animatedTrackTiles(artist.collaborations),
                ],
                if (artist.albums.isNotEmpty) ...[
                  const SizedBox(height: 22),
                  _sectionTitle('Albums'),
                  const SizedBox(height: 10),
                  for (final item in artist.albums) _catalogEntityTile(item),
                ],
                if (artist.singles.isNotEmpty) ...[
                  const SizedBox(height: 22),
                  _sectionTitle('Singles & EPs'),
                  const SizedBox(height: 10),
                  for (final item in artist.singles) _catalogEntityTile(item),
                ],
                if (artist.albums.isEmpty &&
                    artist.singles.isEmpty &&
                    artist.topTracks.isEmpty &&
                    artist.collaborations.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 20),
                    child: Text(
                      'No catalog items are available for this artist yet.',
                      style: TextStyle(color: LumaColors.muted),
                    ),
                  ),
              ],
            ]),
          ),
        ),
      ],
    );
  }

  Future<Color?> _catalogArtworkAccent(String cover) {
    final key = cover.trim();
    return _catalogColorRequests.putIfAbsent(key, () async {
      final provider = _imageProvider(key);
      if (provider == null) return null;
      try {
        return await extractArtworkAccent(provider);
      } catch (_) {
        return null;
      }
    });
  }

  String _savedAlbumMarker(AlbumDetails album) =>
      'luma:saved-album:${album.id}';

  Playlist? _savedAlbumPlaylist(AlbumDetails album) => _playlists
      .where((playlist) => playlist.id == _savedAlbumMarker(album))
      .firstOrNull;

  Future<void> _saveAlbumToLibrary(AlbumDetails album) async {
    if (album.tracks.isEmpty) {
      setState(() => _message = 'There are no playable songs to save.');
      return;
    }
    if (_savedAlbumPlaylist(album) != null) {
      _libraryIndex = 4;
      _selectedPlaylistId = null;
      _changeNav(2);
      return;
    }
    final playlist = Playlist(
      id: _savedAlbumMarker(album),
      name: album.title.trim().isEmpty ? 'Saved album' : album.title,
      description: 'Saved album from the catalog',
      coverUrl: album.cover,
      tracks: List<Track>.unmodifiable(album.tracks),
      createdAt: DateTime.now(),
    );
    setState(() {
      _playlists = [..._playlists, playlist];
      _message = '${album.title} was saved to Your playlists.';
    });
    await _saveLibrary();
  }

  Widget _albumDetailView(AlbumDetails album) {
    final trackIds = album.tracks.map((track) => track.id).toSet();
    final offlineIds = _offline.map((track) => track.id).toSet();
    final offlineCount = trackIds.intersection(offlineIds).length;
    final allOffline = trackIds.isNotEmpty && offlineCount == trackIds.length;
    final saved = _savedAlbumPlaylist(album) != null;
    final downloadProgress = ref.watch(offlineDownloadQueueProvider);
    final isThisAlbumDownloading =
        downloadProgress?.isRunning == true &&
        downloadProgress?.label == album.title;
    final anotherBatchRunning =
        downloadProgress?.isRunning == true && !isThisAlbumDownloading;
    final image = _imageProvider(album.cover);

    return FutureBuilder<Color?>(
      future: _catalogArtworkAccent(album.cover),
      builder: (context, snapshot) {
        final accent = widget.artworkAccent.value;
        final secondary = accent;
        return CustomScrollView(
          key: ValueKey('album-${album.id}'),
          slivers: [
            SliverAppBar.large(
              pinned: true,
              expandedHeight: 300,
              automaticallyImplyLeading: false,
              leading: IconButton(
                tooltip: 'Back',
                onPressed: _closeCatalogDetails,
                icon: const Icon(Icons.arrow_back_rounded),
              ),
              title: Text(
                album.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              backgroundColor: LumaColors.surface,
              surfaceTintColor: LumaColors.surface,
              flexibleSpace: FlexibleSpaceBar(
                background: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (image != null)
                      Image(
                        image: ResizeImage.resizeIfNeeded(900, 900, image),
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => ColoredBox(
                          color: LumaColors.surfaceRaised,
                          child: Icon(
                            Icons.album_rounded,
                            size: 72,
                            color: accent.withValues(alpha: .68),
                          ),
                        ),
                      )
                    else
                      ColoredBox(
                        color: LumaColors.surfaceRaised,
                        child: Icon(
                          Icons.album_rounded,
                          size: 72,
                          color: accent.withValues(alpha: .68),
                        ),
                      ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: const Alignment(0, -.25),
                          radius: .82,
                          colors: [
                            accent.withValues(alpha: .24),
                            secondary.withValues(alpha: .08),
                            Colors.transparent,
                          ],
                          stops: const [0, .42, 1],
                        ),
                      ),
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            secondary.withValues(alpha: .12),
                            accent.withValues(alpha: .42),
                            LumaColors.background.withValues(alpha: .96),
                          ],
                          stops: const [0, .56, 1],
                        ),
                      ),
                    ),
                    Positioned(
                      left: 20,
                      bottom: 76,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: LumaColors.background.withValues(alpha: .58),
                          borderRadius: BorderRadius.circular(
                            LumaRadii.control,
                          ),
                        ),
                        child: Text(
                          'ALBUM · ${album.year.isEmpty ? 'LUMA CATALOG' : album.year}',
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(color: LumaColors.ink),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 180),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 820),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            album.title,
                            style: Theme.of(context).textTheme.headlineSmall,
                          ),
                          const SizedBox(height: 5),
                          Text(
                            [
                                  album.artist,
                                  if (album.year.trim().isNotEmpty) album.year,
                                  _songCount(album.tracks.length),
                                ]
                                .where((part) => part.trim().isNotEmpty)
                                .join(' · '),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 18),
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final play = FilledButton.icon(
                                onPressed: album.tracks.isEmpty
                                    ? null
                                    : () => _play(
                                        album.tracks.first,
                                        album.tracks,
                                      ),
                                icon: const Icon(Icons.play_arrow_rounded),
                                label: const Text('Play'),
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size.fromHeight(50),
                                ),
                              );
                              final shuffle = OutlinedButton.icon(
                                onPressed: album.tracks.isEmpty
                                    ? null
                                    : () {
                                        final tracks = List<Track>.of(
                                          album.tracks,
                                        )..shuffle(_random);
                                        _play(tracks.first, tracks);
                                      },
                                icon: const Icon(Icons.shuffle_rounded),
                                label: const Text('Shuffle'),
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size.fromHeight(50),
                                ),
                              );
                              final columns = constraints.maxWidth < 420
                                  ? <Widget>[
                                      Expanded(child: play),
                                      const SizedBox(width: 8),
                                      Expanded(child: shuffle),
                                    ]
                                  : <Widget>[
                                      SizedBox(width: 190, child: play),
                                      const SizedBox(width: 8),
                                      SizedBox(width: 190, child: shuffle),
                                    ];
                              return Column(
                                children: [
                                  Row(children: columns),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: FilledButton.tonalIcon(
                                          onPressed: album.tracks.isEmpty
                                              ? null
                                              : saved
                                              ? () {
                                                  _libraryIndex = 4;
                                                  _selectedPlaylistId = null;
                                                  _changeNav(2);
                                                }
                                              : () =>
                                                    _saveAlbumToLibrary(album),
                                          icon: Icon(
                                            saved
                                                ? Icons.bookmark_added_rounded
                                                : Icons.bookmark_add_outlined,
                                          ),
                                          label: Text(saved ? 'Saved' : 'Save'),
                                          style: FilledButton.styleFrom(
                                            minimumSize: const Size.fromHeight(
                                              48,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: OutlinedButton.icon(
                                          onPressed:
                                              album.tracks.isEmpty ||
                                                  allOffline ||
                                                  anotherBatchRunning
                                              ? null
                                              : () => _saveCollectionOffline(
                                                  album.tracks,
                                                  album.title,
                                                ),
                                          icon: isThisAlbumDownloading
                                              ? const SizedBox.square(
                                                  dimension: 16,
                                                  child:
                                                      CircularProgressIndicator(
                                                        strokeWidth: 2,
                                                      ),
                                                )
                                              : Icon(
                                                  allOffline
                                                      ? Icons
                                                            .download_done_rounded
                                                      : Icons
                                                            .download_for_offline_outlined,
                                                ),
                                          label: Text(
                                            allOffline
                                                ? 'Offline'
                                                : isThisAlbumDownloading
                                                ? '${downloadProgress!.completed}/${downloadProgress.total}'
                                                : anotherBatchRunning
                                                ? 'Busy'
                                                : 'Download All',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          style: OutlinedButton.styleFrom(
                                            minimumSize: const Size.fromHeight(
                                              48,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              );
                            },
                          ),
                          if (allOffline || offlineCount > 0) ...[
                            const SizedBox(height: 12),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: .10),
                                borderRadius: BorderRadius.circular(
                                  LumaRadii.card,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    allOffline
                                        ? Icons.offline_pin_rounded
                                        : Icons.download_for_offline_rounded,
                                    color: accent,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      allOffline
                                          ? 'Every song in this album is ready offline.'
                                          : '$offlineCount of ${album.tracks.length} songs are ready offline.',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(color: LumaColors.ink),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 24),
                          _sectionTitle(
                            'Tracks',
                            subtitle: _songCount(album.tracks.length),
                          ),
                          const SizedBox(height: 8),
                          if (album.tracks.isEmpty)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 24),
                              child: Text(
                                'No playable tracks are available for this album.',
                                style: TextStyle(color: LumaColors.muted),
                              ),
                            )
                          else
                            ..._animatedTrackTiles(album.tracks),
                        ],
                      ),
                    ),
                  ),
                ]),
              ),
            ),
          ],
        );
      },
    );
  }

  List<Track> _artistMixTracks(ArtistDetails artist) {
    final seen = <String>{};
    return [...artist.topTracks, ...artist.collaborations]
        .where((track) => track.id.isNotEmpty && seen.add(track.id))
        .toList(growable: false);
  }

  Widget _artistDetailView(ArtistDetails artist) {
    final accent = widget.artworkAccent.value;
    final mix = _artistMixTracks(artist);
    final following = _followedArtistKeys.contains(_artistFollowKey(artist));
    final image = _imageProvider(artist.cover);
    return CustomScrollView(
      key: ValueKey('artist-${artist.id}-${artist.name}'),
      slivers: [
        SliverAppBar.large(
          pinned: true,
          expandedHeight: 240,
          automaticallyImplyLeading: false,
          leading: IconButton(
            tooltip: 'Back',
            onPressed: _closeCatalogDetails,
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          title: Text(
            artist.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          backgroundColor: LumaColors.surface,
          surfaceTintColor: LumaColors.surface,
          flexibleSpace: FlexibleSpaceBar(
            background: Stack(
              fit: StackFit.expand,
              children: [
                if (image != null)
                  Image(
                    image: ResizeImage.resizeIfNeeded(640, 640, image),
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) =>
                        const ColoredBox(color: LumaColors.surfaceRaised),
                  )
                else
                  const ColoredBox(color: LumaColors.surfaceRaised),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(0, -.35),
                      radius: .85,
                      colors: [
                        accent.withValues(alpha: .24),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        accent.withValues(alpha: .1),
                        LumaColors.background.withValues(alpha: .96),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 180),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 820),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: accent.withValues(alpha: .52),
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: accent.withValues(alpha: .14),
                                  blurRadius: LumaEffects.djGlowBlur,
                                ),
                              ],
                            ),
                            child: ClipOval(
                              child: TrackCover(
                                track: Track(
                                  id: artist.id,
                                  title: artist.name,
                                  artist: artist.name,
                                  album: '',
                                  cover: artist.cover,
                                  source: 'catalog',
                                  uri: '',
                                  durationSeconds: 0,
                                ),
                                size: 90,
                                radius: 45,
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  artist.name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context)
                                      .textTheme
                                      .headlineSmall,
                                ),
                                if (artist.subscribers.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    '${artist.subscribers} YouTube Music subscribers',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        artist.bio.trim().isEmpty
                            ? 'No artist bio is available from the catalog.'
                            : artist.bio.trim(),
                        maxLines: 5,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium
                            ?.copyWith(color: LumaColors.muted),
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            onPressed: mix.isEmpty
                                ? null
                                : () => _play(mix.first, mix),
                            icon: const Icon(Icons.play_arrow_rounded),
                            label: const Text('Play mix'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => _toggleFollowArtist(artist),
                            icon: Icon(
                              following
                                  ? Icons.check_rounded
                                  : Icons.person_add_alt_1_rounded,
                            ),
                            label: Text(
                              following ? 'Following · this device' : 'Follow',
                            ),
                          ),
                        ],
                      ),
                      if (artist.topTracks.isNotEmpty) ...[
                        const SizedBox(height: 24),
                        _sectionTitle('Popular', subtitle: 'Top tracks'),
                        const SizedBox(height: 8),
                        for (
                          var index = 0;
                          index < artist.topTracks.length;
                          index++
                        )
                          _rankedArtistTrackTile(
                            artist.topTracks[index],
                            index + 1,
                            mix,
                          ),
                      ],
                      if (artist.albums.isNotEmpty) ...[
                        const SizedBox(height: 26),
                        _sectionTitle('Albums'),
                        const SizedBox(height: 8),
                        for (final item in artist.albums)
                          _catalogEntityTile(item),
                      ],
                      if (artist.singles.isNotEmpty) ...[
                        const SizedBox(height: 24),
                        _sectionTitle('Singles & EPs'),
                        const SizedBox(height: 8),
                        for (final item in artist.singles)
                          _catalogEntityTile(item),
                      ],
                      if (artist.collaborations.isNotEmpty) ...[
                        const SizedBox(height: 24),
                        _sectionTitle('Collaborations'),
                        const SizedBox(height: 8),
                        ..._animatedTrackTiles(artist.collaborations),
                      ],
                      if (artist.topTracks.isEmpty &&
                          artist.albums.isEmpty &&
                          artist.singles.isEmpty &&
                          artist.collaborations.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 24),
                          child: Text(
                            'No catalog items are available for this artist yet.',
                            style: TextStyle(color: LumaColors.muted),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ]),
          ),
        ),
      ],
    );
  }

  Widget _rankedArtistTrackTile(Track track, int rank, List<Track> mix) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 2),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(LumaRadii.control),
          child: InkWell(
            borderRadius: BorderRadius.circular(LumaRadii.control),
            onTap: () => _play(track, mix),
            child: SizedBox(
              height: 64,
              child: Row(
                children: [
                  SizedBox(
                    width: 32,
                    child: Text(
                      rank.toString(),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: LumaColors.muted,
                        fontFeatures: LumaTypography.tabularFigures,
                      ),
                    ),
                  ),
                  TrackCover(track: track, size: 46, radius: LumaRadii.control),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                        const SizedBox(height: 3),
                        Text(
                          track.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    _current?.id == track.id && _playback.isPlaying
                        ? Icons.graphic_eq_rounded
                        : Icons.play_arrow_rounded,
                    color: _current?.id == track.id
                        ? LumaTokens.of(context).playbackAccent
                        : LumaColors.muted,
                  ),
                  const SizedBox(width: 10),
                ],
              ),
            ),
          ),
        ),
      );

  Widget _catalogEntityTile(SearchEntity entity) {
    final isArtist = entity.type == 'artist';
    final detail = isArtist
        ? entity.subtitle
        : [
            entity.artist,
            if (entity.year.isNotEmpty) entity.year,
          ].where((part) => part.trim().isNotEmpty).join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: LumaColors.surface,
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          onTap: () => _openCatalogEntity(entity),
          borderRadius: BorderRadius.circular(6),
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: LumaColors.surfaceRaised,
              borderRadius: BorderRadius.circular(LumaRadii.control),
            ),
            child: Row(
              children: [
                _SearchEntityCover(entity: entity, circular: isArtist),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            isArtist
                                ? Icons.person_outline_rounded
                                : Icons.album_outlined,
                            color: LumaColors.muted,
                            size: 13,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            isArtist ? 'ARTIST' : 'ALBUM',
                            style: const TextStyle(
                              color: LumaColors.muted,
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        entity.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: LumaColors.ink,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (detail.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          detail,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: LumaColors.muted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: LumaColors.muted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _exploreView() => CustomScrollView(
    key: const ValueKey('songs'),
    controller: _exploreScrollController,
    slivers: [
      SliverToBoxAdapter(child: _topBar()),
      SliverPadding(
        padding: EdgeInsets.fromLTRB(
          18,
          14,
          18,
          _bottomScrollClearance(context),
        ),
        sliver: SliverList(
          delegate: SliverChildListDelegate([
            Text(
              _activeGenre ??
                  (_search.text.trim().isEmpty ? 'Discover' : 'Search results'),
              style: Theme.of(context).textTheme.displayMedium,
            ),
            const SizedBox(height: 8),
            Text(
              _activeGenre != null
                  ? 'A genre-led mix, extended with artists and sounds connected to it.'
                  : _search.text.trim().isEmpty
                  ? 'Search songs, albums, and artists—or browse by mood.'
                  : 'Songs, albums, and artists matching “${_search.text.trim()}”.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (_activeGenre == null) ...[
              const SizedBox(height: 14),
              _catalogTabs(),
            ],
            const SizedBox(height: 22),
            if (_activeGenre != null) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => setState(() {
                    _activeGenre = null;
                    _activeGenreParams = null;
                    _genreTracks = const [];
                    _genrePage = 0;
                    _genreCanLoadMore = true;
                    _message = '';
                  }),
                  icon: const Icon(Icons.arrow_back_rounded, size: 17),
                  label: const Text('All songs and genres'),
                ),
              ),
              if (_genreLoading && _genreTracks.isEmpty)
                const _LoadingRows()
              else if (_genreTracks.isEmpty)
                _emptyLibrary(
                  message: _message.isEmpty
                      ? 'No tracks are available in this mix yet.'
                      : _message,
                )
              else ...[
                _sectionTitle(
                  'Popular in $_activeGenre',
                  subtitle: _activeGenreParams == null
                      ? 'Songs matching this style.'
                      : 'A curated genre station, followed by related discoveries.',
                ),
                const SizedBox(height: 8),
                ..._animatedTrackTiles(_genreTracks),
                const SizedBox(height: 10),
                if (_loadingMoreDiscover)
                  const _GenreLoadingFooter()
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () =>
                            _fetchMoreGenreDiscover(maxAppends: 12),
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: Text(
                          _genreCanLoadMore
                              ? 'More like $_activeGenre'
                              : 'Another $_activeGenre mix',
                        ),
                      ),
                      IconButton.outlined(
                        tooltip: 'Show another $_activeGenre mix',
                        onPressed: () => _fetchMoreGenreDiscover(
                          maxAppends: 12,
                          replaceVisible: true,
                        ),
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                      ),
                    ],
                  ),
              ],
            ] else if (_search.text.trim().isEmpty) ...[
              _sectionTitle('Moods & genres'),
              const SizedBox(height: 14),
              _genreGrid(),
              const SizedBox(height: 24),
              _sectionTitle('Suggested songs'),
              const SizedBox(height: 12),
              _horizontalCards(
                _suggestedTracks.take(12).toList(),
                emptyMessage: 'Play or like tracks to shape your mix.',
                emptyActionLabel: 'Play a mix',
                onEmptyAction: _startSuggestedMix,
              ),
              if (_recent.isNotEmpty) ...[
                const SizedBox(height: 24),
                _recentTracksSection(),
              ],
              if (_artistPicks.isNotEmpty) ...[
                const SizedBox(height: 24),
                _sectionTitle('Artists in your rotation'),
                const SizedBox(height: 12),
                _artistRail(_artistPicks),
              ],
              if (_albumPicks.isNotEmpty) ...[
                const SizedBox(height: 24),
                _sectionTitle('Albums for you'),
                const SizedBox(height: 12),
                _horizontalCards(_albumPicks, useAlbumTitle: true),
              ],
            ] else if (_loading && _online.isEmpty)
              const _LoadingRows()
            else if (_online.isEmpty &&
                _searchAlbums.isEmpty &&
                _searchArtists.isEmpty)
              _emptyLibrary(
                message: 'Try another spelling or search for an artist.',
              )
            else ...[
              if (_searchArtists.isNotEmpty) ...[
                const SizedBox(height: 4),
                _sectionTitle('Artists'),
                const SizedBox(height: 6),
                for (final artist in _searchArtists) _catalogEntityTile(artist),
              ],
              if (_searchAlbums.isNotEmpty) ...[
                const SizedBox(height: 18),
                _sectionTitle('Albums'),
                const SizedBox(height: 6),
                for (final album in _searchAlbums) _catalogEntityTile(album),
              ],
              if (_online.isNotEmpty) ...[
                const SizedBox(height: 18),
                _sectionTitle('Songs', subtitle: _songCount(_online.length)),
                const SizedBox(height: 8),
                ..._animatedTrackTiles(_online),
              ],
              if (_current != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _loadingMoreDiscover
                        ? null
                        : () => _fetchMoreDiscover(),
                    icon: const Icon(Icons.auto_awesome_outlined, size: 17),
                    label: Text(
                      _loadingMoreDiscover
                          ? 'Finding related songs…'
                          : 'Find related songs',
                    ),
                    style: TextButton.styleFrom(
                      foregroundColor: LumaColors.ink,
                    ),
                  ),
                ),
            ],
            if (_message.isNotEmpty && _message != 'Finding more music…')
              _messageBox(),
          ]),
        ),
      ),
    ],
  );

  Widget _catalogTabs() => SizedBox(
    width: double.infinity,
    child: SegmentedButton<int>(
      segments: const [
        ButtonSegment<int>(value: 1, label: Text('Songs')),
        ButtonSegment<int>(value: 4, label: Text('Albums')),
        ButtonSegment<int>(value: 5, label: Text('Artists')),
      ],
      selected: {_navIndex},
      showSelectedIcon: false,
      onSelectionChanged: (selection) {
        if (selection.isNotEmpty) _changeNav(selection.first);
      },
    ),
  );

  Widget _genreGrid() {
    const genres = <({String name, String detail, IconData icon})>[
      (
        name: 'Pop',
        detail: 'Hooks, charts & new releases',
        icon: Icons.equalizer_rounded,
      ),
      (
        name: 'Latin',
        detail: 'Reggaeton, salsa & Latin pop',
        icon: Icons.graphic_eq_rounded,
      ),
      (
        name: 'R&B',
        detail: 'Soulful vocals & smooth beats',
        icon: Icons.multitrack_audio_rounded,
      ),
      (
        name: 'Electronic',
        detail: 'Dancefloor & electronic',
        icon: Icons.album_outlined,
      ),
      (
        name: 'Indie',
        detail: 'Independent sounds',
        icon: Icons.headphones_rounded,
      ),
      (
        name: 'Urban',
        detail: 'Rap, trap & urbano',
        icon: Icons.mic_none_rounded,
      ),
      (
        name: 'Chill',
        detail: 'Low-key listening',
        icon: Icons.nightlight_outlined,
      ),
      (name: 'Workout', detail: 'High-energy tracks', icon: Icons.bolt_rounded),
    ];
    final artworkTracks = <Track>[
      ?_current,
      ..._suggestedTracks,
      ..._browseRecentTracks,
      ..._recent,
      ..._liked,
      ..._offline,
      ..._online,
    ].where((track) => track.cover.isNotEmpty).toList(growable: false);
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 840
            ? 4
            : constraints.maxWidth >= 600
            ? 3
            : 2;
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            childAspectRatio: constraints.maxWidth < 380 ? 1.9 : 2.2,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
          ),
          itemCount: genres.length,
          itemBuilder: (_, index) => Semantics(
            button: true,
            label:
                '${genres[index].name}. ${genres[index].detail}. Explore tracks.',
            child: Card(
              margin: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              color: LumaColors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(LumaRadii.control),
              ),
              child: InkWell(
                onTap: () => _openGenre(genres[index].name),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 9, 9, 9),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              genres[index].name,
                              maxLines: 1,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 3),
                            Text(
                              genres[index].detail,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 7),
                      _genreArtwork(index, artworkTracks, genres[index].icon),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _genreArtwork(int index, List<Track> tracks, IconData fallbackIcon) {
    if (tracks.isEmpty) {
      return SizedBox.square(
        dimension: 54,
        child: Icon(fallbackIcon, color: LumaColors.muted, size: 25),
      );
    }
    final frontTrack = tracks[index % tracks.length];
    final backTrack = tracks.length > 1
        ? tracks[(index * 3 + 1) % tracks.length]
        : null;
    return SizedBox(
      width: 58,
      height: 58,
      child: Stack(
        alignment: Alignment.centerRight,
        children: [
          if (backTrack != null && backTrack.id != frontTrack.id)
            Align(
              alignment: Alignment.centerLeft,
              child: Transform.rotate(
                angle: -.16,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: TrackCover(track: backTrack, size: 42),
                ),
              ),
            ),
          Transform.rotate(
            angle: .08,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: TrackCover(track: frontTrack, size: 48),
            ),
          ),
        ],
      ),
    );
  }

  Widget _libraryView() {
    _scheduleLibraryScrubberVisibilityCheck();
    final tracks = _visibleTracks;
    final collectionTracks = _libraryCollectionTracks;
    final isDeviceLibrary = _selectedPlaylistId == null && _libraryIndex == 3;
    final isPlaylistOverview =
        _selectedPlaylistId == null && _libraryIndex == 4;
    final isLoadingDevice = _loading && isDeviceLibrary;
    final selectedPlaylist = _selectedPlaylist;
    final currentTrack = _current;
    final showLetterSections = isPlaylistOverview
        ? false
        : isDeviceLibrary
        ? _deviceSort == _DeviceTrackSort.title
        : _libraryTrackSort == _LibraryTrackSort.title;
    final showNowPlaying =
        !isPlaylistOverview &&
        currentTrack != null &&
        collectionTracks.any((track) => track.id == currentTrack.id) &&
        !isLoadingDevice;
    final collectionTitle =
        selectedPlaylist?.name ??
        switch (_libraryIndex) {
          0 => 'Liked songs',
          1 => 'Recently played',
          2 => 'Downloads',
          3 => 'On this device',
          _ => 'Playlists',
        };

    return Stack(
      children: [
        CustomScrollView(
          key: const ValueKey('library'),
          controller: _libraryScrollController,
          slivers: [
            SliverToBoxAdapter(child: _topBar()),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                18,
                8,
                _showLibraryLetterRail && showLetterSections ? 46 : 18,
                0,
              ),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  Text(
                    'Library',
                    style: Theme.of(context).textTheme.displayMedium,
                  ),
                  const SizedBox(height: 5),
                  Text(
                    'Music you keep, ready when you are.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 16),
                  _libraryFilters(),
                  if (isPlaylistOverview) ...[
                    const SizedBox(height: 16),
                    _libraryQuickAccess(),
                    const SizedBox(height: 22),
                    _playlistShelf(),
                  ],
                  if (isDeviceLibrary) ...[
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _loading ? null : _loadDevice,
                          icon: const Icon(Icons.refresh_rounded, size: 17),
                          label: const Text('Refresh library'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _loading ? null : _pickDeviceAudio,
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('Choose audio files'),
                        ),
                      ],
                    ),
                  ],
                  if (!isPlaylistOverview) ...[
                    const SizedBox(height: 20),
                    AnimatedSwitcher(
                      duration: LumaMotion.duration(
                        context,
                        const Duration(milliseconds: 180),
                      ),
                      switchInCurve: LumaMotion.enterCurve,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, animation) => FadeTransition(
                        opacity: animation,
                        child: SlideTransition(
                          position: Tween<Offset>(
                            begin: const Offset(0, .035),
                            end: Offset.zero,
                          ).animate(animation),
                          child: child,
                        ),
                      ),
                      child: KeyedSubtree(
                        key: ValueKey(collectionTitle),
                        child: _sectionTitle(
                          collectionTitle,
                          subtitle: _songCount(tracks.length),
                        ),
                      ),
                    ),
                    if (showNowPlaying) _nowPlayingLibraryCard(currentTrack),
                    _libraryTrackControls(
                      totalTracks: collectionTracks.length,
                      visibleTracks: tracks.length,
                      showSort: !isDeviceLibrary,
                    ),
                    if (isDeviceLibrary) _deviceSortControls(),
                    if (selectedPlaylist != null || _libraryIndex == 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: OutlinedButton.icon(
                          onPressed: () => _saveCollectionOffline(
                            selectedPlaylist?.tracks ?? _liked,
                            selectedPlaylist?.name ?? 'Liked songs',
                          ),
                          icon: const Icon(Icons.download_for_offline_rounded),
                          label: Text(
                            selectedPlaylist == null
                                ? 'Download liked songs'
                                : 'Download playlist',
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: LumaColors.ink,
                            side: const BorderSide(color: LumaColors.border),
                          ),
                        ),
                      ),
                    if (selectedPlaylist case final playlist?)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () => _editPlaylist(playlist),
                              icon: const Icon(Icons.edit_outlined, size: 17),
                              label: const Text('Edit details'),
                            ),
                            OutlinedButton.icon(
                              onPressed: () =>
                                  _togglePlaylistPublishing(playlist),
                              icon: Icon(
                                playlist.published
                                    ? Icons.public_off_rounded
                                    : Icons.public_rounded,
                                size: 17,
                              ),
                              label: Text(
                                playlist.published
                                    ? 'Remove from community'
                                    : 'Publish to community',
                              ),
                            ),
                            if (playlist.published)
                              OutlinedButton.icon(
                                onPressed: () => _copyPlaylistLink(playlist),
                                icon: const Icon(Icons.link_rounded, size: 17),
                                label: const Text('Copy public link'),
                              ),
                            OutlinedButton.icon(
                              onPressed: () => _deletePlaylist(playlist),
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                size: 17,
                              ),
                              label: const Text('Delete playlist'),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 8),
                    if (isLoadingDevice) const _LoadingRows(),
                    if (!isLoadingDevice && tracks.isEmpty)
                      _emptyLibrary(
                        message: _libraryTrackQuery.trim().isNotEmpty
                            ? _librarySearchEmptyMessage(collectionTracks)
                            : selectedPlaylist != null
                            ? 'Add songs to this playlist from a song menu or from search.'
                            : null,
                      ),
                    const SizedBox(height: 6),
                  ],
                ]),
              ),
            ),
            if (!isPlaylistOverview && !isLoadingDevice && tracks.isNotEmpty)
              SliverToBoxAdapter(
                child: SizedBox(key: _libraryRowsStartKey, height: 1),
              ),
            if (!isPlaylistOverview &&
                !isLoadingDevice &&
                tracks.isNotEmpty &&
                isDeviceLibrary &&
                _libraryTrackQuery.isEmpty)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  18,
                  0,
                  showLetterSections ? 46 : 18,
                  0,
                ),
                sliver: SliverReorderableList(
                  itemCount: tracks.length,
                  onReorderItem: _reorderDeviceTracks,
                  itemBuilder: (context, index) {
                    final track = tracks[index];
                    final letter = _libraryLetter(track);
                    final startsSection =
                        showLetterSections &&
                        (index == 0 ||
                            _libraryLetter(tracks[index - 1]) != letter);
                    return KeyedSubtree(
                      key: _libraryTrackKey(track.id),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (startsSection) _libraryLetterHeading(letter),
                          _deviceTrackTile(track, tracks, index),
                        ],
                      ),
                    );
                  },
                ),
              ),
            if (!isPlaylistOverview &&
                !isLoadingDevice &&
                tracks.isNotEmpty &&
                (!isDeviceLibrary || _libraryTrackQuery.isNotEmpty))
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  18,
                  0,
                  showLetterSections ? 46 : 18,
                  0,
                ),
                sliver: SliverList.builder(
                  itemCount: tracks.length,
                  itemBuilder: (context, index) => _libraryTrackItem(
                    tracks[index],
                    tracks,
                    index,
                    showLetterHeader: showLetterSections,
                  ),
                ),
              ),
            if (!isPlaylistOverview && !isLoadingDevice && tracks.isNotEmpty)
              SliverToBoxAdapter(
                child: SizedBox(key: _libraryRowsEndKey, height: 1),
              ),
            SliverToBoxAdapter(
              child: SizedBox(height: _bottomScrollClearance(context)),
            ),
          ],
        ),
        if (!isPlaylistOverview &&
            !isLoadingDevice &&
            tracks.isNotEmpty &&
            showLetterSections &&
            _showLibraryLetterRail)
          _libraryLetterRail(tracks),
      ],
    );
  }

  Widget _deviceSortControls() => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Row(
      children: [
        const Icon(Icons.sort_rounded, size: 17, color: LumaColors.muted),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            _libraryTrackQuery.isEmpty
                ? 'Hold the handle to change playback order.'
                : 'Clear search to drag and reorder.',
            style: TextStyle(color: LumaColors.muted, fontSize: 11),
          ),
        ),
        PopupMenuButton<_DeviceTrackSort>(
          initialValue: _deviceSort,
          onSelected: _setDeviceSort,
          itemBuilder: (context) => const [
            PopupMenuItem(
              value: _DeviceTrackSort.title,
              child: Text('Title · A to Z'),
            ),
            PopupMenuItem(
              value: _DeviceTrackSort.modified,
              child: Text('Recently modified'),
            ),
            PopupMenuItem(
              value: _DeviceTrackSort.manual,
              child: Text('Manual order'),
            ),
          ],
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: LumaColors.surfaceRaised,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(switch (_deviceSort) {
                  _DeviceTrackSort.title => 'A–Z',
                  _DeviceTrackSort.modified => 'Modified',
                  _DeviceTrackSort.manual => 'Manual',
                }, style: const TextStyle(fontSize: 11)),
                const SizedBox(width: 4),
                const Icon(Icons.expand_more_rounded, size: 17),
              ],
            ),
          ),
        ),
      ],
    ),
  );

  Widget _libraryTrackControls({
    required int totalTracks,
    required int visibleTracks,
    required bool showSort,
  }) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _libraryTrackSearch,
          onChanged: (value) => setState(() => _libraryTrackQuery = value),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search_rounded),
            hintText: switch (_librarySearchWithin) {
              _LibrarySearchWithin.all => 'Search songs, artists, or albums',
              _LibrarySearchWithin.artist => 'Search artists',
              _LibrarySearchWithin.year => 'Search release year',
              _LibrarySearchWithin.genre => 'Search genres',
            },
            isDense: true,
            suffixIcon: _libraryTrackQuery.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    onPressed: () {
                      setState(_clearLibraryTrackSearch);
                    },
                    icon: const Icon(Icons.close_rounded),
                  ),
          ),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'Search within',
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(color: LumaColors.muted),
          ),
        ),
        const SizedBox(height: 4),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final option in _LibrarySearchWithin.values) ...[
                if (option != _LibrarySearchWithin.values.first)
                  const SizedBox(width: 8),
                FilterChip(
                  label: Text(switch (option) {
                    _LibrarySearchWithin.all => 'All',
                    _LibrarySearchWithin.artist => 'Artist',
                    _LibrarySearchWithin.year => 'Year',
                    _LibrarySearchWithin.genre => 'Genre',
                  }),
                  selected: _librarySearchWithin == option,
                  showCheckmark: false,
                  backgroundColor: LumaColors.surface,
                  selectedColor: LumaTokens.of(context).playbackAccent
                      .withValues(alpha: .16),
                  labelStyle: TextStyle(
                    color: _librarySearchWithin == option
                        ? LumaTokens.of(context).playbackAccent
                        : LumaColors.muted,
                  ),
                  side: BorderSide.none,
                  onSelected: (_) => setState(() {
                    _librarySearchWithin = option;
                  }),
                ),
              ],
            ],
          ),
        ),
        if (showSort) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  '$visibleTracks of $totalTracks songs',
                  style: const TextStyle(color: LumaColors.muted, fontSize: 11),
                ),
              ),
              IconButton(
                tooltip: 'Browse by letter · A–Z',
                visualDensity: VisualDensity.compact,
                onPressed: _libraryTrackSort == _LibraryTrackSort.title
                    ? null
                    : () => _setLibraryTrackSort(_LibraryTrackSort.title),
                icon: const Icon(Icons.sort_by_alpha_rounded, size: 19),
              ),
              PopupMenuButton<_LibraryTrackSort>(
                tooltip: 'Sort songs',
                initialValue: _libraryTrackSort,
                onSelected: _setLibraryTrackSort,
                itemBuilder: (context) => const [
                  PopupMenuItem(
                    value: _LibraryTrackSort.collection,
                    child: Text('Collection order'),
                  ),
                  PopupMenuItem(
                    value: _LibraryTrackSort.title,
                    child: Text('A–Z'),
                  ),
                  PopupMenuItem(
                    value: _LibraryTrackSort.artist,
                    child: Text('Artist · A to Z'),
                  ),
                  PopupMenuItem(
                    value: _LibraryTrackSort.year,
                    child: Text('Year · newest first'),
                  ),
                  PopupMenuItem(
                    value: _LibraryTrackSort.recent,
                    child: Text('Recently played'),
                  ),
                ],
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: LumaColors.surfaceRaised,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.sort_rounded,
                        size: 16,
                        color: LumaColors.muted,
                      ),
                      const SizedBox(width: 5),
                      Text(switch (_libraryTrackSort) {
                        _LibraryTrackSort.collection => 'Collection',
                        _LibraryTrackSort.title => 'A–Z',
                        _LibraryTrackSort.artist => 'Artist A–Z',
                        _LibraryTrackSort.year => 'Year',
                        _LibraryTrackSort.recent => 'Recent',
                      }, style: const TextStyle(fontSize: 11)),
                      const SizedBox(width: 3),
                      const Icon(Icons.expand_more_rounded, size: 16),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    ),
  );

  Widget _trackTile(Track track, List<Track> tracks) => TrackRowTile(
    track: track,
    queue: tracks,
    isLiked: _isLiked(track),
    isDownloaded: _offline.any((item) => item.id == track.id),
    isCurrent: _current?.id == track.id,
    isPlaying: _current?.id == track.id && _playback.isPlaying,
    isPreparing: _preparingTrackId == track.id,
    onPlay: (queue) => _play(track, queue),
    onLike: () => _toggleLike(track),
    onToggleDownload: () => _toggleOffline(track),
    onMore: () => _showTrackActions(track),
  );

  Iterable<Widget> _animatedTrackTiles(List<Track> tracks) sync* {
    for (var index = 0; index < tracks.length; index++) {
      yield _trackTile(tracks[index], tracks);
    }
  }

  Widget _deviceTrackTile(Track track, List<Track> tracks, int index) =>
      Container(
        key: ValueKey('device-track-${track.id}'),
        child: Row(
          children: [
            Expanded(child: _trackTile(track, tracks)),
            ReorderableDelayedDragStartListener(
              index: index,
              child: const Tooltip(
                message: 'Hold to reorder',
                child: SizedBox(
                  width: 42,
                  height: 64,
                  child: Icon(
                    Icons.drag_indicator_rounded,
                    color: LumaColors.muted,
                  ),
                ),
              ),
            ),
          ],
        ),
      );

  void _selectLibraryFilter(int value) {
    setState(() {
      _resetLibraryScrubberState();
      _libraryIndex = value;
      _selectedPlaylistId = null;
      _librarySearchWithin = _LibrarySearchWithin.all;
      _clearLibraryTrackSearch();
      _message = '';
    });
    _scheduleLibraryScrubberVisibilityCheck();
    if (value == 3 && !_deviceLoaded) _loadDevice();
    if (value == 2) unawaited(_backfillDownloadedArtwork());
  }

  Widget _libraryQuickAccess() {
    final entries = <({int value, String title, String count, IconData icon})>[
      (
        value: 1,
        title: 'Recently played',
        count: _songCount(_recent.length),
        icon: Icons.history_rounded,
      ),
      (
        value: 0,
        title: 'Liked songs',
        count: _songCount(_liked.length),
        icon: Icons.favorite_rounded,
      ),
      (
        value: 2,
        title: 'Downloads',
        count: _songCount(_offline.length),
        icon: Icons.download_for_offline_rounded,
      ),
      (
        value: 3,
        title: 'On this device',
        count: _deviceLoaded
            ? _songCount(_device.length)
            : 'Browse local files',
        icon: Icons.phone_android_rounded,
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Quick access', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 840 ? 4 : 2;
            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: entries.length,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                mainAxisExtent: 78,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
              ),
              itemBuilder: (context, index) {
                final entry = entries[index];
                return Material(
                  color: LumaColors.surface,
                  borderRadius: BorderRadius.circular(LumaRadii.card),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(LumaRadii.card),
                    onTap: () => _selectLibraryFilter(entry.value),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        children: [
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: LumaTokens.of(context).playbackAccent
                                  .withValues(alpha: .12),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              entry.icon,
                              color: LumaTokens.of(context).playbackAccent,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  entry.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.labelLarge,
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  entry.count,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          const Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                            color: LumaColors.muted,
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ],
    );
  }

  String _librarySearchEmptyMessage(List<Track> tracks) {
    final searchBy = switch (_librarySearchWithin) {
      _LibrarySearchWithin.all => 'songs, artists, albums, years, or genres',
      _LibrarySearchWithin.artist => 'artists',
      _LibrarySearchWithin.year => 'release years',
      _LibrarySearchWithin.genre => 'genres',
    };
    if (_librarySearchWithin == _LibrarySearchWithin.year &&
        tracks.every((track) => track.year.trim().isEmpty)) {
      return 'Release year tags are not available for these songs yet.';
    }
    if (_librarySearchWithin == _LibrarySearchWithin.genre &&
        tracks.every((track) => track.genre.trim().isEmpty)) {
      return 'Genre tags are not available for these songs yet.';
    }
    return 'No songs match “${_libraryTrackQuery.trim()}” in $searchBy.';
  }

  Widget _libraryFilters() {
    const entries = <(int, String, IconData)>[
      (4, 'Playlists', Icons.queue_music_rounded),
      (1, 'Recent', Icons.history_rounded),
      (0, 'Liked', Icons.favorite_border_rounded),
      (2, 'Downloads', Icons.download_outlined),
      (3, 'On device', Icons.phone_android_rounded),
    ];
    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: entries.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final (value, label, icon) = entries[index];
          final selected = _libraryIndex == value;
          return FilterChip(
            showCheckmark: false,
            selected: selected,
            avatar: Icon(
              icon,
              size: 17,
              color: selected
                  ? LumaTokens.of(context).playbackAccent
                  : LumaColors.muted,
            ),
            label: Text(label),
            labelStyle: TextStyle(
              color: selected
                  ? LumaTokens.of(context).playbackAccent
                  : LumaColors.ink,
            ),
            onSelected: (_) => _selectLibraryFilter(value),
            backgroundColor: LumaColors.surface,
            selectedColor: LumaTokens.of(context).playbackAccent
                .withValues(alpha: .16),
            side: BorderSide.none,
          );
        },
      ),
    );
  }

  Future<void> _openAllPlaylists() async {
    if (_playlists.isEmpty) return;
    final selectedId = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      sheetAnimationStyle: _sheetAnimation(context),
      builder: (sheetContext) => SafeArea(
        top: false,
        bottom: false,
        child: Builder(
          builder: (sheetContext) {
            var query = '';
            return StatefulBuilder(
              builder: (context, setSheetState) {
                final filtered = _playlists
                    .where(
                      (playlist) => playlist.name.toLowerCase().contains(
                        query.trim().toLowerCase(),
                      ),
                    )
                    .toList(growable: false);
                return SizedBox(
                  height: min(MediaQuery.sizeOf(context).height * .88, 840),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 680),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          18,
                          4,
                          18,
                          _sheetBottomClearance(context),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Your playlists',
                                        style: Theme.of(context)
                                            .textTheme
                                            .headlineSmall,
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        '${_playlists.length} in your library',
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall,
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'New playlist',
                                  onPressed: () {
                                    Navigator.pop(sheetContext);
                                    _createPlaylist();
                                  },
                                  icon: const Icon(Icons.add_rounded),
                                ),
                                IconButton(
                                  tooltip: 'Close playlists',
                                  onPressed: () => Navigator.pop(sheetContext),
                                  icon: const Icon(Icons.close_rounded),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            TextField(
                              onChanged: (value) =>
                                  setSheetState(() => query = value),
                              decoration: const InputDecoration(
                                prefixIcon: Icon(Icons.search_rounded),
                                hintText: 'Find a playlist',
                                isDense: true,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Expanded(
                              child: filtered.isEmpty
                                  ? Center(
                                      child: Text(
                                        query.isEmpty
                                            ? 'Your playlists will appear here.'
                                            : 'No playlists match “$query”.',
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall,
                                      ),
                                    )
                                  : ListView.separated(
                                      itemCount: filtered.length,
                                      separatorBuilder: (_, _) =>
                                          const Divider(),
                                      itemBuilder: (context, index) {
                                        final playlist = filtered[index];
                                        final cover =
                                            playlist.coverUrl.isNotEmpty
                                            ? playlist.coverUrl
                                            : playlist
                                                  .tracks
                                                  .firstOrNull
                                                  ?.cover;
                                        return ListTile(
                                          contentPadding:
                                              const EdgeInsets.symmetric(
                                                horizontal: 4,
                                              ),
                                          leading: _playlistArtwork(
                                            cover,
                                            placeholderColor:
                                                _playlistAccentColor(
                                                  playlist.accentColorIndex,
                                                ),
                                          ),
                                          title: Text(
                                            playlist.name,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          subtitle: Text(
                                            '${_songCount(playlist.tracks.length)}${playlist.published ? ' · Public' : ''}',
                                          ),
                                          trailing: const Icon(
                                            Icons.chevron_right_rounded,
                                          ),
                                          onTap: () => Navigator.pop(
                                            sheetContext,
                                            playlist.id,
                                          ),
                                        );
                                      },
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
    if (selectedId == null || !mounted) return;
    setState(() {
      _resetLibraryScrubberState();
      _selectedPlaylistId = selectedId;
      _libraryIndex = 4;
      _clearLibraryTrackSearch();
      _navIndex = 2;
      _message = '';
    });
    _scheduleLibraryScrubberVisibilityCheck();
  }

  Widget _playlistShelf() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      LayoutBuilder(
        builder: (context, constraints) {
          final compact = windowSizeClassFor(constraints.maxWidth).isCompact;
          return Row(
            children: [
              Expanded(
                child: Text(
                  'Your playlists',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              if (_playlists.isNotEmpty)
                TextButton(
                  onPressed: _openAllPlaylists,
                  child: Text(
                    compact
                        ? 'All · ${_playlists.length}'
                        : 'View all · ${_playlists.length}',
                  ),
                ),
              if (compact) ...[
                IconButton(
                  tooltip: 'Import playlist',
                  onPressed: _importPlaylist,
                  icon: const Icon(Icons.playlist_add_rounded),
                ),
                IconButton(
                  tooltip: 'New playlist',
                  onPressed: _createPlaylist,
                  icon: const Icon(Icons.add_rounded),
                ),
              ] else ...[
                TextButton.icon(
                  onPressed: _importPlaylist,
                  label: const Text('Import'),
                  icon: const Icon(Icons.playlist_add_rounded),
                ),
                IconButton(
                  tooltip: 'New playlist',
                  onPressed: _createPlaylist,
                  icon: const Icon(Icons.add_rounded),
                ),
              ],
            ],
          );
        },
      ),
      const SizedBox(height: 10),
      if (_playlists.isEmpty)
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: LumaColors.surface,
            borderRadius: BorderRadius.circular(LumaRadii.card),
          ),
          child: Row(
            children: [
              const Icon(Icons.queue_music_outlined, color: LumaColors.muted),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Create a playlist to keep your favorites together.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              TextButton(
                onPressed: _createPlaylist,
                child: const Text('Create'),
              ),
            ],
          ),
        )
      else
        LayoutBuilder(
          builder: (context, constraints) {
            if (windowSizeClassFor(constraints.maxWidth).isCompact) {
              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: min(4, _playlists.length),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: constraints.maxWidth < 360 ? 1 : 2,
                  mainAxisExtent: 82,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                ),
                itemBuilder: (context, index) =>
                    _playlistShelfCard(_playlists[index]),
              );
            }
            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: min(4, _playlists.length),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 280,
                mainAxisExtent: 82,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
              ),
              itemBuilder: (context, index) =>
                  _playlistShelfCard(_playlists[index]),
            );
          },
        ),
    ],
  );

  Widget _playlistMosaic(Playlist playlist, {double size = 52}) {
    if (playlist.coverUrl.trim().isNotEmpty) {
      return _playlistArtwork(
        playlist.coverUrl,
        size: size,
        placeholderColor: _playlistAccentColor(playlist.accentColorIndex),
        fallbackLabel: playlist.name,
      );
    }
    final tracks = playlist.tracks.take(4).toList(growable: false);
    if (tracks.isEmpty) {
      return _playlistPlaceholder(
        size: size,
        color: _playlistAccentColor(playlist.accentColorIndex),
        label: playlist.name,
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(LumaRadii.control),
      child: SizedBox.square(
        dimension: size,
        child: GridView.count(
          crossAxisCount: 2,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          mainAxisSpacing: 1,
          crossAxisSpacing: 1,
          children: List<Widget>.generate(4, (index) {
            if (index >= tracks.length) {
              return ColoredBox(
                color: _playlistAccentColor(playlist.accentColorIndex)
                    .withValues(alpha: .18),
                child: Center(
                  child: Text(
                    _initial(playlist.name),
                    style: const TextStyle(
                      color: LumaColors.ink,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              );
            }
            return TrackCover(track: tracks[index], size: size / 2, radius: 0);
          }),
        ),
      ),
    );
  }

  Widget _playlistShelfCard(Playlist playlist) {
    final selected = _selectedPlaylistId == playlist.id;
    return Card(
      color: selected ? LumaColors.surfaceRaised : LumaColors.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(LumaRadii.card),
      ),
      child: InkWell(
        onTap: () {
          setState(() {
            _resetLibraryScrubberState();
            _libraryIndex = 4;
            _selectedPlaylistId = playlist.id;
            _librarySearchWithin = _LibrarySearchWithin.all;
            _clearLibraryTrackSearch();
          });
          _scheduleLibraryScrubberVisibilityCheck();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              _playlistMosaic(playlist),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      playlist.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _songCount(playlist.tracks.length),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _songCount(int count) => '$count ${count == 1 ? 'song' : 'songs'}';

  Widget _sectionTitle(String title, {String? subtitle, String? action}) => Row(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleLarge),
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
            color: LumaColors.muted,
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
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(_message, style: const TextStyle(color: LumaColors.muted)),
    ),
  );

  String _downloadSizeLabel(int bytes) => bytes < 1024 * 1024
      ? '${(bytes / 1024).toStringAsFixed(0)} KB'
      : '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';

  String _downloadProgressDetail(DownloadCollectionProgress progress) {
    if (progress.isCancelling) {
      return progress.message ?? 'Stopping downloads…';
    }
    final title = progress.currentTitle;
    if (title == null) return progress.message ?? '';
    final totalBytes = progress.currentTotalBytes;
    final transfer = totalBytes == null
        ? '${_downloadSizeLabel(progress.currentBytes)} received'
        : '${_downloadSizeLabel(progress.currentBytes)} / ${_downloadSizeLabel(totalBytes)}';
    final otherTransfers = progress.activeDownloads > 1
        ? ' · ${progress.activeDownloads} active'
        : '';
    return '$title · $transfer$otherTransfers';
  }

  Future<void> _showDownloadIssues(DownloadCollectionProgress progress) async {
    if (progress.issues.isEmpty || !mounted) return;
    final listHeight = min(420.0, MediaQuery.sizeOf(context).height * .56);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Songs not downloaded (${progress.issues.length})'),
        content: SizedBox(
          width: 480,
          height: listHeight,
          child: ListView.separated(
            itemCount: progress.issues.length,
            separatorBuilder: (context, index) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final issue = progress.issues[index];
              return ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  issue.skipped
                      ? Icons.more_time_rounded
                      : Icons.warning_amber_rounded,
                  color: issue.skipped
                      ? Colors.amber.shade300
                      : Theme.of(dialogContext).colorScheme.error,
                ),
                title: Text(issue.track.title),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (issue.track.artist.isNotEmpty) Text(issue.track.artist),
                    Text(issue.message),
                  ],
                ),
                isThreeLine: true,
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _downloadProgressBanner(
    DownloadCollectionProgress progress,
  ) => Material(
    color: LumaColors.surfaceRaised,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(
                progress.isRunning
                    ? progress.isCancelling
                          ? Icons.hourglass_top_rounded
                          : Icons.downloading_rounded
                    : progress.failed == 0 && progress.skipped == 0
                    ? Icons.download_done_rounded
                    : Icons.info_outline_rounded,
                size: 18,
                color: LumaColors.muted,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      progress.isRunning
                          ? 'Saving ${progress.label} · ${progress.downloaded}/${progress.total} saved${progress.skipped > 0 ? ' · ${progress.skipped} skipped' : ''}'
                          : progress.message ?? progress.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    if (progress.isRunning || progress.message != null)
                      Text(
                        _downloadProgressDetail(progress),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
              if (progress.isRunning)
                TextButton.icon(
                  onPressed: progress.isCancelling
                      ? null
                      : () => ref
                            .read(offlineDownloadQueueProvider.notifier)
                            .cancel(),
                  icon: progress.isCancelling
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: LumaColors.muted,
                          ),
                        )
                      : const Icon(Icons.close_rounded, size: 16),
                  label: Text(progress.isCancelling ? 'Stopping' : 'Cancel'),
                )
              else
                IconButton(
                  tooltip: 'Dismiss download status',
                  visualDensity: VisualDensity.compact,
                  onPressed: () =>
                      ref.read(offlineDownloadQueueProvider.notifier).dismiss(),
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
            ],
          ),
          if (progress.isRunning) ...[
            const SizedBox(height: 7),
            LinearProgressIndicator(
              value: progress.fraction,
              minHeight: 2,
              color: widget.artworkAccent.value,
              backgroundColor: LumaColors.border,
            ),
          ],
          if (!progress.isRunning &&
              (progress.issues.isNotEmpty || progress.canResume)) ...[
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  if (progress.issues.isNotEmpty)
                    TextButton.icon(
                      onPressed: () => _showDownloadIssues(progress),
                      icon: const Icon(Icons.list_alt_rounded, size: 17),
                      label: Text('View ${progress.issues.length} songs'),
                    ),
                  if (progress.canResume)
                    OutlinedButton.icon(
                      onPressed: () => ref
                          .read(offlineDownloadQueueProvider.notifier)
                          .resumeInterrupted(),
                      icon: const Icon(Icons.play_arrow_rounded, size: 17),
                      label: const Text('Resume remaining'),
                    )
                  else if (progress.issues.any((issue) => issue.retryable))
                    OutlinedButton.icon(
                      onPressed: () => ref
                          .read(offlineDownloadQueueProvider.notifier)
                          .retryFailed(),
                      icon: const Icon(Icons.refresh_rounded, size: 17),
                      label: const Text('Retry songs'),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    ),
  );

  Widget _emptyLibrary({String? message}) => Padding(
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
          'Nothing here yet.',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          message ??
              switch (_libraryIndex) {
                3 => 'Only music files are added automatically. Choose audio files manually when Android cannot tell whether they are music.',
                2 => 'Download songs from their menu to listen offline.',
                1 => 'Played songs will appear here.',
                _ => 'Like a song and it will appear here.',
              },
          textAlign: TextAlign.center,
          style: const TextStyle(color: LumaColors.muted, fontSize: 12),
        ),
        if (_libraryIndex == 3)
          TextButton.icon(
            onPressed: _pickDeviceAudio,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Choose audio files'),
          ),
      ],
    ),
  );

  Widget _bottomArea() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (_current != null) _miniPlayer(),
      ValueListenableBuilder<Color>(
        valueListenable: widget.artworkAccent,
        builder: (context, accent, _) => NavigationBar(
          height: 72,
          animationDuration: LumaMotion.duration(context, LumaMotion.ui),
          indicatorShape: LumaShapes.navigationIndicator,
          selectedIndex: _primaryNavigationIndex,
          onDestinationSelected: _changeNav,
          backgroundColor: LumaColors.background,
          indicatorColor: accent.withValues(alpha: .16),
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.explore_outlined),
              selectedIcon: Icon(Icons.explore_rounded),
              label: 'Browse',
            ),
            NavigationDestination(
              icon: Icon(Icons.search_rounded),
              selectedIcon: Icon(Icons.search_rounded),
              label: 'Search',
            ),
            NavigationDestination(
              icon: Icon(Icons.library_music_outlined),
              selectedIcon: Icon(Icons.library_music_rounded),
              label: 'Library',
            ),
            NavigationDestination(
              icon: Icon(Icons.more_horiz_rounded),
              selectedIcon: Icon(Icons.more_horiz_rounded),
              label: 'More',
            ),
          ],
        ),
      ),
    ],
  );

  Widget _miniPlayer() {
    final track = _current!;
    return Semantics(
      button: true,
      explicitChildNodes: true,
      label: 'Now playing: ${track.title} by ${track.artist}',
      hint: 'Tap or swipe up to open the player',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => unawaited(_openPlayer()),
        onVerticalDragStart: (_) => _miniPlayerDragDistance = 0,
        onVerticalDragUpdate: (details) {
          _miniPlayerDragDistance += details.primaryDelta ?? 0;
        },
        onVerticalDragEnd: (details) {
          final velocity = details.primaryVelocity ?? 0;
          if (velocity < -250 || _miniPlayerDragDistance < -42) {
            HapticFeedback.lightImpact();
            unawaited(_openPlayer());
          }
          _miniPlayerDragDistance = 0;
        },
        child: Container(
          height: LumaLayout.miniPlayerHeight,
          margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: LumaTokens.of(context).glassSurface,
            borderRadius: BorderRadius.circular(LumaRadii.card),
            border: Border.all(color: LumaTokens.of(context).glassBorder),
          ),
          child: RepaintBoundary(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
              child: Column(
                children: [
                  StreamBuilder<Duration>(
                    stream: _playback.positionStream,
                    builder: (context, snapshot) {
                      final duration =
                          _playback.activeDuration?.inMilliseconds ?? 0;
                      final position = snapshot.data?.inMilliseconds ?? 0;
                      final progress = duration <= 0
                          ? 0.0
                          : (position / duration).clamp(0.0, 1.0);
                      return ValueListenableBuilder<Color>(
                        valueListenable: widget.artworkAccent,
                        builder: (context, accent, _) =>
                            LinearProgressIndicator(
                              value: progress,
                              minHeight: 2,
                              color: accent,
                              backgroundColor: LumaColors.surfaceRaised,
                            ),
                      );
                    },
                  ),
                  Expanded(
                    child: Row(
                      children: [
                        const SizedBox(width: 8),
                        SizedBox.square(
                          dimension: 46,
                          child: TrackCover(track: track, size: 46),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                track.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 3),
                              Text(
                                track.artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: _isLiked(track)
                              ? 'Remove from liked songs'
                              : 'Like song',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _toggleLike(track),
                          icon: Icon(
                            _isLiked(track)
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            color: _isLiked(track)
                                ? LumaColors.ink
                                : LumaColors.muted,
                            size: 21,
                          ),
                        ),
                        ValueListenableBuilder<Color>(
                          valueListenable: widget.artworkAccent,
                          builder: (context, accent, _) => IconButton.filled(
                            tooltip: _player.playing ? 'Pause' : 'Play',
                            constraints: const BoxConstraints.tightFor(
                              width: 42,
                              height: 42,
                            ),
                            padding: EdgeInsets.zero,
                            visualDensity: VisualDensity.compact,
                            onPressed: _togglePlayback,
                            style: IconButton.styleFrom(
                              backgroundColor: accent,
                              foregroundColor: LumaColors.background,
                            ),
                            icon: Icon(
                              _player.playing
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                            ),
                          ),
                        ),
                        const SizedBox(width: 7),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openPlayer({bool lyrics = false}) async {
    if (_current == null || _playerOpen) return;
    _playerOpen = true;
    try {
      await Navigator.of(context, rootNavigator: true).push<void>(
        PageRouteBuilder<void>(
          opaque: true,
          transitionDuration: LumaMotion.duration(context, LumaMotion.ui),
          reverseTransitionDuration: LumaMotion.duration(
            context,
            LumaMotion.ui,
          ),
          pageBuilder: (routeContext, animation, secondaryAnimation) =>
              ValueListenableBuilder<Color>(
                valueListenable: widget.artworkAccent,
                builder: (context, accent, _) => Theme(
                  data: _themeWithAccent(routeContext, accent),
                  child: NowPlayingSheet(
                    playbackChanges: _playback.stateChanges,
                    positionStream: _playback.positionStream,
                    duration: () => _playback.activeDuration,
                    playing: () => _playback.isPlaying,
                    onTogglePlayback: _togglePlayback,
                    onSeek: (position) => unawaited(_playback.seek(position)),
                    track: () => _current!,
                    liked: () => _isLiked(_current!),
                    onLike: _toggleLike,
                    onOpenArtist: (track) {
                      final artistName = track.artist.trim();
                      if (artistName.isEmpty) return;
                      unawaited(
                        _openCatalogEntity(
                          SearchEntity(
                            type: 'artist',
                            id: '',
                            title: artistName,
                            artist: '',
                            cover: track.cover,
                          ),
                          parentIndex: _navIndex,
                        ),
                      );
                      Navigator.of(context).pop();
                    },
                    onShare: LumaShareLinks.canShareTrack(_current!)
                        ? () => _copyTrackLink(_current!)
                        : null,
                    onMore: () => _showTrackActions(_current!),
                    onPrevious: () => _step(-1),
                    onNext: () => _step(1),
                    shuffle: () => _shuffle,
                    repeat: () => _repeat,
                    onShuffle: _togglePlaybackShuffle,
                    onRepeat: () {
                      setState(() => _repeat = !_repeat);
                      _player.setLoopMode(
                        _repeat ? LoopMode.one : LoopMode.off,
                      );
                    },
                    djMix: () => _djMixEnabled,
                    onToggleDjMix: _toggleDjMix,
                    onOpenQueue: _openQueue,
                    onOpenListenTogether: _openListenTogetherSheet,
                    queueCount: () =>
                        max(0, _queue.length - _currentQueueIndex - 1),
                    lyrics: () => _lyrics,
                    lyricsLoading: () => _lyricsLoading,
                    lyricsError: () => _lyricsError,
                    loadLyrics: _loadLyrics,
                    retryLyrics: () => _loadLyrics(force: true),
                    seekBarStyle: () => _seekBarStyle,
                    artworkAccent: widget.artworkAccent,
                    initialLyrics: lyrics,
                  ),
                ),
              ),
          transitionsBuilder: (context, animation, secondaryAnimation, child) =>
              SlideTransition(
                position:
                    Tween<Offset>(begin: const Offset(0, 1), end: Offset.zero)
                        .chain(CurveTween(curve: LumaMotion.enterCurve))
                        .animate(animation),
                child: child,
              ),
        ),
      );
    } finally {
      _playerOpen = false;
    }
  }
}

class _ListenTogetherSheet extends StatefulWidget {
  const _ListenTogetherSheet({
    required this.track,
    required this.roomState,
    required this.onJoinRoom,
    required this.onCreateRoom,
    required this.onShareRoom,
    required this.onLeaveRoom,
    required this.onShareTrack,
  });

  final Track? track;
  final ValueListenable<_ListenTogetherViewState> roomState;
  final Future<void> Function(String code) onJoinRoom;
  final Future<void> Function(int durationMinutes) onCreateRoom;
  final Future<void> Function() onShareRoom;
  final Future<void> Function() onLeaveRoom;
  final VoidCallback? onShareTrack;

  @override
  State<_ListenTogetherSheet> createState() => _ListenTogetherSheetState();
}

class _ListenTogetherSheetState extends State<_ListenTogetherSheet> {
  int _selectedDurationMinutes = 30;
  Timer? _countdownTicker;
  final TextEditingController _inviteController = TextEditingController();
  String? _joinInputError;

  Track? get track => widget.track;
  ValueListenable<_ListenTogetherViewState> get roomState => widget.roomState;
  Future<void> Function(String code) get onJoinRoom => widget.onJoinRoom;
  Future<void> Function(int durationMinutes) get onCreateRoom =>
      widget.onCreateRoom;
  Future<void> Function() get onShareRoom => widget.onShareRoom;
  Future<void> Function() get onLeaveRoom => widget.onLeaveRoom;
  VoidCallback? get onShareTrack => widget.onShareTrack;

  @override
  void initState() {
    super.initState();
    _countdownTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && roomState.value.snapshot?.expiresAtMs != null) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _countdownTicker?.cancel();
    _inviteController.dispose();
    super.dispose();
  }

  String? _sessionCodeFrom(String input) {
    final value = input.trim();
    if (RegExp(r'^[A-Za-z0-9_-]{16,64}$').hasMatch(value)) return value;
    final uri = Uri.tryParse(value);
    final queriedCode = uri?.queryParameters['code'];
    if (queriedCode != null &&
        RegExp(r'^[A-Za-z0-9_-]{16,64}$').hasMatch(queriedCode)) {
      return queriedCode;
    }
    final segments = uri?.pathSegments ?? const <String>[];
    for (final segment in segments.reversed) {
      if (RegExp(r'^[A-Za-z0-9_-]{16,64}$').hasMatch(segment)) {
        return segment;
      }
    }
    return null;
  }

  Future<void> _joinInvite() async {
    final code = _sessionCodeFrom(_inviteController.text);
    if (code == null) {
      setState(
        () => _joinInputError = 'Paste a Luma invite link or room code.',
      );
      return;
    }
    setState(() => _joinInputError = null);
    HapticFeedback.selectionClick();
    await onJoinRoom(code);
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    bottom: false,
    child: ValueListenableBuilder<_ListenTogetherViewState>(
      valueListenable: roomState,
      builder: (context, state, _) {
        final activeTrack = state.snapshot?.track ?? track;
        final participants = state.snapshot?.participants ?? const [];
        final canCreate = track != null && !track!.isLocal;
        final expiresAt = state.snapshot?.expiresAtMs;
        final remainingSeconds = expiresAt == null
            ? null
            : max(
                0,
                (expiresAt - DateTime.now().millisecondsSinceEpoch) ~/ 1000,
              );
        String countdownLabel(int seconds) {
          final hours = seconds ~/ 3600;
          final minutes = (seconds ~/ 60) % 60;
          final remainder = seconds % 60;
          String twoDigits(int value) => value.toString().padLeft(2, '0');
          return hours > 0
              ? '${twoDigits(hours)}:${twoDigits(minutes)}:${twoDigits(remainder)}'
              : '${twoDigits(minutes)}:${twoDigits(remainder)}';
        }

        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            20,
            4,
            20,
            MediaQuery.paddingOf(context).bottom + 24,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Listen together',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Create a temporary room. Guests follow the host’s song, playback state, and position.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 18),
                  if (activeTrack != null)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: LumaColors.surfaceRaised,
                        borderRadius: BorderRadius.circular(LumaRadii.card),
                      ),
                      child: Row(
                        children: [
                          TrackCover(
                            track: activeTrack,
                            size: 56,
                            radius: LumaRadii.control,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  activeTrack.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium,
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  activeTrack.artist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            state.snapshot?.isPlaying == true
                                ? Icons.graphic_eq_rounded
                                : Icons.pause_circle_outline_rounded,
                            color: LumaTokens.of(context).playbackAccent,
                          ),
                        ],
                      ),
                    )
                  else
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: LumaColors.surfaceRaised,
                        borderRadius: BorderRadius.circular(LumaRadii.card),
                      ),
                      child: const Text(
                        'Start an online Luma track to create a listening room.',
                        style: TextStyle(color: LumaColors.muted),
                      ),
                    ),
                  if (state.roomCode != null) ...[
                    const SizedBox(height: 14),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: LumaColors.background,
                        borderRadius: BorderRadius.circular(LumaRadii.card),
                        border: Border.all(
                          color: LumaTokens.of(context).playbackAccent
                              .withValues(alpha: .28),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            state.isHost ? 'Your room code' : 'Joined room',
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                          const SizedBox(height: 4),
                          SelectableText(
                            state.roomCode!,
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(
                                  letterSpacing: 1.4,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                          if (remainingSeconds != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              remainingSeconds == 0
                                  ? 'Invite expires now'
                                  : 'Invite expires in ${countdownLabel(remainingSeconds)}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  if (state.roomCode != null) ...[
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Listeners',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        Text(
                          '${participants.length}',
                          style: Theme.of(context).textTheme.labelLarge
                              ?.copyWith(
                                fontFeatures: LumaTypography.tabularFigures,
                              ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (participants.isEmpty)
                      const Text(
                        'Waiting for listeners to join the invite.',
                        style: TextStyle(color: LumaColors.muted, fontSize: 12),
                      )
                    else
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final participant in participants)
                            InputChip(
                              avatar: CircleAvatar(
                                backgroundColor: participant.isHost
                                    ? LumaTokens.of(context).playbackAccent
                                          .withValues(alpha: .16)
                                    : LumaColors.surfaceRaised,
                                child: Text(
                                  participant.name.trim().isEmpty
                                      ? 'L'
                                      : participant.name
                                            .trim()[0]
                                            .toUpperCase(),
                                  style: TextStyle(
                                    color: participant.isHost
                                        ? LumaTokens.of(context).playbackAccent
                                        : LumaColors.ink,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              label: Text(
                                participant.isHost
                                    ? '${participant.name} · Host'
                                    : participant.name,
                              ),
                              onPressed: null,
                              showCheckmark: false,
                              backgroundColor: LumaColors.surfaceRaised,
                              side: BorderSide.none,
                            ),
                        ],
                      ),
                  ],
                  if (state.message != null || state.error != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: state.error == null
                            ? LumaColors.surfaceRaised
                            : Theme.of(context).colorScheme.error
                                  .withValues(alpha: .1),
                        borderRadius: BorderRadius.circular(LumaRadii.control),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            state.error == null
                                ? Icons.sync_rounded
                                : Icons.error_outline_rounded,
                            size: 18,
                            color: state.error == null
                                ? LumaTokens.of(context).playbackAccent
                                : Theme.of(context).colorScheme.error,
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              state.error ?? state.message!,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  if (state.roomCode == null) ...[
                    Text(
                      'Join a friend’s session',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _inviteController,
                            enabled: !state.isBusy,
                            textInputAction: TextInputAction.join,
                            onSubmitted: (_) => unawaited(_joinInvite()),
                            decoration: InputDecoration(
                              hintText: 'Paste invite link or code',
                              isDense: true,
                              filled: true,
                              fillColor: LumaColors.surfaceRaised,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(
                                  LumaRadii.playerPanel,
                                ),
                                borderSide: BorderSide.none,
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(
                                  LumaRadii.playerPanel,
                                ),
                                borderSide: BorderSide.none,
                              ),
                              errorText: _joinInputError,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filled(
                          tooltip: 'Join session',
                          onPressed: state.isBusy ? null : _joinInvite,
                          icon: const Icon(Icons.arrow_forward_rounded),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                  ],
                  if (state.roomCode == null && canCreate) ...[
                    Text(
                      'Invite duration',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    const SizedBox(height: 8),
                    SegmentedButton<int>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: 15, label: Text('15 min')),
                        ButtonSegment(value: 30, label: Text('30 min')),
                        ButtonSegment(value: 60, label: Text('1 hour')),
                      ],
                      selected: {_selectedDurationMinutes},
                      onSelectionChanged: state.isBusy
                          ? null
                          : (selection) {
                              if (selection.isEmpty) return;
                              HapticFeedback.selectionClick();
                              setState(
                                () =>
                                    _selectedDurationMinutes = selection.first,
                              );
                            },
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (state.roomCode == null)
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: !canCreate || state.isBusy
                            ? null
                            : () => unawaited(
                                onCreateRoom(_selectedDurationMinutes),
                              ),
                        icon: state.isBusy
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.headphones_rounded),
                        label: Text(
                          state.isBusy
                              ? 'Creating room…'
                              : 'Create listening room',
                        ),
                      ),
                    )
                  else ...[
                    if (state.isHost)
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: state.inviteLink == null
                              ? null
                              : () => unawaited(onShareRoom()),
                          icon: const Icon(Icons.share_rounded),
                          label: const Text('Share invite'),
                        ),
                      ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () => unawaited(onLeaveRoom()),
                        icon: Icon(
                          state.isHost
                              ? Icons.stop_circle_outlined
                              : Icons.logout_rounded,
                        ),
                        label: Text(
                          state.isHost ? 'Stop listening room' : 'Leave room',
                        ),
                      ),
                    ),
                  ],
                  if (track != null && onShareTrack != null) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: TextButton.icon(
                        onPressed: onShareTrack,
                        icon: const Icon(Icons.link_rounded),
                        label: const Text('Share this track only'),
                      ),
                    ),
                  ],
                  if (track?.isLocal == true && state.roomCode == null) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Local and downloaded-only files cannot be streamed to guests.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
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

class _PressScaleState extends State<_PressScale>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: LumaMotion.press);
    _scale = Tween<double>(begin: 1, end: LumaMotion.pressScale).animate(
      CurvedAnimation(parent: _controller, curve: LumaMotion.enterCurve),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _controller.duration = LumaMotion.duration(context, LumaMotion.press);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _setPressed(bool pressed) {
    if (pressed) {
      unawaited(_controller.forward());
    } else {
      unawaited(_controller.reverse());
    }
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () {
      unawaited(HapticFeedback.selectionClick());
      widget.onTap();
    },
    onTapDown: (_) => _setPressed(true),
    onTapCancel: () => _setPressed(false),
    onTapUp: (_) => _setPressed(false),
    child: ScaleTransition(scale: _scale, child: widget.child),
  );
}

class _LumaMark extends StatelessWidget {
  final double size;
  final ValueListenable<Color> accent;
  const _LumaMark({required this.size, required this.accent});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Color>(
    valueListenable: accent,
    builder: (context, color, _) => Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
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
                borderRadius: BorderRadius.circular(8),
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

class _LoadingCardRail extends StatefulWidget {
  const _LoadingCardRail();

  @override
  State<_LoadingCardRail> createState() => _LoadingCardRailState();
}

class _LoadingCardRailState extends State<_LoadingCardRail>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncMotion());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotion();
  }

  void _syncMotion() {
    if (!mounted) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _pulse.stop();
      _pulse.value = .5;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 204,
    child: AnimatedBuilder(
      animation: _pulse,
      builder: (context, _) => ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: 3,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, index) => Opacity(
          opacity: .62 + _pulse.value * .22,
          child: SizedBox(
            width: 148,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: LumaColors.surfaceRaised,
                      borderRadius: BorderRadius.circular(LumaRadii.card),
                    ),
                    child: const SizedBox.expand(),
                  ),
                ),
                const SizedBox(height: 9),
                Container(
                  width: 112,
                  height: 12,
                  decoration: BoxDecoration(
                    color: LumaColors.surfaceRaised,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                const SizedBox(height: 7),
                Container(
                  width: 76,
                  height: 10,
                  decoration: BoxDecoration(
                    color: LumaColors.surface,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _GenreLoadingFooter extends StatelessWidget {
  const _GenreLoadingFooter();

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(vertical: 18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LinearProgressIndicator(
          minHeight: 2,
          color: Theme.of(context).colorScheme.primary,
          backgroundColor: LumaColors.border,
        ),
        SizedBox(height: 10),
        Text(
          'Finding the next tracks for your mix…',
          style: TextStyle(color: LumaColors.muted, fontSize: 12),
        ),
      ],
    ),
  );
}

class _SearchSectionLabel extends StatelessWidget {
  const _SearchSectionLabel({required this.label, this.count});

  final String label;
  final int? count;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 20, 14, 8),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(
              color: LumaColors.ink,
              fontSize: 15,
              fontWeight: FontWeight.w700,
              letterSpacing: -.2,
            ),
          ),
        ),
        if (count != null)
          Text(
            '$count',
            style: const TextStyle(color: LumaColors.muted, fontSize: 11),
          ),
      ],
    ),
  );
}

class _SearchEntityCover extends StatelessWidget {
  const _SearchEntityCover({
    required this.entity,
    required this.circular,
    this.size = 44,
  });

  final SearchEntity entity;
  final bool circular;
  final double size;

  @override
  Widget build(BuildContext context) {
    final pixelSize = (size * MediaQuery.devicePixelRatioOf(context)).round();
    final image = entity.cover.isEmpty
        ? const ColoredBox(
            color: LumaColors.surfaceRaised,
            child: Center(
              child: Icon(Icons.music_note_rounded, color: LumaColors.muted),
            ),
          )
        : Image.network(
            entity.cover,
            fit: BoxFit.cover,
            cacheWidth: pixelSize,
            cacheHeight: pixelSize,
            loadingBuilder: (_, child, progress) => progress == null
                ? child
                : const ColoredBox(color: LumaColors.surfaceRaised),
            errorBuilder: (context, error, stackTrace) => const ColoredBox(
              color: LumaColors.surfaceRaised,
              child: Center(
                child: Icon(Icons.music_note_rounded, color: LumaColors.muted),
              ),
            ),
          );
    return SizedBox.square(
      dimension: size,
      child: circular
          ? ClipOval(child: image)
          : ClipRRect(borderRadius: BorderRadius.circular(4), child: image),
    );
  }
}

class _SearchWelcomePanel extends StatelessWidget {
  const _SearchWelcomePanel();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 22, 14, 12),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: LumaColors.surface,
        borderRadius: BorderRadius.circular(LumaRadii.card),
      ),
      child: const Padding(
        padding: EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.search_rounded, color: LumaColors.muted, size: 20),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Find your next listen',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                  SizedBox(height: 5),
                  Text(
                    'Search songs, artists, and albums. Your recent plays and picks will show up here.',
                    style: TextStyle(
                      color: LumaColors.muted,
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _SearchHintPanel extends StatelessWidget {
  const _SearchHintPanel();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.fromLTRB(14, 12, 14, 4),
    child: Row(
      children: [
        Icon(Icons.search_rounded, color: LumaColors.muted, size: 19),
        SizedBox(width: 10),
        Expanded(
          child: Text(
            'Add a little more to search songs, artists, and albums.',
            style: TextStyle(color: LumaColors.muted, fontSize: 12),
          ),
        ),
      ],
    ),
  );
}

class _SearchLoadingPanel extends StatefulWidget {
  const _SearchLoadingPanel({required this.label});

  final String label;

  @override
  State<_SearchLoadingPanel> createState() => _SearchLoadingPanelState();
}

class _SearchLoadingPanelState extends State<_SearchLoadingPanel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shimmer;

  @override
  void initState() {
    super.initState();
    _shimmer = AnimationController(
      vsync: this,
      duration: LumaMotion.signalCycle,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncMotion());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotion();
  }

  void _syncMotion() {
    if (!mounted) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _shimmer.stop();
      _shimmer.value = .5;
    } else if (!_shimmer.isAnimating) {
      _shimmer.repeat();
    }
  }

  @override
  void dispose() {
    _shimmer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final skeleton = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        const _SearchSectionLabel(label: 'Songs'),
        const _SearchSkeletonRow(featured: true),
        const _SearchSkeletonRow(),
        const _SearchSkeletonRow(),
        const _SearchSectionLabel(label: 'Artists'),
        SizedBox(
          height: 84,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: List.generate(
              5,
              (_) => const Column(
                children: [
                  _SearchSkeletonBlock(width: 48, height: 48, radius: 24),
                  SizedBox(height: 7),
                  _SearchSkeletonBlock(width: 38, height: 7, radius: 4),
                ],
              ),
            ),
          ),
        ),
        const _SearchSectionLabel(label: 'Albums'),
        const _SearchSkeletonRow(),
        const _SearchSkeletonRow(),
      ],
    );
    return Semantics(
      label: widget.label,
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: LumaTokens.of(context).playbackAccent,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    widget.label,
                    style: const TextStyle(
                      color: LumaColors.muted,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
            AnimatedBuilder(
              animation: _shimmer,
              child: ExcludeSemantics(child: skeleton),
              builder: (context, child) => ShaderMask(
                blendMode: BlendMode.srcATop,
                shaderCallback: (bounds) {
                  final edge = -1.35 + _shimmer.value * 2.7;
                  return LinearGradient(
                    begin: Alignment(edge, 0),
                    end: Alignment(edge + 1.2, 0),
                    colors: const [
                      LumaColors.surfaceRaised,
                      LumaColors.border,
                      LumaColors.surfaceRaised,
                    ],
                    stops: const [0, .5, 1],
                  ).createShader(bounds);
                },
                child: child,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SearchSkeletonRow extends StatelessWidget {
  const _SearchSkeletonRow({this.featured = false});

  final bool featured;

  @override
  Widget build(BuildContext context) {
    final coverSize = featured ? 62.0 : 48.0;
    final titleWidth = min(
      featured ? 172.0 : 140.0,
      MediaQuery.sizeOf(context).width * .42,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 5, 14, 9),
      child: Row(
        children: [
          _SearchSkeletonBlock(width: coverSize, height: coverSize, radius: 6),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _SearchSkeletonBlock(width: titleWidth, height: 12, radius: 5),
                const SizedBox(height: 8),
                const _SearchSkeletonBlock(width: 112, height: 8, radius: 4),
              ],
            ),
          ),
          if (!featured) const SizedBox(width: 22),
        ],
      ),
    );
  }
}

class _SearchSkeletonBlock extends StatelessWidget {
  const _SearchSkeletonBlock({
    required this.width,
    required this.height,
    this.radius = 5,
  });

  final double width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: height,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: LumaColors.surfaceRaised,
        borderRadius: BorderRadius.circular(radius),
      ),
    ),
  );
}

class _SearchMessagePanel extends StatelessWidget {
  const _SearchMessagePanel({
    required this.icon,
    required this.title,
    required this.detail,
  });

  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 20, 14, 8),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: LumaColors.surface,
        borderRadius: BorderRadius.circular(LumaRadii.card),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: LumaColors.muted, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    detail,
                    style: const TextStyle(
                      color: LumaColors.muted,
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
