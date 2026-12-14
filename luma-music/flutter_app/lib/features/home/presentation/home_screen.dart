import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:math';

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
import 'package:luma_music_mobile/features/player/domain/lyric_catalog_matcher.dart';
import 'package:luma_music_mobile/features/catalog/domain/offline_track_search.dart';

import '../../../core/models/track.dart';
import '../../update/data/app_update_service.dart';
import '../../update/domain/app_update_policy.dart';
import '../../../core/models/lyric_line.dart';
import '../../../core/models/playlist.dart';
import '../../../core/di/providers.dart';
import '../../../core/layout/window_size_class.dart';
import '../../../core/theme/luma_theme.dart';
import '../../../core/theme/luma_visual_theme.dart';
import '../../../core/theme/artwork_accent.dart';
import '../../account/data/account_repository.dart';
import '../../account/data/profile_sync_repository.dart';
import '../../catalog/data/luma_api.dart';
import '../../catalog/domain/catalog_details.dart';
import '../../catalog/domain/search_fallback_policy.dart';
import '../../catalog/domain/search_result.dart';
import '../../catalog/domain/spotify_catalog.dart';
import '../../catalog/presentation/spotify_artist_screen.dart';
import '../../library/data/library_store.dart';
import '../../library/data/playlist_import_repository.dart';
import '../../library/presentation/track_cover.dart';
import '../../library/presentation/track_row_tile.dart';
import '../../library/presentation/youtube_likes_import_dialog.dart';
import '../../studio/presentation/studio_view.dart';
import 'alphabet_scrubber.dart';
import 'mini_player_bar.dart';
import 'mood_genre_carousel.dart';
import 'home_ui_components.dart';
import 'more_screen.dart';
import 'listen_together_sheet.dart';
import '../../local_audio/data/local_audio_repository.dart';
import '../../offline/application/offline_library_controller.dart';
import '../../player/data/audio_playback_service.dart';
import '../../player/data/listening_room_repository.dart';
import '../../player/domain/listening_room.dart';
import '../../player/domain/listening_room_track_policy.dart';
import '../../player/domain/manual_skip_state.dart';
import '../../player/domain/playback_queue_policy.dart';
import '../../player/domain/queue_track_identity.dart';
import '../../player/domain/queue_refill_request_gate.dart';
import '../../player/domain/queue_cursor.dart';
import '../../player/data/luma_audio_handler.dart';
import '../../player/presentation/now_playing_sheet.dart';
import '../../player/presentation/queue_sheet.dart';
import '../../sharing/data/luma_share_links.dart';

enum _DeviceTrackSort { title, modified, manual }

enum _LibraryTrackSort { collection, title, artist, year, genre, recent }

enum _LibrarySearchWithin { all, artist, year, genre }

enum _PlaylistVisibilityFilter { all, publicOnly, privateOnly }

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
  static const _navBrowse = 0;
  static const _navSearch = 1;
  static const _navLibrary = 3;
  static const _navMore = 4;
  static const _navAlbums = 5;
  static const _navArtists = 6;
  static const _maxOnlineQueueTracks = 150;
  static const _maxLikedQueueTracks = 1000;

  static const _native = MethodChannel('luma/native');
  static const _searchDebounce = Duration(milliseconds: 280);
  static const _searchHints = <String>[
    'Search songs, artists, or albums',
    'Search artists, albums, or moods',
    'Find a song or playlist',
  ];
  final TextEditingController _search = TextEditingController();
  final FocusNode _searchBarFocusNode = FocusNode();
  final GlobalKey _searchTextFieldKey = GlobalKey();
  final ValueNotifier<String> _searchHint = ValueNotifier<String>(
    _searchHints.first,
  );
  final _libraryTrackSearch = TextEditingController();
  final FocusNode _libraryTrackSearchFocusNode = FocusNode();
  bool _librarySearchOpen = false;
  Timer? _librarySearchDebounce;
  late final PageController _pageController = PageController(
    initialPage: _navIndex.clamp(0, 4),
  );
  LumaVisualTheme _visualTheme = LumaVisualTheme.defaults;
  int _visualThemeUpdatedAt = 0;
  _PlaylistVisibilityFilter _playlistVisibilityFilter =
      _PlaylistVisibilityFilter.all;
  List<Track>? _cachedLetterIndexSource;
  LibraryLetterIndex _cachedLetterIndex = LibraryLetterIndex.empty;
  List<Track>? _libraryTrackMetadataSource;
  final Map<
    String,
    ({
      String title,
      String sortKey,
      String letter,
      String artistSortKey,
      String yearSortKey,
      String genreSortKey,
      int yearNumber,
    })
  >
  _libraryTrackMetadata = {};
  List<Track>? _cachedVisibleCollection;
  List<Track>? _cachedVisibleTracks;
  int _cachedVisibleLibraryIndex = -1;
  String? _cachedVisiblePlaylistId;
  String? _cachedVisibleQuery;
  _LibrarySearchWithin? _cachedVisibleSearchWithin;
  _LibraryTrackSort? _cachedVisibleSort;
  _DeviceTrackSort? _cachedVisibleDeviceSort;
  final _exploreScrollController = ScrollController();
  final _libraryScrollController = ScrollController();
  final _libraryScrollViewKey = GlobalKey();
  final _libraryRowsStartKey = GlobalKey();
  double? _libraryRowsStartOffset;
  int? _dragSelectAnchorIndex;
  int? _lastDragSelectIndex;
  bool _searchBarFocused = false;
  bool _libraryScrubCheckQueued = false;
  bool _primingLibraryTrackCache = false;
  final Map<String, GlobalKey> _libraryTrackKeys = {};
  Timer? _searchHintTimer;
  int _searchHintIndex = 0;
  String _lastHapticSearchText = '';
  final _random = Random();
  final Map<String, SearchBundle> _searchSuggestionCache = {};
  final Map<String, Future<SearchBundle>> _searchSuggestionRequests = {};
  String? _cachedGenreArtworkSignature;
  Map<String, List<Track>>? _cachedGenreArtworkMap;
  String? _cachedLocalCandidatesSignature;
  List<Track>? _cachedLocalSearchCandidates;
  final Set<String> _warmedAudioTrackIds = {};
  final Set<String> _warmingAudioTrackIds = {};
  final Set<String> _systemArtworkRequests = {};
  Track? _pendingAudioWarmup;
  bool _audioWarmupRunning = false;
  StreamSubscription<void>? _playerStateSubscription;
  StreamSubscription<PlayerException>? _playerErrorSubscription;
  StreamSubscription<String>? _playbackRecoverySubscription;
  StreamSubscription<Duration>? _playbackPositionSubscription;
  StreamSubscription<Uri>? _appLinkSubscription;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  late final ListeningRoomRepository _listeningRoomRepository;
  final ValueNotifier<ListenTogetherViewState> _listenTogetherView =
      ValueNotifier(const ListenTogetherViewState());
  Timer? _listeningRoomTimer;
  DateTime? _lastListeningRoomParticipantPing;
  bool _listeningRoomRequestInFlight = false;
  bool _listenTogetherSheetOpen = false;
  bool _playerConfigured = false;
  String? _joiningListeningRoomCode;
  DateTime? _lastListeningRoomHostSync;
  Future<void> _librarySaveTail = Future<void>.value();
  bool _libraryLoaded = false;
  bool? _hasNetworkConnectivity;
  String? _connectivitySignature;

  AudioPlaybackService get _playback => ref.read(audioPlaybackServiceProvider);
  LumaAudioHandler get _audioHandler => ref.read(lumaAudioHandlerProvider);
  Set<String> get _playedCatalogTrackIds => _playedTrackIds
      .where((identity) => !isLocalPlayedTrackIdentity(identity))
      .toSet();
  AudioPlayer get _player => _playback.player;
  http.Client get _client => ref.read(httpClientProvider);
  LibraryStore get _libraryStore => ref.read(libraryStoreProvider);
  List<Track> get _offline => switch (ref.read(offlineTracksProvider)) {
    AsyncData(:final value) => value,
    _ => const <Track>[],
  };

  String _baseUrl = '';
  String _message = 'Getting your library ready…';
  String _lastDiscoverQuery = 'popular music';
  String? _activeGenre;
  String? _activeGenreParams;
  List<Track> _genreTracks = [];
  final Map<String, List<Track>> _genrePreviewCache = {};
  bool _genreLoading = false;
  bool _genreCanLoadMore = true;
  int _genrePage = 0;
  int _genreRequestId = 0;
  int _lastGenreAutoLoadCount = -1;
  int _artistRotation = 0;
  bool _surpriseMeLoading = false;
  bool _browseRecentCompact = false;
  bool _uiPreferencesLoaded = false;
  bool _dynamicArtworkColorEnabled = true;
  SeekBarStyle _seekBarStyle = SeekBarStyle.line;
  bool _segmentedCrossfadeEnabled = true;
  int _searchRequestId = 0;
  int _searchSuggestionGeneration = 0;
  String? _activeSuggestionQuery;
  String? _activeSearchQueueQuery;
  bool _isSearchActive = false;
  String _searchResultFilter = 'All';
  Timer? _liveSearchTimer;
  SearchBundle? _liveSuggestionBundle;
  bool _liveSuggestionLoading = false;
  int _navIndex = 0;
  int _libraryIndex = 0;
  final List<int> _navigationHistory = [];
  final List<int> _libraryFilterHistory = [];
  final Set<String> _failedProfileAvatarUrls = <String>{};
  final Set<String> _selectedLibraryTrackIds = {};
  String _libraryTrackQuery = '';
  _LibraryTrackSort _libraryTrackSort = _LibraryTrackSort.collection;
  _LibrarySearchWithin _librarySearchWithin = _LibrarySearchWithin.all;
  bool _loading = true;
  bool _loadingMoreDiscover = false;
  bool _loadingRecommendations = false;
  bool _maintenanceMode = false;
  AppBuildInfo _appBuildInfo = const AppBuildInfo(
    packageName: AppUpdatePolicy.expectedApplicationId,
    versionName: AppUpdateService.fallbackVersionName,
    versionCode: AppUpdateService.fallbackVersionCode,
  );
  AppUpdatePolicy? _updatePolicy;
  int? _dismissedOptionalUpdateVersion;
  bool _updateDownloading = false;
  double _updateDownloadProgress = 0;
  bool _updateDownloadCancelled = false;
  String? _updateErrorMessage;
  bool _updatePermissionNeeded = false;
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
  String? _trackActionsForCurrentId;
  VoidCallback? _closeTrackActionsSheet;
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
  String? _preparingTrackId;
  List<Track> _online = [];
  List<SearchEntity> _searchArtists = [];
  List<SearchEntity> _searchAlbums = [];
  List<Track> _suggestedTracks = [];
  List<Track> _queueRecommendations = [];
  String? _queueRecommendationsKey;
  List<Track> _queue = [];
  int _queueIndex = -1;
  int _playSelectionGeneration = 0;
  Timer? _manualSkipTimer;
  final ManualSkipState _manualSkipState = ManualSkipState();
  int _manualSkipDrainGeneration = 0;
  bool _queueUsesLikedCollection = false;
  bool _queueIsLocalSession = false;
  bool _queueIsFixedSelection = false;
  bool _queueManuallyCleared = false;
  bool _autoPlayEnabled = true;
  int _queueRevision = 0;
  final Set<String> _warmedStreamIds = <String>{};
  final QueueRefillRequestGate<List<Track>> _queuedQueueSuggestions =
      QueueRefillRequestGate<List<Track>>();
  final ValueNotifier<QueueSnapshot> _queueSnapshot =
      ValueNotifier<QueueSnapshot>(
        const QueueSnapshot(
          current: null,
          queue: <Track>[],
          currentIndex: -1,
          recent: <Track>[],
        ),
      );
  final ValueNotifier<int> _playerUiChanges = ValueNotifier(0);
  int _recommendationRequestId = 0;
  Timer? _recommendationRefreshTimer;
  Timer? _maintenanceTimer;
  final Set<String> _playedTrackIds = {};
  final Set<String> _artworkBackfillRequests = {};
  bool _artworkBackfillRunning = false;
  Map<String, int> _dismissedRecommendationAt = {};
  List<Track> _liked = [];
  Set<String> _removedLikedIds = {};
  Map<String, Map<String, dynamic>> _likedChanges = {};
  List<Track> _recent = [];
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
    WidgetsBinding.instance.addObserver(this);
    _searchHintTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (!mounted || _isSearchActive || _search.text.isNotEmpty) {
        return;
      }
      _searchHintIndex = (_searchHintIndex + 1) % _searchHints.length;
      _searchHint.value = _searchHints[_searchHintIndex];
    });
    _exploreScrollController.addListener(_onExploreScroll);
    _watchNetworkConnectivity();
    _audioHandler.bind(
      playback: _playback,
      onPrevious: () => _step(-1),
      onNext: () => _step(1),
    );
    _configurePlayer();
    _boot();
  }

  @override
  void setState(VoidCallback fn) {
    super.setState(() {
      fn();
      // Keep filtering, sorting, normalized title metadata, and A–Z offsets
      // out of build(). List data and library controls change through setState.
      _primeLibraryTrackCaches();
    });
  }

  void _handleSearchBarFocusChange() {
    if (!mounted) return;
    final focused = _searchBarFocusNode.hasFocus;
    if (_searchBarFocused == focused && (_isSearchActive || !focused)) return;
    setState(() {
      _searchBarFocused = focused;
      if (focused) _isSearchActive = true;
    });
  }

  void _watchNetworkConnectivity() {
    final connectivity = Connectivity();
    _connectivitySubscription = connectivity.onConnectivityChanged.listen(
      _applyConnectivityResults,
      onError: (Object _) {},
    );
    unawaited(() async {
      try {
        _applyConnectivityResults(await connectivity.checkConnectivity());
      } catch (_) {
        // Network status only changes artwork presentation and recovery.
      }
    }());
  }

  void _applyConnectivityResults(List<ConnectivityResult> results) {
    if (!mounted) return;
    final available = results.any(
      (result) => result != ConnectivityResult.none,
    );
    final transports =
        results
            .where((result) => result != ConnectivityResult.none)
            .map((result) => result.name)
            .toSet()
            .toList()
          ..sort();
    final signature = transports.join('+');
    final previousSignature = _connectivitySignature;
    _connectivitySignature = signature;
    _playback.updateNetworkAvailability(
      available,
      connectionChanged:
          previousSignature != null && previousSignature != signature,
    );
    final previouslyAvailable = _hasNetworkConnectivity;
    if (previouslyAvailable == available) return;
    setState(() => _hasNetworkConnectivity = available);
    _notifyPlayerUiChanged();
    if (available && previouslyAvailable == false) {
      unawaited(_refreshCloudLibrary());
      final sync = ref.read(profileSyncRepositoryProvider);
      unawaited(sync.flushPending());
      unawaited(sync.flushPendingReports());
      unawaited(sync.flushPendingPlaylistActions());
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _navIndex == _navLibrary && _libraryIndex == 2) {
          unawaited(_backfillDownloadedArtwork());
        }
      });
    }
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
      if (_libraryRowsStartOffset != null) {
        _libraryRowsStartOffset = null;
        if (mounted) setState(() {});
      }
      return;
    }
    final startContext = _libraryRowsStartKey.currentContext;
    if (startContext != null && startContext.mounted) {
      final renderObject = startContext.findRenderObject();
      if (renderObject != null && renderObject.attached) {
        final nextOffset = RenderAbstractViewport.of(renderObject)
            .getOffsetToReveal(renderObject, 0)
            .offset;
        final previousOffset = _libraryRowsStartOffset;
        if (previousOffset == null ||
            (previousOffset - nextOffset).abs() > .5) {
          _libraryRowsStartOffset = nextOffset;
          if (mounted) setState(() {});
        }
      }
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
    _libraryRowsStartOffset = null;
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
    _playbackRecoverySubscription = _playback.recoveryMessages.listen((
      message,
    ) {
      if (!mounted) return;
      setState(() => _message = message);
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
    _cloudProfileId = await ref
        .read(accountRepositoryProvider)
        .activeProfileId();
    await _loadUiPreferences();
    if (!mounted) return;
    final profileSync = ref.read(profileSyncRepositoryProvider);
    profileSync.watchForConnection();
    unawaited(profileSync.flushPendingReports());
    unawaited(profileSync.flushPendingPlaylistActions());
    _playCountDeviceId = await ref.read(accountRepositoryProvider).deviceId();
    await _loadSaved();
    await _maybeShowReleaseNotes();
    ref.read(accountRepositoryProvider).onUpgradeRequired = (payload) {
      final policy = AppUpdatePolicy.fromJson(payload);
      if (!policy.isValidManifest || !mounted) return;
      setState(() => _updatePolicy = policy);
    };
    unawaited(_refreshMaintenanceState());
    unawaited(_checkAppUpdate());
    _maintenanceTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => unawaited(_refreshMaintenanceState()),
    );
    unawaited(_restoreCloudAccount());
    for (var attempt = 0; attempt < 40; attempt++) {
      final port = await _native.invokeMethod<int>('getServerPort') ?? 0;
      if (port > 0) {
        _baseUrl = 'http://127.0.0.1:$port';
        ref.read(lumaApiBaseUrlProvider.notifier).update(_baseUrl);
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
      _visualTheme = _loadVisualThemeFromPrefs(
        preferences,
        profileId: _cloudProfileId,
        allowLegacyMigration: true,
      );
      _dynamicArtworkColorEnabled = _visualTheme.dynamicAlbumAccent;
      _seekBarStyle = switch (_visualTheme.seekbarMode) {
        StudioSeekbarMode.wave => SeekBarStyle.wave,
        StudioSeekbarMode.glow => SeekBarStyle.bars,
        StudioSeekbarMode.clean => SeekBarStyle.line,
      };
      _uiPreferencesLoaded = true;
    });
    if (_visualTheme.playbackRate != 1.0) {
      unawaited(_playback.setSpeed(_visualTheme.playbackRate));
    }
    unawaited(_playback.setEqualizerPreset(_visualTheme.eqPreset));
    unawaited(
      _persistStudioThemeSnapshot(
        _visualTheme,
        _visualThemeUpdatedAt,
        _cloudProfileId,
      ),
    );
    _artworkThemeTrackKey = null;
    _scheduleArtworkThemeUpdate();
  }

  String _studioThemePrefsKey(String? profileId) =>
      'luma-studio-theme-${profileId?.isNotEmpty == true ? profileId : 'device'}';

  LumaVisualTheme _loadVisualThemeFromPrefs(
    SharedPreferences prefs, {
    String? profileId,
    bool allowLegacyMigration = false,
  }) {
    final encoded = prefs.getString(_studioThemePrefsKey(profileId));
    if (encoded != null) {
      try {
        final snapshot = Map<String, dynamic>.from(jsonDecode(encoded) as Map);
        final rawUpdatedAt = snapshot['updatedAt'];
        _visualThemeUpdatedAt = rawUpdatedAt is num
            ? rawUpdatedAt.toInt().clamp(0, 9999999999999).toInt()
            : 0;
        return LumaVisualTheme.fromJson(snapshot);
      } catch (_) {
        // Fall back to the legacy preference keys and recover on the next save.
      }
    }
    _visualThemeUpdatedAt = 0;
    if (!allowLegacyMigration) return LumaVisualTheme.defaults;
    final surfaceName = prefs.getString('luma-studio-surface');
    final finishName = prefs.getString('luma-studio-finish');
    final frameName = prefs.getString('luma-studio-frame');
    final cornersName = prefs.getString('luma-studio-corners');
    final glowName = prefs.getString('luma-studio-glow');
    final seekbarName = prefs.getString('luma-studio-seekbar');
    final rowDensityName = prefs.getString('luma-studio-row-density');
    final eqName = prefs.getString('luma-studio-eq');
    final accentValue = prefs.getInt('luma-studio-accent');
    final dynamicAccent =
        prefs.getBool('luma-ui-dynamic-artwork-color') ?? true;
    final rate = prefs.getDouble('luma-studio-rate') ?? 1.0;

    return LumaVisualTheme(
      surfaceTheme: SurfaceTheme.values.firstWhere(
        (v) => v.name == surfaceName,
        orElse: () => SurfaceTheme.obsidian,
      ),
      cardFinish: CardFinish.values.firstWhere(
        (v) => v.name == finishName,
        orElse: () => CardFinish.matte,
      ),
      coverFrame: CoverFrameStyle.values.firstWhere(
        (v) => v.name == frameName,
        orElse: () => CoverFrameStyle.rounded,
      ),
      cornerStyle: CornerStyle.values.firstWhere(
        (v) => v.name == cornersName,
        orElse: () => CornerStyle.soft,
      ),
      glowLevel: GlowLevel.values.firstWhere(
        (v) => v.name == glowName,
        orElse: () => GlowLevel.subtle,
      ),
      seekbarMode: StudioSeekbarMode.values.firstWhere(
        (v) => v.name == seekbarName,
        orElse: () => StudioSeekbarMode.wave,
      ),
      rowDensity: StudioRowDensity.values.firstWhere(
        (v) => v.name == rowDensityName,
        orElse: () => StudioRowDensity.standard,
      ),
      eqPreset: LumaEqPreset.values.firstWhere(
        (v) => v.name == eqName,
        orElse: () => LumaEqPreset.balanced,
      ),
      playbackRate: rate,
      customAccent: accentValue != null ? Color(accentValue) : LumaColors.lime,
      dynamicAlbumAccent: dynamicAccent,
    );
  }

  Future<Map<String, dynamic>> _readStudioThemeSnapshot(
    String? profileId,
  ) async {
    final preferences = await SharedPreferences.getInstance();
    final encoded = preferences.getString(_studioThemePrefsKey(profileId));
    if (encoded != null) {
      try {
        return Map<String, dynamic>.from(jsonDecode(encoded) as Map);
      } catch (_) {
        // Treat a damaged local value as an uncustomized theme.
      }
    }
    return {...LumaVisualTheme.defaults.toJson(), 'updatedAt': 0};
  }

  Future<void> _persistStudioThemeSnapshot(
    LumaVisualTheme theme,
    int updatedAt,
    String? profileId,
  ) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      _studioThemePrefsKey(profileId),
      jsonEncode({...theme.toJson(), 'updatedAt': updatedAt}),
    );
  }

  Future<void> _activateLocalStudioTheme(String? profileId) async {
    final snapshot = await _readStudioThemeSnapshot(profileId);
    _applyStudioThemeSnapshot(snapshot, persist: false);
  }

  void _applyStudioThemeSnapshot(
    Map<String, dynamic>? snapshot, {
    bool persist = true,
  }) {
    if (snapshot == null) return;
    final next = LumaVisualTheme.fromJson(snapshot);
    final rawUpdatedAt = snapshot['updatedAt'];
    final updatedAt = rawUpdatedAt is num
        ? rawUpdatedAt.toInt().clamp(0, 9999999999999).toInt()
        : 0;
    final changed =
        jsonEncode(next.toJson()) != jsonEncode(_visualTheme.toJson()) ||
        updatedAt != _visualThemeUpdatedAt;
    if (!changed) return;
    final previousRate = _visualTheme.playbackRate;
    final previousEq = _visualTheme.eqPreset;
    final previousDynamic = _visualTheme.dynamicAlbumAccent;
    setState(() {
      _visualTheme = next;
      _visualThemeUpdatedAt = updatedAt;
      _dynamicArtworkColorEnabled = next.dynamicAlbumAccent;
      _seekBarStyle = switch (next.seekbarMode) {
        StudioSeekbarMode.wave => SeekBarStyle.wave,
        StudioSeekbarMode.glow => SeekBarStyle.bars,
        StudioSeekbarMode.clean => SeekBarStyle.line,
      };
    });
    if (previousRate != next.playbackRate) {
      unawaited(_playback.setSpeed(next.playbackRate));
    }
    if (previousEq != next.eqPreset) {
      unawaited(_playback.setEqualizerPreset(next.eqPreset));
    }
    if (previousDynamic != next.dynamicAlbumAccent ||
        !next.dynamicAlbumAccent) {
      _artworkThemeTrackKey = null;
      _scheduleArtworkThemeUpdate();
    }
    if (persist) {
      unawaited(_persistStudioThemeSnapshot(next, updatedAt, _cloudProfileId));
    }
  }

  Future<void> _setVisualTheme(LumaVisualTheme next) async {
    final prevRate = _visualTheme.playbackRate;
    final prevEqPreset = _visualTheme.eqPreset;
    final prevDynamic = _visualTheme.dynamicAlbumAccent;
    final nextSeekBarStyle = switch (next.seekbarMode) {
      StudioSeekbarMode.wave => SeekBarStyle.wave,
      StudioSeekbarMode.glow => SeekBarStyle.bars,
      StudioSeekbarMode.clean => SeekBarStyle.line,
    };
    setState(() {
      _visualTheme = next;
      _visualThemeUpdatedAt = DateTime.now().millisecondsSinceEpoch;
      _dynamicArtworkColorEnabled = next.dynamicAlbumAccent;
      _seekBarStyle = nextSeekBarStyle;
    });
    if (prevRate != next.playbackRate) {
      unawaited(_playback.setSpeed(next.playbackRate));
    }
    if (prevEqPreset != next.eqPreset) {
      unawaited(_playback.setEqualizerPreset(next.eqPreset));
    }
    if (prevDynamic != next.dynamicAlbumAccent || !next.dynamicAlbumAccent) {
      _artworkThemeTrackKey = null;
      _scheduleArtworkThemeUpdate();
    }
    final profileId = _cloudProfileId;
    await _persistStudioThemeSnapshot(next, _visualThemeUpdatedAt, profileId);
    if (_libraryLoaded && profileId == _cloudProfileId) {
      await _saveLibrary();
    }
  }

  Future<void> _setDynamicArtworkColorEnabled(bool enabled) =>
      _setVisualTheme(_visualTheme.copyWith(dynamicAlbumAccent: enabled));

  Future<void> _setSeekBarStyle(SeekBarStyle style) => _setVisualTheme(
    _visualTheme.copyWith(
      seekbarMode: switch (style) {
        SeekBarStyle.wave => StudioSeekbarMode.wave,
        SeekBarStyle.bars => StudioSeekbarMode.glow,
        SeekBarStyle.line => StudioSeekbarMode.clean,
      },
    ),
  );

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
    if (value != _lastHapticSearchText) {
      _lastHapticSearchText = value;
      if (value.isNotEmpty) unawaited(HapticFeedback.lightImpact());
    }
    _liveSearchTimer?.cancel();
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _isSearchActive = true;
        _liveSuggestionBundle = null;
        _liveSuggestionLoading = false;
        _online = const [];
        _searchArtists = const [];
        _searchAlbums = const [];
        _loading = false;
        _message = '';
      });
      return;
    }
    setState(() {
      _isSearchActive = true;
      if (trimmed.length >= 2) _liveSuggestionLoading = true;
    });
    if (trimmed.length < 2) return;
    final generation = ++_searchSuggestionGeneration;
    _liveSearchTimer = Timer(const Duration(milliseconds: 200), () async {
      final bundle = await _searchSuggestions(trimmed, generation);
      if (!mounted || _search.text.trim() != trimmed) return;
      setState(() {
        _liveSuggestionBundle = bundle;
        _liveSuggestionLoading = false;
      });
      if (bundle.tracks.isNotEmpty) {
        _warmTracksForFastStart(bundle.tracks, limit: 2);
      }
    });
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

  UpdateEvaluation get _updateEvaluation => evaluateUpdatePolicy(
    policy: _updatePolicy,
    currentVersionCode: _appBuildInfo.versionCode,
    isOffline: _hasNetworkConnectivity == false,
  );

  Future<void> _checkAppUpdate({bool manual = false}) async {
    final accountRepo = ref.read(accountRepositoryProvider);
    final service = AppUpdateService(
      _client,
      serverOrigin: accountRepo.serverOrigin,
    );
    final buildInfo = await service.readBuildInfo();
    accountRepo.setAppVersionCode(buildInfo.versionCode);
    final cached = await service.readCachedPolicy();
    if (mounted) {
      setState(() {
        _appBuildInfo = buildInfo;
        _updatePolicy ??= cached;
      });
    }
    if (_hasNetworkConnectivity == false) {
      if (manual && mounted) {
        _showFeedback('Offline: downloaded and local music remain available.');
      }
      return;
    }
    try {
      final fresh = await service.fetchPolicy();
      if (!mounted) return;
      setState(() {
        _updatePolicy = fresh;
        _updateErrorMessage = null;
      });
      if (manual) {
        final eval = evaluateUpdatePolicy(
          policy: fresh,
          currentVersionCode: buildInfo.versionCode,
          isOffline: false,
        );
        if (eval.status == UpdateStatus.upToDate) {
          _showFeedback(
            'Luma ${buildInfo.versionName} (${buildInfo.versionCode}) is up to date.',
          );
        }
      }
    } catch (error) {
      if (manual && mounted) {
        _showFeedback('Could not check for updates right now.');
      }
    }
  }

  Future<void> _startAppUpdateDownload() async {
    final policy = _updatePolicy;
    if (policy == null || _updateDownloading) return;
    final service = AppUpdateService(
      _client,
      serverOrigin: ref.read(accountRepositoryProvider).serverOrigin,
    );
    setState(() {
      _updateDownloading = true;
      _updateDownloadProgress = 0;
      _updateDownloadCancelled = false;
      _updateErrorMessage = null;
      _updatePermissionNeeded = false;
    });
    try {
      final file = await service.downloadAndVerifyApk(
        policy,
        onProgress: (progress) {
          if (mounted) setState(() => _updateDownloadProgress = progress);
        },
        isCancelled: () => _updateDownloadCancelled,
      );
      final outcome = await service.triggerInstall(file);
      if (!mounted) return;
      if (outcome == AppUpdateInstallOutcome.permissionRequired) {
        setState(() => _updatePermissionNeeded = true);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _updateErrorMessage = '$error');
    } finally {
      if (mounted) setState(() => _updateDownloading = false);
    }
  }

  Widget _buildUpdateBanner({required bool mandatory}) {
    final eval = _updateEvaluation;
    final policy = eval.policy;
    if (policy == null) return const SizedBox.shrink();
    if (!mandatory &&
        eval.status != UpdateStatus.optionalUpdate &&
        !eval.isCriticalSecurity) {
      return const SizedBox.shrink();
    }
    if (!mandatory &&
        _dismissedOptionalUpdateVersion == policy.latestVersionCode &&
        !eval.isCriticalSecurity) {
      return const SizedBox.shrink();
    }
    final tokens = LumaTokens.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: LumaColors.border, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  mandatory
                      ? 'Update required for online music'
                      : eval.isCriticalSecurity
                          ? 'Critical security update available'
                          : 'Update available · v${policy.latestVersionName}',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: LumaColors.ink,
                  ),
                ),
              ),
              if (!mandatory && !eval.isCriticalSecurity)
                IconButton(
                  tooltip: 'Dismiss',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(
                    () => _dismissedOptionalUpdateVersion =
                        policy.latestVersionCode,
                  ),
                  icon: const Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: LumaColors.muted,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            mandatory
                ? 'Your app (v${_appBuildInfo.versionName}) is below the minimum supported version (${policy.minimumSupportedVersionCode}). Downloaded and local songs remain playable offline.'
                : policy.releaseNotes.isNotEmpty
                    ? policy.releaseNotes
                    : 'Install v${policy.latestVersionName} (${policy.latestVersionCode}) for the latest fixes.',
            style: const TextStyle(color: LumaColors.muted, fontSize: 12.5),
          ),
          if (_updateDownloading) ...[
            const SizedBox(height: 10),
            LinearProgressIndicator(
              value: _updateDownloadProgress > 0
                  ? _updateDownloadProgress
                  : null,
              minHeight: 3,
              color: LumaColors.ink,
              backgroundColor: tokens.surfaceRaised,
            ),
          ],
          if (_updateErrorMessage != null) ...[
            const SizedBox(height: 8),
            Text(
              _updateErrorMessage!,
              style: const TextStyle(color: Color(0xFFF87171), fontSize: 12),
            ),
          ],
          if (_updatePermissionNeeded) ...[
            const SizedBox(height: 8),
            const Text(
              'Allow "Install unknown apps" for Luma Music in Android Settings, then tap Update Luma again.',
              style: TextStyle(color: LumaColors.muted, fontSize: 12),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (policy.hasValidDownloadSource)
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: LumaColors.ink,
                    foregroundColor: LumaColors.background,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                  onPressed: _updateDownloading
                      ? null
                      : () => unawaited(_startAppUpdateDownload()),
                  child: Text(
                    _updateDownloading ? 'Downloading…' : 'Update Luma',
                  ),
                ),
              if (_updateDownloading)
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: LumaColors.ink,
                    side: const BorderSide(color: LumaColors.border),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                  onPressed: () =>
                      setState(() => _updateDownloadCancelled = true),
                  child: const Text('Cancel'),
                ),
              if (_updatePermissionNeeded)
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: LumaColors.ink,
                    side: const BorderSide(color: LumaColors.border),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                  onPressed: () => unawaited(
                    AppUpdateService(
                      _client,
                      serverOrigin:
                          ref.read(accountRepositoryProvider).serverOrigin,
                    ).openUnknownSourcesSettings(),
                  ),
                  child: const Text('Open Settings'),
                ),
              if (mandatory)
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: LumaColors.ink,
                    side: const BorderSide(color: LumaColors.border),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                  onPressed: () {
                    setState(() {
                      _libraryIndex = 2;
                      _selectedPlaylistId = null;
                    });
                    _changeNav(_navLibrary);
                  },
                  child: const Text('Listen to Downloads'),
                ),
            ],
          ),
        ],
      ),
    );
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
    _recentSearches = snapshot.recentSearches;
    _listeningHistory = snapshot.listeningHistory;
    _profileName = snapshot.profileName;
    _profileAvatar = snapshot.profileAvatar;
    _profileAccent = snapshot.profileAccent;
    _publicProfileEnabled = snapshot.publicProfileEnabled;
    _dismissedRecommendationAt = Map.of(snapshot.dismissedRecommendationAt);
    _pruneDismissedRecommendations();
    _playedTrackIds.addAll(_recent.map(playedTrackIdentity));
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
    if (!snapshot.queueManuallyCleared && restoredCurrent?.source == 'device') {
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
    } else if (!snapshot.queueManuallyCleared && restoredCurrent != null) {
      restoredQueue.removeWhere((track) => track.source == 'device');
      final seenRestore = <String>{};
      restoredQueue = [
        for (final track in restoredQueue)
          if (seenRestore.add(_queueDedupeKey(track))) track,
      ];
      final currentDedupe = _queueDedupeKey(restoredCurrent);
      final existingIdx = restoredQueue.indexWhere(
        (track) => _queueDedupeKey(track) == currentDedupe,
      );
      if (existingIdx >= 0) {
        restoredQueue[existingIdx] = restoredCurrent;
      } else {
        final insertion = snapshot.queueIndex.clamp(0, restoredQueue.length);
        restoredQueue.insert(insertion, restoredCurrent);
      }
    }
    _queue = restoredQueue;
    _queueUsesLikedCollection = snapshot.queueIsLikedCollection;
    _queueIsFixedSelection = snapshot.queueIsFixedSelection;
    _queueIsLocalSession = restoredCurrent != null &&
        (restoredCurrent.source == 'device' ||
            restoredCurrent.id.startsWith('local:'));
    _queueManuallyCleared = snapshot.queueManuallyCleared;
    _assignCurrentTrack(restoredCurrent);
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
      final upcomingAfterRestore = _current == null || _queueIndex < 0
          ? 0
          : _queue.length - _queueIndex - 1;
      if (!_queueManuallyCleared && _current != null && upcomingAfterRestore <= 0) {
        _queueIsFixedSelection = false;
        _queueUsesLikedCollection = false;
        if (_current!.isLocal) _ensureLocalQueueBuffer();
        if (_baseUrl.isNotEmpty) unawaited(_ensureQueueBuffer());
      }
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
    final queueIsLikedCollection = _queueUsesLikedCollection;
    final queueIsFixedSelection = _queueIsFixedSelection;
    final queueManuallyCleared = _queueManuallyCleared;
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
        queueIsLikedCollection: queueIsLikedCollection,
        queueIsFixedSelection: queueIsFixedSelection,
        queueManuallyCleared: queueManuallyCleared,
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
    queueIsLikedCollection: _queueUsesLikedCollection,
    queueIsFixedSelection: _queueIsFixedSelection,
    queueManuallyCleared: _queueManuallyCleared,
    volume: _volume,
    profileName: _profileName,
    profileAccent: _profileAccent,
    publicProfileEnabled: _publicProfileEnabled,
    profileEmail: _googleAccount?.email,
    profileAvatar: _profileAvatar,
    current: _current,
    visualTheme: {..._visualTheme.toJson(), 'updatedAt': _visualThemeUpdatedAt},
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
      final identity = listeningTrackIdentity(track);
      if (identity.isNotEmpty) byId.putIfAbsent(identity, () => track);
    }
    for (final track in fallback) {
      final identity = listeningTrackIdentity(track);
      if (identity.isNotEmpty) byId.putIfAbsent(identity, () => track);
    }
    return byId.values.take(100).toList();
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
          !_queueManuallyCleared &&
          (queue.isNotEmpty || snapshot.containsKey('upNext'))) {
        _queue = List<Track>.of(queue);
        _queueIndex = _restoredQueueIndex(queue, cloudQueueIndex, cloudCurrent);
        _queueUsesLikedCollection = snapshot['queueIsLikedCollection'] == true;
        _queueIsFixedSelection = snapshot['queueIsFixedSelection'] == true;
        _queueManuallyCleared = snapshot['queueManuallyCleared'] == true;
      }
      if (!localPlaybackActive &&
          _current == null &&
          cloudCurrent != null &&
          !cloudCurrent.isLocal) {
        _assignCurrentTrack(cloudCurrent);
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
      _playedTrackIds.addAll(_recent.map(playedTrackIdentity));
    });
    if (_baseUrl.isNotEmpty) {
      unawaited(_ensureQueueBuffer());
    }
    unawaited(_playback.setVolume(_volume));
    _applyStudioThemeSnapshot(
      snapshot['visualTheme'] is Map
          ? Map<String, dynamic>.from(snapshot['visualTheme'] as Map)
          : null,
    );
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
          oldProfileId != null &&
          previousOwner == session.email.toLowerCase() &&
          (session.profileId == null || session.profileId == oldProfileId);
      final ownerChanged =
          (previousOwner != null &&
              previousOwner != session.email.toLowerCase()) ||
          (oldProfileId != null &&
              session.profileId != null &&
              oldProfileId != session.profileId);
      // A Google account may already have a Luma listener created on the web
      // or another device. Its server-owned profile is authoritative even
      // when this device was last using a different Google account.
      var profileId =
          session.profileId ??
          (sameSavedProfile
              ? oldProfileId
              : ownerChanged
              ? _newListenerId()
              : oldProfileId);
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
      await _activateLocalStudioTheme(profileId);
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
      if (_hasNetworkConnectivity != false &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        unawaited(_refreshCloudLibrary());
        unawaited(ref.read(profileSyncRepositoryProvider).flushPending());
      }
    });
  }

  Future<void> _refreshCloudLibrary() async {
    final profileId = _cloudProfileId;
    if (_hasNetworkConnectivity == false ||
        _cloudRefreshBusy ||
        profileId == null ||
        _googleAccount == null) {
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
          oldProfileId != null &&
          previousOwner == session.email.toLowerCase() &&
          (session.profileId == null || session.profileId == oldProfileId);
      final ownerChanged =
          (previousOwner != null &&
              previousOwner != session.email.toLowerCase()) ||
          (oldProfileId != null &&
              session.profileId != null &&
              oldProfileId != session.profileId);
      // Prefer the selected Google account's existing Luma listener. Only
      // create a fresh listener when that Google account has none; otherwise
      // switching from another account would create a duplicate and then fail
      // the server's ownership check.
      var requestedProfileId =
          session.profileId ??
          (sameSavedProfile
              ? oldProfileId
              : ownerChanged
              ? _newListenerId()
              : oldProfileId);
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
      await _activateLocalStudioTheme(profileId);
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
            : error is AccountRepositoryException
            ? error.message
            : error is SocketException
            ? 'This phone could not reach Luma. Check its internet or Tailscale connection and try again.'
            : error is TimeoutException
            ? 'Connecting to Google or Luma timed out. Check the connection and try again.'
            : 'Google sign-in stopped unexpectedly (${error.runtimeType}). Try again; if it repeats, share this error type.';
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
      final localVisualTheme = await _readStudioThemeSnapshot(profileId);
      final merged = mergeProfileSnapshots(
        _localSnapshotFrom(snapshot, visualTheme: localVisualTheme),
        cloud,
      );
      if (!mounted) return;

      await account.setActiveProfileId(
        profileId,
        ownerEmail: _googleAccount?.email,
      );
      if (!mounted) return;
      _cloudProfileId = profileId;
      setState(() {
        _genrePreviewCache.clear();
        _liked = snapshot.liked;
        _removedLikedIds = snapshot.removedLikedIds;
        _likedChanges = snapshot.likedChanges;
        _recent = _recentFromHistory(
          snapshot.listeningHistory,
          snapshot.recent,
        );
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
        _queueUsesLikedCollection = snapshot.queueIsLikedCollection;
        _queueIsFixedSelection = snapshot.queueIsFixedSelection;
        _queueManuallyCleared = snapshot.queueManuallyCleared;
        _assignCurrentTrack(snapshot.current);
        _queueIndex = _restoredQueueIndex(
          snapshot.queue,
          snapshot.queueIndex,
          snapshot.current,
        );
        _playedTrackIds
          ..clear()
          ..addAll(snapshot.playedIds)
          ..addAll(_recent.map(playedTrackIdentity));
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
      _recentSearches = snapshot.recentSearches;
      _listeningHistory = snapshot.listeningHistory;
      _dismissedRecommendationAt = Map.of(snapshot.dismissedRecommendationAt);
      _pruneDismissedRecommendations();
      _profileName = snapshot.profileName;
      _profileAvatar = snapshot.profileAvatar;
      _profileAccent = snapshot.profileAccent;
      _playlists = snapshot.playlists;
      _queue = snapshot.queue;
      _queueUsesLikedCollection = snapshot.queueIsLikedCollection;
      _queueIsFixedSelection = snapshot.queueIsFixedSelection;
      _queueManuallyCleared = snapshot.queueManuallyCleared;
      _assignCurrentTrack(snapshot.current);
      _queueIndex = _restoredQueueIndex(
        snapshot.queue,
        snapshot.queueIndex,
        snapshot.current,
      );
      _playedTrackIds
        ..clear()
        ..addAll(snapshot.playedIds)
        ..addAll(_recent.map(playedTrackIdentity));
      _volume = snapshot.volume;
    });
    await _activateLocalStudioTheme(profileId);
    await _playback.setVolume(_volume);
  }

  Map<String, dynamic> _localSnapshotFrom(
    LibrarySnapshot snapshot, {
    Map<String, dynamic>? visualTheme,
  }) => ProfileSyncRepository.libraryPayload(
    liked: snapshot.liked,
    removedLikedIds: snapshot.removedLikedIds,
    likedChanges: snapshot.likedChanges,
    recent: snapshot.recent,
    playlists: snapshot.playlists,
    removedPlaylistIds: snapshot.removedPlaylistIds,
    listeningHistory: snapshot.listeningHistory,
    queue: snapshot.queue,
    queueIndex: snapshot.queueIndex,
    queueIsLikedCollection: snapshot.queueIsLikedCollection,
    queueIsFixedSelection: snapshot.queueIsFixedSelection,
    queueManuallyCleared: snapshot.queueManuallyCleared,
    volume: snapshot.volume,
    profileName: snapshot.profileName,
    profileAccent: snapshot.profileAccent,
    profileAvatar: snapshot.profileAvatar,
    current: snapshot.current,
    publicProfileEnabled: snapshot.publicProfileEnabled,
    visualTheme: visualTheme,
  );

  Future<void> _searchOnline(String query) async {
    if (_maintenanceMode) {
      if (mounted) setState(() => _message = _maintenanceMessage);
      return;
    }
    if (query.trim().isEmpty) return;
    _genreRequestId++;
    final requestId = ++_searchRequestId;
    if (_baseUrl.isEmpty || _hasNetworkConnectivity == false) {
      _showOfflineSearchResults(query, requestId);
      return;
    }
    final queryKey = query.trim().toLowerCase();
    final cachedSuggestion = _searchSuggestionCache[queryKey];
    final pendingSuggestion = cachedSuggestion == null
        ? _searchSuggestions(query, _searchSuggestionGeneration)
        : null;
    setState(() {
      _activeGenre = null;
      _activeGenreParams = null;
      _genreTracks = const [];
      _genreLoading = false;
      _loading = true;
      _message = 'Searching the catalog…';
      // Do not leave results from a previous query visible while this one loads.
      _online = cachedSuggestion?.tracks ?? const [];
      _searchArtists = const [];
      _searchAlbums = const [];
    });
      if (cachedSuggestion == null && pendingSuggestion != null) {
        unawaited(
          pendingSuggestion
              .then((suggestions) {
                if (!mounted ||
                    requestId != _searchRequestId ||
                  (suggestions.tracks.isEmpty &&
                      suggestions.artists.isEmpty &&
                      suggestions.albums.isEmpty)) {
                  return;
                }
                setState(() {
                  _online = mergePreferredSearchTracks(
                    preferred: suggestions.tracks,
                    catalog: _online,
                  );
                _searchArtists = mergePreferredSearchEntities(
                  preferred: suggestions.artists,
                  catalog: _searchArtists,
                );
                _searchAlbums = mergePreferredSearchEntities(
                  preferred: suggestions.albums,
                  catalog: _searchAlbums,
                );
                _loading = false;
                _message = '';
                });
              })
              .then<void>((_) {}, onError: (Object _, StackTrace _) {}),
        );
      }
    try {
      final bundle = await LumaApi(
        _client,
        _baseUrl,
      ).searchBundle(query, timeout: const Duration(seconds: 45));
      var resolvedSuggestion = cachedSuggestion;
      if (resolvedSuggestion == null && pendingSuggestion != null) {
        try {
          resolvedSuggestion = await pendingSuggestion.timeout(
            const Duration(seconds: 2),
          );
        } on TimeoutException {
          // The full catalog still renders; a late typeahead response merges
          // its better-ranked matches into these results when it arrives.
        }
      }
      if (!mounted || requestId != _searchRequestId) return;
      final preferredBundle =
          _searchSuggestionCache[queryKey] ?? resolvedSuggestion;
      final preferredTracks = preferredBundle?.tracks ?? const <Track>[];
      setState(() {
        _lastDiscoverQuery = query.trim();
        _online = mergePreferredSearchTracks(
          preferred: preferredTracks,
          catalog: bundle.tracks,
        );
        _searchArtists = mergePreferredSearchEntities(
          preferred: preferredBundle?.artists ?? const <SearchEntity>[],
          catalog: bundle.artists,
        );
        _searchAlbums = mergePreferredSearchEntities(
          preferred: preferredBundle?.albums ?? const <SearchEntity>[],
          catalog: bundle.albums,
        );
        _loading = false;
        _message =
            preferredTracks.isEmpty &&
                bundle.tracks.isEmpty &&
                bundle.artists.isEmpty &&
                bundle.albums.isEmpty
            ? 'No close matches for “$query”. Try a shorter title or artist name.'
            : '';
      });
      _warmTracksForFastStart(_online, limit: 2);
    } catch (_) {
      final quickMatches = await resolveSearchFallback(
        cached: cachedSuggestion,
        pending: pendingSuggestion,
      );
      if (!mounted || requestId != _searchRequestId) return;
      if (quickMatches != null &&
          (quickMatches.tracks.isNotEmpty ||
              quickMatches.artists.isNotEmpty ||
              quickMatches.albums.isNotEmpty)) {
        final fallbackBundle = quickMatches;
        final hasOnlineMatches = fallbackBundle.tracks.any(
          (track) => !track.isLocal,
        );
        setState(() {
          _lastDiscoverQuery = query.trim();
          _online = fallbackBundle.tracks;
          _searchArtists = fallbackBundle.artists;
          _searchAlbums = fallbackBundle.albums;
          _loading = false;
          _message = hasOnlineMatches
              ? 'Full results are unavailable. Showing the quick matches.'
              : 'The online catalog is unavailable. Showing local matches.';
        });
        return;
      }
      _showOfflineSearchResults(query, requestId);
    }
  }

  void _showOfflineSearchResults(String query, int requestId) {
    if (!mounted || requestId != _searchRequestId) return;
    final candidates = <Track>[
      ..._offline,
      if (_deviceLoaded) ..._device,
      ..._liked.where((track) => track.isLocal),
      if (_current?.isLocal == true) _current!,
    ];
    final localMatches = OfflineTrackSearch.search(
      query: query,
      candidates: candidates,
    );
    final connectionLabel = _baseUrl.isEmpty
        ? 'Luma is unavailable.'
        : 'The online catalog is unavailable.';
    setState(() {
      _activeGenre = null;
      _activeGenreParams = null;
      _genreTracks = const [];
      _genreLoading = false;
      _loading = false;
      _online = localMatches;
      _searchArtists = const [];
      _searchAlbums = const [];
      _message = localMatches.isEmpty
          ? 'You’re offline. No downloaded or on-device songs match “${query.trim()}”.'
          : '$connectionLabel Showing local matches only.';
    });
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
      if (!track.isLocal ||
          (_current != null &&
              _queueTrackKey(track) == _queueTrackKey(_current!))) {
        continue;
      }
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
    if (current == null) return _tasteSeedTracks;
    final hasOnlineId = current.id.length == 11;
    if (current.isLocal && !hasOnlineId) return _tasteSeedTracks;

    if (!_queueIsLocalSession && _isCatalogTrack(current)) {
      return [current];
    }
    if (_activeSearchQueueQuery != null ||
        _queue.any((track) => !track.isLocal)) {
      return [current];
    }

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
    if ((_navIndex == 1 && _search.text.trim().isNotEmpty) ||
        _activeSearchQueueQuery != null) {
      if (_current != null && _current!.id.length == 11) {
        return [_current!];
      }
      final bestMatch = _online
          .where((track) => track.id.length == 11)
          .firstOrNull;
      if (bestMatch != null) return [bestMatch];
    }
    return _queueSeedTracks;
  }

  String get _queueRecommendationContext {
    final current = _current;
    if (current == null) return 'Picked from your listening';
    if (_queueUsesLikedCollection) return 'Your liked songs';
    if (_activeSearchQueueQuery != null) {
      return 'Related to “$_activeSearchQueueQuery”';
    }
    if (current.source == 'offline') return 'From your Luma downloads';
    if (current.isLocal) return 'From this device';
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
    'hip hop' ||
    'hiphop' ||
    'rap' => const ['hip hop', 'hip-hop', 'hiphop', 'rap'],
    'k pop' || 'kpop' => const ['k pop', 'k-pop', 'kpop', 'korean pop'],
    'reggaeton' => const ['reggaeton', 'reggaetón', 'latin urban', 'urbano'],
    'afrobeats' || 'afrobeat' => const ['afrobeats', 'afrobeat', 'afro pop'],
    'electronic' => const ['electronic', 'electronica', 'dance'],
    'chill' => const ['chill', 'relax'],
    'workout' => const ['workout', 'fitness', 'gym'],
    'soundtracks' ||
    'soundtrack' => const ['soundtrack', 'film score', 'movie soundtrack'],
    'throwbacks' ||
    'throwback' => const ['throwback', 'oldies', 'classic hits'],
    final key => [key],
  };

  List<Track> _genreArtworkPool() {
    final ids = <String>{};
    final covers = <String>{};
    final pool = <Track>[];
    for (final track in [
      ..._recent,
      ..._suggestedTracks,
      ..._liked,
      ..._offline,
      ..._online,
      ?_current,
    ]) {
      final id = track.id.trim();
      final cover = track.cover.trim();
      if (cover.isEmpty) continue;
      if ((id.isNotEmpty && !ids.add(id)) || !covers.add(cover)) continue;
      pool.add(track);
    }
    return pool;
  }

  List<Track> _firstGenreCovers(Iterable<Track> tracks) {
    final ids = <String>{};
    final covers = <String>{};
    return tracks
        .where((track) {
          final id = track.id.trim();
          final cover = track.cover.trim();
          return cover.isNotEmpty &&
              (id.isEmpty || ids.add(id)) &&
              covers.add(cover);
        })
        .take(2)
        .toList(growable: false);
  }

  bool _trackMatchesGenre(Track track, String genre) {
    final trackGenre = _genreKey(track.genre);
    if (trackGenre.isEmpty) return false;
    return _genreAliases(genre)
        .map(_genreKey)
        .any(
          (alias) =>
              alias.isNotEmpty &&
              (trackGenre == alias || trackGenre.contains(alias)),
        );
  }

  Map<String, List<Track>> _genreArtworkSelections(
    Iterable<String> genreNames,
  ) {
    final names = genreNames.toList(growable: false);
    final signature =
        '${names.length}:${_recent.length}:${_recent.firstOrNull?.id ?? ''}:${_suggestedTracks.length}:${_liked.length}:${_offline.length}:${_online.length}:${_current?.id ?? ''}:${_genrePreviewCache.length}';
    final cachedMap = _cachedGenreArtworkMap;
    if (_cachedGenreArtworkSignature == signature &&
        cachedMap != null &&
        names.every(cachedMap.containsKey)) {
      return cachedMap;
    }
    final pool = _genreArtworkPool();
    final usedCovers = <String>{};
    final selections = <String, List<Track>>{};

    // Reserve genre-specific artwork before assigning generic fallback covers.
    // That way a Latin-tagged current track can never be consumed by Pop's
    // fallback just because Pop is the first tile in the row.
    for (final genre in names) {
      final selected = <Track>[];
      final cached = _genrePreviewCache[genre] ?? const <Track>[];
      final candidates = cached.isNotEmpty
          ? cached
          : pool.where((track) => _trackMatchesGenre(track, genre));
      for (final track in candidates) {
        if (selected.length >= 2) break;
        final cover = track.cover.trim();
        if (cover.isNotEmpty && usedCovers.add(cover)) selected.add(track);
      }
      selections[genre] = selected;
    }

    for (final genre in names) {
      final selected = selections[genre]!;
      if (selected.length < 2 && pool.isNotEmpty) {
        final offset =
            genre.codeUnits.fold<int>(0, (sum, unit) => sum + unit) %
            pool.length;
        for (var step = 0; step < pool.length && selected.length < 2; step++) {
          final track = pool[(offset + step) % pool.length];
          final cover = track.cover.trim();
          if (cover.isNotEmpty && usedCovers.add(cover)) selected.add(track);
        }
      }
      selections[genre] = List<Track>.unmodifiable(selected);
    }
    _cachedGenreArtworkSignature = signature;
    _cachedGenreArtworkMap = Map<String, List<Track>>.unmodifiable(selections);
    return _cachedGenreArtworkMap!;
  }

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
        'hip hop' || 'hiphop' || 'rap' => const [
          'hip hop songs',
          'rap hits',
          'new hip hop music',
          'hip hop radio playlist',
          'classic rap songs',
          'top hip hop tracks',
        ],
        'k pop' || 'kpop' => const [
          'K-pop songs',
          'popular K-pop hits',
          'new K-pop music',
          'K-pop radio playlist',
          'classic K-pop songs',
          'top K-pop tracks',
        ],
        'urban' => const [
          'Latin urban songs',
          'reggaeton hits',
          'new urbano music',
          'Latin trap playlist',
          'urban Latin radio',
          'top reggaeton songs',
        ],
        'reggaeton' => const [
          'reggaeton songs',
          'reggaeton hits',
          'new reggaeton music',
          'urbano latino playlist',
          'classic reggaeton songs',
          'top reggaeton tracks',
        ],
        'afrobeats' || 'afrobeat' => const [
          'Afrobeats songs',
          'Afrobeats hits',
          'new Afrobeats music',
          'Afrobeats radio playlist',
          'Afro pop songs',
          'top Afrobeats tracks',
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
        'focus' => const [
          'focus music',
          'instrumental music for focus',
          'concentration music playlist',
          'study music',
          'deep work playlist',
          'calm focus music',
        ],
        'sleep' => const [
          'sleep music',
          'relaxing music for sleep',
          'peaceful instrumental music',
          'sleep playlist',
          'soft ambient music',
          'calm music for bedtime',
        ],
        'party' => const [
          'party songs',
          'party hits playlist',
          'dance party music',
          'popular party music',
          'upbeat party songs',
          'party classics',
        ],
        'throwbacks' || 'throwback' => const [
          'throwback hits',
          '2000s hits playlist',
          '90s hits playlist',
          'oldies songs',
          'classic pop hits',
          'throwback party songs',
        ],
        'soundtracks' || 'soundtrack' => const [
          'movie soundtracks',
          'film score playlist',
          'TV soundtracks',
          'cinematic music',
          'video game soundtracks',
          'best movie themes',
        ],
        'ambient' => const [
          'ambient music',
          'atmospheric ambient playlist',
          'calm ambient music',
          'ambient instrumental music',
          'space ambient music',
          'peaceful ambient tracks',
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
    _changeNav(
      _navSearch,
      fetchBrowseIfEmpty: false,
      fetchSearchWhenActive: false,
    );
    setState(() {
      _activeGenre = genre;
      _activeGenreParams = null;
      _genrePage = 0;
      _genreTracks = const [];
      _genreLoading = true;
      _genreCanLoadMore = true;
      _lastGenreAutoLoadCount = -1;
      _online = const [];
      _searchArtists = const [];
      _searchAlbums = const [];
      _message = '';
    });

    try {
      final api = LumaApi(_client, _baseUrl);
      final aliases = _genreAliases(genre).map(_genreKey).toSet();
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
        _genrePreviewCache[genre] = _firstGenreCovers(tracks);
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

  Future<void> _playGenreMix(String genre) async {
    await _openGenre(genre);
    if (!mounted || _activeGenre != genre || _genreTracks.isEmpty) return;
    final tracks = List<Track>.of(_genreTracks);
    // A suggested mix is a starting point for the online discovery queue,
    // not a fixed playlist. Let the queue refill with related online picks.
    await _play(tracks.first, tracks);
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
        excludedIds: {
          ..._playedCatalogTrackIds,
          ..._dismissedRecommendationIds,
        },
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
      _warmTracksForFastStart(visibleRecommendations, limit: 2);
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
          ..._playedCatalogTrackIds,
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
                !_hasTrackBeenPlayed(track) &&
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
    required int queueRevision,
    bool explicitQueueRequest = false,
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
      final mayCommitQueueRefill = PlaybackQueuePolicy.mayCommitRefill(
        requestRevision: queueRevision,
        currentRevision: _queueRevision,
        queueManuallyCleared: _queueManuallyCleared,
        explicitQueueRequest: explicitQueueRequest,
      );
      added = mayCommitQueueRefill && !replaceVisible ? fresh : const <Track>[];
      final shouldAdvance =
          mayCommitQueueRefill &&
          !replaceVisible &&
          (autoplay || _advanceWhenBufferReady) &&
          currentBelongsToGenre;
      _advanceWhenBufferReady = false;
      final nextGenreTracks =
          (replaceVisible ? fresh : [..._genreTracks, ...fresh])
              .take(160)
              .toList();
      setState(() {
        _genrePage = nextPageIndex;
        _genreTracks = nextGenreTracks;
        _genrePreviewCache[genre] = _firstGenreCovers(nextGenreTracks);
        _online = _genreTracks;
        _genreCanLoadMore = hasMore;
        _message = fresh.isEmpty
            ? 'No new $genre tracks in this batch. Try the next mix.'
            : '';
        if (mayCommitQueueRefill && !replaceVisible && currentBelongsToGenre) {
          final queued = _queue.map(_queueTrackKey).toSet();
          _queue = [
            ..._queue,
            ...fresh.where((track) => queued.add(_queueTrackKey(track))),
          ].take(150).toList();
          if (explicitQueueRequest && fresh.isNotEmpty) {
            _queueManuallyCleared = false;
            _queueUsesLikedCollection = false;
            _queueIsFixedSelection = false;
          }
        }
        _lastGenreAutoLoadCount = _genreTracks.length;
      });
      if (mayCommitQueueRefill && !replaceVisible && currentBelongsToGenre) {
        _publishQueueSnapshot();
      }
      if (shouldAdvance) {
        final nextIndex = _currentQueueIndex + 1;
        if (nextIndex >= 0 && nextIndex < _queue.length) {
          await _play(_queue[nextIndex], _queue, continueQueue: true);
        }
      } else {
        if (!replaceVisible) _saveLibrary();
        if (added.isNotEmpty) unawaited(_prepareNextTrack(added.first));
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
      _runQueuedQueueSuggestion();
    }
    return added;
  }

  Future<List<Track>> _fetchMoreDiscover({
    bool autoplay = false,
    bool quiet = false,
    int maxAppends = 8,
    bool queueRequest = false,
    int? requestRevision,
  }) async {
    if ((_queueUsesLikedCollection || _queueIsFixedSelection) &&
        (autoplay || quiet) &&
        !queueRequest) {
      return const <Track>[];
    }
    if (_loadingMoreDiscover) {
      _advanceWhenBufferReady = _advanceWhenBufferReady || autoplay;
      if (queueRequest) {
        return _queuedQueueSuggestions.defer(requestRevision ?? _queueRevision);
      }
      return const <Track>[];
    }
    final queueRevision = requestRevision ?? _queueRevision;
    final currentIsGenreTrack =
        _current != null &&
        _genreTracks.any((track) => track.id == _current!.id);
    if (_activeGenre != null &&
        ((!quiet && !autoplay) || currentIsGenreTrack)) {
      return _fetchMoreGenreDiscover(
        autoplay: autoplay,
        quiet: quiet,
        maxAppends: maxAppends,
        queueRevision: queueRevision,
        explicitQueueRequest: queueRequest,
      );
    }
    final searchContext =
        (_navIndex == 1 && _search.text.trim().isNotEmpty) ||
        _activeSearchQueueQuery != null;
    final searchQuery = _activeSearchQueueQuery ?? _search.text.trim();
    final seeds = queueRequest ? _queueSeedTracks : _discoverSeedTracks;
    final recommendationKey = seeds.map((track) => track.id).join('|');
    if (_queueRecommendationsKey != recommendationKey) {
      _queueRecommendations = const <Track>[];
      _queueRecommendationsKey = recommendationKey;
    }
    final alreadyQueued = _queue.map((track) => track.id).toSet();
    final likedIds = _liked.map((track) => track.id).toSet();
    final dismissedIds = _dismissedRecommendationIds;
    final stockedRecommendations = _queueRecommendations
        .where(
          (track) =>
              !alreadyQueued.contains(track.id) &&
              !likedIds.contains(track.id) &&
              !_hasTrackBeenPlayed(track) &&
              !dismissedIds.contains(track.id),
        )
        .take(maxAppends)
        .toList();
    if (_shuffle) stockedRecommendations.shuffle(_random);
    if (stockedRecommendations.isNotEmpty) {
      final mayCommitQueueRefill = PlaybackQueuePolicy.mayCommitRefill(
        requestRevision: queueRevision,
        currentRevision: _queueRevision,
        queueManuallyCleared: _queueManuallyCleared,
        explicitQueueRequest: queueRequest,
      );
      final shouldAdvance =
          mayCommitQueueRefill && (autoplay || _advanceWhenBufferReady);
      _advanceWhenBufferReady = false;
      setState(() {
        if (mayCommitQueueRefill) {
          _queue = [
            ..._queue,
            ...stockedRecommendations,
          ].take(_maxOnlineQueueTracks).toList();
          _queueIsFixedSelection = false;
          if (queueRequest) {
            _queueUsesLikedCollection = false;
            _queueManuallyCleared = false;
          }
        }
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
      if (mayCommitQueueRefill) _publishQueueSnapshot();
      if (shouldAdvance) {
        final nextIndex = _currentQueueIndex + 1;
        if (nextIndex < _queue.length) {
          await _play(_queue[nextIndex], _queue, continueQueue: true);
        }
      } else {
        if (mayCommitQueueRefill) {
          _saveLibrary();
          unawaited(_prepareNextTrack(stockedRecommendations.first));
        }
      }
      if (!searchContext && !queueRequest) {
        unawaited(_prefetchDiscoverRecommendations(seeds, recommendationKey));
      }
      return mayCommitQueueRefill ? stockedRecommendations : const <Track>[];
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
        ..._playedCatalogTrackIds,
        ..._dismissedRecommendationIds,
        ..._queue.map((track) => track.id),
        ..._recent.map((track) => track.id),
        ..._suggestedTracks.map((track) => track.id),
        if (searchContext) ..._online.map((track) => track.id),
      };
      bool isFresh(Track track) =>
          !excludedIds.contains(track.id) &&
          !likedIds.contains(track.id) &&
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
      final rawIncoming = incoming;
      incoming = rawIncoming.where(isFresh).toList();
      if (incoming.isEmpty && rawIncoming.isNotEmpty) {
        incoming = rawIncoming
            .where(
              (t) =>
                  !_queue.any((q) => q.id == t.id) &&
                  !_recent.take(20).any((r) => r.id == t.id) &&
                  !_dismissedRecommendationIds.contains(t.id),
            )
            .toList();
      }

      // Some YouTube Music mixes are empty for a valid track ID. Keep the
      // recommendation algorithm first, then search narrowly around the
      // active song/artist instead of leaving the action with no result.
      final current = _current;
      if (incoming.isEmpty) {
        final currentIsSearchable =
            current != null && _isCatalogTrack(current);
        final searchSeed = searchContext
            ? currentIsSearchable
                  ? current
                  : _online
                        .where((track) => !track.isLocal && track.id.isNotEmpty)
                        .firstOrNull
            : null;
        final relatedQueries = searchContext
            ? searchSeed != null
                  ? <String>[
                      '${searchSeed.title} ${searchSeed.displayArtist}',
                      '${searchSeed.displayArtist} songs',
                    ]
                  : <String>[
                      '$searchQuery related songs',
                      '$searchQuery similar songs',
                    ]
            : current != null && _isCatalogTrack(current)
            ? <String>[
                '${current.title} ${current.displayArtist} related songs',
                '${current.displayArtist} mix',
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
      if (incoming.isEmpty &&
          current != null &&
          (_queueIsLocalSession || _hasNetworkConnectivity == false)) {
        final fallbackPool = _localTasteSuggestions().isNotEmpty
            ? _localTasteSuggestions()
            : _liked;
        incoming = _rankLocalQueueCandidates(
          fallbackPool.where((t) => !_queue.any((q) => q.id == t.id)),
          current,
        ).take(maxAppends).toList();
      }
      if (!mounted) {
        return const <Track>[];
      }
      final mayCommitQueueRefill = PlaybackQueuePolicy.mayCommitRefill(
        requestRevision: queueRevision,
        currentRevision: _queueRevision,
        queueManuallyCleared: _queueManuallyCleared,
        explicitQueueRequest: queueRequest,
      );
      final appended = <Track>[];
      for (final track in incoming) {
        if (_queue.every((existing) => existing.id != track.id) &&
            appended.every((existing) => existing.id != track.id)) {
          appended.add(track);
        }
      }
      final boundedAdds = appended.take(maxAppends).toList();
      if (_shuffle) boundedAdds.shuffle(_random);
      final shouldAdvance =
          mayCommitQueueRefill && (autoplay || _advanceWhenBufferReady);
      _advanceWhenBufferReady = false;
      addedTracks = mayCommitQueueRefill ? boundedAdds : const <Track>[];
      setState(() {
        if (mayCommitQueueRefill) {
          _queue = [
            ..._queue,
            ...boundedAdds,
          ].take(_maxOnlineQueueTracks).toList();
          if (queueRequest && boundedAdds.isNotEmpty) {
            _queueUsesLikedCollection = false;
            _queueManuallyCleared = false;
          }
          if (boundedAdds.isNotEmpty) _queueIsFixedSelection = false;
        }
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
      if (mayCommitQueueRefill) _publishQueueSnapshot();
      if (shouldAdvance) {
        final nextIndex = _currentQueueIndex + 1;
        if (nextIndex < _queue.length) {
          await _play(_queue[nextIndex], _queue, continueQueue: true);
        }
      } else {
        if (mayCommitQueueRefill) {
          _saveLibrary();
          if (boundedAdds.isNotEmpty) {
            unawaited(_prepareNextTrack(boundedAdds.first));
          }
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
      _runQueuedQueueSuggestion();
    }
    return addedTracks;
  }

  void _runQueuedQueueSuggestion() {
    final request = _queuedQueueSuggestions.take();
    if (request == null) return;
    if (!mounted) {
      request.complete(const <Track>[]);
      return;
    }
    unawaited(() async {
      try {
        final added = await _fetchMoreDiscover(
          quiet: true,
          maxAppends: 7,
          queueRequest: true,
          requestRevision: request.revision,
        );
        request.complete(added);
      } catch (error, stackTrace) {
        request.completeError(error, stackTrace);
      }
    }());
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
    _notifyPlayerUiChanged();
    await _play(candidates.first, candidates, useProvidedQueue: true);
  }

  void _assignCurrentTrack(Track? track) {
    final previousId = _current?.id;
    final nextId = track?.id;
    final activeOptionsId = _trackActionsForCurrentId;
    if (previousId != null &&
        previousId != nextId &&
        previousId == activeOptionsId) {
      final closeSheet = _closeTrackActionsSheet;
      if (closeSheet != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (identical(_closeTrackActionsSheet, closeSheet)) closeSheet();
        });
      }
    }
    final changed = _current?.id != track?.id ||
        _current?.source != track?.source ||
        _current?.cover != track?.cover;
    _current = track;
    if (changed) _notifyPlayerUiChanged();
  }

  void _notifyPlayerUiChanged() => _playerUiChanges.value++;

  void _toggleShufflePlay() {
    if (_shuffle) {
      setState(() => _shuffle = false);
      _notifyPlayerUiChanged();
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
    final queueHasOnline = _queue.any((track) => !track.isLocal);
    final localSession = (_current?.isLocal ?? false) && !queueHasOnline;
    if (enable && localSession) {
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
      _queue = [...previous, current, ...upcoming]
          .take(
            _queueUsesLikedCollection || _queueIsFixedSelection
                ? _maxLikedQueueTracks
                : _maxOnlineQueueTracks,
          )
          .toList();
      _queueIndex = activeIndex;
    });
    _notifyPlayerUiChanged();
    _publishQueueSnapshot();
    unawaited(_saveLibrary());
    final nextIndex = _adjacentQueueIndex(
      _currentQueueIndex,
      1,
      localOnly: localSession,
      source: localSession ? _current!.source : null,
    );
    if (enable && nextIndex < 0) {
      if (localSession) {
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
    // This is a discovery mix, so let it grow with related online tracks as
    // playback approaches the end instead of treating the first page as a
    // fixed playlist.
    await _play(tracks.first, tracks);
  }

  String _queueTrackKey(Track track) => queueTrackIdentity(track);

  String _queueDedupeKey(Track track) {
    final id = listeningTrackIdentity(track);
    return id.isNotEmpty ? id : _queueTrackKey(track);
  }

  bool _isCatalogTrack(Track track) =>
      track.source != 'device' &&
      !track.id.startsWith('local:') &&
      RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(track.id);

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
    final veryRecentIds = _recent.take(18).map((track) => track.id).toSet();
    final sessionRecentIds = _recent.skip(18).take(32).map((track) => track.id).toSet();
    final likedIds = _liked.map((track) => track.id).toSet();
    final scored = candidates.map((track) {
      final artist = _primaryArtistKey(track);
      var score = min(8.0, artistAffinity[artist] ?? 0);
      if (artist.isNotEmpty && artist == currentArtist) score += 3.5;
      if (currentAlbum.isNotEmpty &&
          track.album.trim().toLowerCase() == currentAlbum) {
        score += 2.0;
      }
      if (likedIds.contains(track.id)) score += 1.5;
      if (!_hasTrackBeenPlayed(track)) score += 2.5;
      if (veryRecentIds.contains(track.id)) score -= 24;
      if (sessionRecentIds.contains(track.id)) score -= 11;
      if (track.id == current.id) score -= 100;
      score += _random.nextDouble() * (_shuffle ? 10.0 : 4.5);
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
      final variedPrefix = scored.take(min(scored.length, 96)).toList()
        ..shuffle(_random);
      scored.replaceRange(0, variedPrefix.length, variedPrefix);
    }

    // Let related artists surface, but avoid filling the whole batch with one
    // album or artist when the local library has other suitable tracks.
    final selected = <Track>[];
    final artistCounts = <String, int>{};
    for (final candidate in scored) {
      final maxPerArtist = scored.length >= 16 ? 1 : 2;
      if (candidate.artist.isNotEmpty &&
          (artistCounts[candidate.artist] ?? 0) >= maxPerArtist) {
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
    return QueueCursor.resolveIndex(
      queue: _queue,
      rememberedIndex: _queueIndex,
      currentTrack: _current,
      trackKey: _queueTrackKey,
    );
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

  bool _ensureLocalQueueBuffer({
    int minimumFutureTracks = 7,
    int refillWhenFutureBelow = 3,
  }) {
    final current = _current;
    if (_queueManuallyCleared ||
        _queueUsesLikedCollection ||
        _queueIsFixedSelection ||
        current == null ||
        !current.isLocal) {
      return false;
    }
    if (_queue.any((track) => !track.isLocal)) return false;

    final currentIndex = _currentQueueIndex;
    if (currentIndex < 0) return false;
    final dismissedIds = _dismissedRecommendationIds;
    final allUpcoming = _queue.skip(currentIndex + 1).toList();
    final existingUpcoming = allUpcoming
        .where(
          (track) =>
              track.isLocal &&
              track.source == current.source &&
              !dismissedIds.contains(_recommendationDismissalKey(track)),
        )
        .toList();
    if (existingUpcoming.length >= minimumFutureTracks &&
        allUpcoming.every((track) => track.source == current.source)) {
      return true;
    }
    // Keep a few songs ready so ordinary Next presses never sort the whole
    // device library synchronously. Refill before the buffer is nearly empty.
    if (existingUpcoming.length >= refillWhenFutureBelow &&
        allUpcoming.every((track) => track.source == current.source)) {
      return true;
    }

    final playedBefore = _queue
        .take(currentIndex)
        .where(
          (track) => track.isLocal && track.source == current.source,
        )
        .toList();
    final preservedPrevious = playedBefore.length <= 50
        ? playedBefore
        : playedBefore.sublist(playedBefore.length - 50);
    final reservedIds = <String>{
      current.id,
      ...preservedPrevious.map((track) => track.id),
    };

    final sourceLibrary = current.source == 'offline' ? _offline : _device;
    final localLibrary = LocalAudioRepository.merge(
      sourceLibrary.where((track) => track.source == current.source),
      const [],
    );
    final recentIds = _recent.take(30).map((track) => track.id).toSet();
    final seen = <String>{...reservedIds};
    final future = <Track>[];
    for (final track in existingUpcoming) {
      if (seen.add(track.id)) future.add(track);
    }

    final unplayed = localLibrary.where(
      (track) =>
          !reservedIds.contains(track.id) &&
          !dismissedIds.contains(_recommendationDismissalKey(track)) &&
          !_hasTrackBeenPlayed(track) &&
          !recentIds.contains(track.id) &&
          !seen.contains(track.id),
    );
    final available = _rankLocalQueueCandidates(unplayed, current);
    for (final track in available) {
      if (future.length >= minimumFutureTracks) break;
      if (seen.add(track.id)) future.add(track);
    }

    if (future.length < minimumFutureTracks) {
      if (localLibrary.length > 20) {
        _playedTrackIds.removeWhere((id) => isLocalPlayedTrackIdentity(id));
      }
      final fallback = _rankLocalQueueCandidates(
        localLibrary
            .where(
              (track) =>
                  !reservedIds.contains(track.id) &&
                  !dismissedIds.contains(_recommendationDismissalKey(track)) &&
                  !seen.contains(track.id),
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
      final dedupeKey = _queueDedupeKey(current);
      final dedupeIndex = queue.indexWhere(
        (track) => _queueDedupeKey(track) == dedupeKey,
      );
      if (dedupeIndex >= 0) return dedupeIndex;
    }
    if (savedIndex < 0) return -1;
    return savedIndex.clamp(0, queue.length - 1).toInt();
  }

  Future<void> _ensureQueueBuffer() async {
    if (!_autoPlayEnabled ||
        _queueManuallyCleared ||
        _current == null ||
        _queueUsesLikedCollection ||
        _queueIsFixedSelection) {
      return;
    }
    final queueHasOnline = _queue.any((track) => !track.isLocal);
    if ((_queueIsLocalSession ||
            _hasNetworkConnectivity == false ||
            !_isCatalogTrack(_current!)) &&
        !queueHasOnline) {
      _ensureLocalQueueBuffer();
      return;
    }
    if (_baseUrl.isEmpty) return;
    final currentIndex = _currentQueueIndex;
    final futureCount = currentIndex < 0 ? 0 : _queue.length - currentIndex - 1;
    if (futureCount >= 8 || _loadingMoreDiscover) {
      return;
    }
    unawaited(_fetchMoreDiscover(quiet: true, maxAppends: 8 - futureCount));
  }

  void _toggleAutoPlay() {
    final next = !_autoPlayEnabled;
    setState(() {
      _autoPlayEnabled = next;
      if (next) _queueManuallyCleared = false;
    });
    _notifyPlayerUiChanged();
    _publishQueueSnapshot();
    if (next) unawaited(_ensureQueueBuffer());
    unawaited(_saveLibrary());
  }

  void _toggleDjMix() {
    setState(() => _djMixEnabled = !_djMixEnabled);
    _notifyPlayerUiChanged();
    if (_djMixEnabled) {
      if ((_current?.isLocal ?? false) && !_queueIsFixedSelection) {
        _ensureLocalQueueBuffer();
      }
      _prepareNextTrack();
    } else {
      unawaited(_playback.discardPreparedTransition());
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

    final queueHasOnline = _queue.any((track) => !track.isLocal);
    final localSession =
        _queueIsLocalSession && _current!.isLocal && !queueHasOnline;
    if (localSession && !_queueIsFixedSelection) _ensureLocalQueueBuffer();
    var nextIndex = _adjacentQueueIndex(
      _currentQueueIndex,
      1,
      localOnly: localSession,
      source: localSession ? _current!.source : null,
    );
    if (nextIndex < 0 && localSession && !_queueIsFixedSelection) {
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

  void _warmTracksForFastStart(Iterable<Track> candidates, {int limit = 2}) {
    if (_baseUrl.isEmpty ||
        _maintenanceMode ||
        _hasNetworkConnectivity == false) {
      return;
    }
    var count = 0;
    for (final track in candidates) {
      if (count >= limit) break;
      final resolved = _resolvePlayableTrack(track);
      if (resolved.isLocal || resolved.id.length != 11) continue;
      if (_warmedStreamIds.contains(resolved.id)) {
        count++;
        continue;
      }
      if (_warmedStreamIds.length >= 60) {
        _warmedStreamIds.remove(_warmedStreamIds.first);
      }
      _warmedStreamIds.add(resolved.id);
      count++;
      unawaited(LumaApi(_client, _baseUrl).prepare(resolved).catchError((_) {}));
    }
  }

  Future<void> _prepareNextTrack([Track? requested]) async {
    final queueHasOnline = _queue.any((track) => !track.isLocal);
    final localSession = (_current?.isLocal ?? false) && !queueHasOnline;
    if (_djMixPreparing || _playback.isTransitioning) {
      return;
    }
    final nextIndex = _adjacentQueueIndex(
      _currentQueueIndex,
      1,
      localOnly: localSession,
      source: localSession ? _current!.source : null,
    );
    if (nextIndex < 0) return;
    final expected = _queue[nextIndex];
    final candidate = requested ?? expected;
    if (_queueTrackKey(candidate) != _queueTrackKey(expected)) return;
    final track = _resolveTrackForActiveConnection(candidate);
    if (localSession && (!track.isLocal || track.source != _current!.source)) {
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
      if (_djMixEnabled && mounted && generation == _djTransitionGeneration) {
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
          _assignCurrentTrack(next);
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
      final queueHasOnline = _queue.any((track) => !track.isLocal);
      final localSession = (_current?.isLocal ?? false) && !queueHasOnline;
      if (localSession) _ensureLocalQueueBuffer();
      final upcomingIndex = _adjacentQueueIndex(
        _currentQueueIndex,
        1,
        localOnly: localSession,
        source: localSession ? _current!.source : null,
      );
      if (upcomingIndex >= 0) {
        unawaited(_prepareNextTrack(_queue[upcomingIndex]));
      }
    } else if (previous != null) {
      setState(() {
        _assignCurrentTrack(previous);
        _queueIndex = previousIndex;
        _lyrics = [];
      });
      _updateSystemTrack(previous);
      _publishQueueSnapshot();
    }
    _djMixStarting = false;
  }

  bool _hasTrackBeenPlayed(Track track) =>
      hasPlayedTrackIdentity(_playedTrackIds, track) ||
      (track.id.isNotEmpty && _playedTrackIds.contains(track.id));

  void _recordTrackPlay(Track track) {
    setState(() {
      _playedTrackIds.add(playedTrackIdentity(track));
      if (track.id.length == 11) {
        _playedTrackIds.add(track.id);
      }
      _recent = [
        track,
        ..._recent.where(
          (item) =>
              listeningTrackIdentity(item) != listeningTrackIdentity(track),
        ),
      ].take(100).toList();
      final now = DateTime.now().millisecondsSinceEpoch;
      final previous = _listeningHistory.where((item) {
        final rawTrack = item['track'];
        if (rawTrack is Map) {
          final savedTrack = Track.fromJson(
            Map<String, dynamic>.from(rawTrack),
          );
          return listeningTrackIdentity(savedTrack) ==
              listeningTrackIdentity(track);
        }
        return !track.isLocal && '${item['videoId'] ?? ''}' == track.id;
      }).firstOrNull;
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
        ..._listeningHistory.where((item) {
          final rawTrack = item['track'];
          if (rawTrack is Map) {
            final savedTrack = Track.fromJson(
              Map<String, dynamic>.from(rawTrack),
            );
            return listeningTrackIdentity(savedTrack) !=
                listeningTrackIdentity(track);
          }
          return track.isLocal || '${item['videoId'] ?? ''}' != track.id;
        }),
      ].take(100).toList();
    });
    _publishQueueSnapshot();
  }

  void _enqueueTrack(Track track, {bool listenLater = false}) {
    final queuedTrack = _resolveTrackForActiveConnection(track);
    final key = _queueTrackKey(queuedTrack);
    final existingIndex = _queue.indexWhere(
      (item) => _queueTrackKey(item) == key || (!queuedTrack.isLocal && item.id == queuedTrack.id),
    );
    var movedToNext = false;
    setState(() {
      final index = _currentQueueIndex;
      if (index < 0) {
        _queue = [queuedTrack];
        _queueIndex = -1;
        _queueManuallyCleared = false;
      } else if (existingIndex >= 0 && existingIndex == index) {
        _message = '${queuedTrack.title} is playing now.';
      } else if (existingIndex >= 0) {
        if (!listenLater && existingIndex != index + 1) {
          final moved = _queue.removeAt(existingIndex);
          final nextCurrentIndex = _currentQueueIndex;
          final targetIndex = (nextCurrentIndex + 1).clamp(0, _queue.length);
          _queue.insert(targetIndex, moved);
          _queueIndex = _currentQueueIndex;
          movedToNext = true;
          _message = 'Playing next: ${queuedTrack.title}';
        } else {
          _message = '${queuedTrack.title} is already in your queue.';
        }
      } else if (listenLater) {
        _queue = [..._queue, queuedTrack].take(150).toList();
        _queueIndex = index;
        _queueManuallyCleared = false;
        _message = 'Added ${queuedTrack.title} to queue';
      } else {
        _queue.insert(index + 1, queuedTrack);
        _queueIndex = index;
        _queueManuallyCleared = false;
        movedToNext = true;
        _message = 'Playing next: ${queuedTrack.title}';
      }
    });
    _publishQueueSnapshot();
    _saveLibrary();
    if (movedToNext || _queue.length == 1) {
      unawaited(_prepareNextTrack());
    }
    unawaited(_ensureQueueBuffer());
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              listenLater
                  ? 'Added ${queuedTrack.title} to queue'
                  : 'Playing next: ${queuedTrack.title}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            duration: const Duration(milliseconds: 1400),
          ),
        );
    }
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
    _notifyPlayerUiChanged();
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

  void _invalidateQueueRefills() {
    _queueRevision++;
    _advanceWhenBufferReady = false;
    _queuedQueueSuggestions.cancel(const <Track>[]);
  }

  void _clearUpcoming() {
    _invalidateQueueRefills();
    _manualSkipTimer?.cancel();
    _manualSkipTimer = null;
    _manualSkipState.clear();
    final index = _currentQueueIndex;
    final removed = index < 0
        ? List<Track>.of(_queue)
        : _queue.skip(index + 1).toList(growable: false);
    _snoozeRemovedTracks(removed);
    setState(() {
      _queue = index < 0 ? <Track>[] : _queue.take(index + 1).toList();
      _queueIndex = index < 0 ? -1 : index;
      // Clearing the upcoming tracks is an explicit stop to queue refill even
      // when the current track remains visible and keeps playing.
      _queueManuallyCleared = true;
      if (index < 0) {
        _queueUsesLikedCollection = false;
        _activeSearchQueueQuery = null;
      }
    });
    _publishQueueSnapshot();
    _saveLibrary();
  }

  Future<List<Track>> _loadMoreQueueTracks() async {
    final current = _current;
    final useOnlineDiscovery =
        current == null ||
        (!_queueIsLocalSession &&
            _hasNetworkConnectivity != false &&
            _isCatalogTrack(current));
    if (useOnlineDiscovery) {
      final added = await _fetchMoreDiscover(
        quiet: true,
        maxAppends: 7,
        queueRequest: true,
        requestRevision: _queueRevision,
      );
      if (added.isNotEmpty && mounted) {
        setState(() => _queueManuallyCleared = false);
      }
      return added;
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
          _queueTrackKey(track) != _queueTrackKey(current) &&
          !queuedIds.contains(_queueTrackKey(track)) &&
          !dismissedIds.contains(_recommendationDismissalKey(track))) {
        availableById.putIfAbsent(_queueTrackKey(track), () => track);
      }
    }
    if (availableById.isEmpty) return const <Track>[];

    final recentKeys = _recent
        .where((track) => track.isLocal)
        .take(12)
        .map(listeningTrackIdentity)
        .toSet();
    final localHistoryKeys = <String>{
      ..._recent.where((track) => track.isLocal).map(listeningTrackIdentity),
      ..._listeningHistory.expand((entry) {
        final rawTrack = entry['track'];
        if (rawTrack is! Map) return const <String>[];
        final track = Track.fromJson(Map<String, dynamic>.from(rawTrack));
        return track.isLocal
            ? [listeningTrackIdentity(track)]
            : const <String>[];
      }),
    };
    final unplayed = availableById.values
        .where(
          (track) =>
              !hasPlayedTrackIdentity(_playedTrackIds, track) &&
              !localHistoryKeys.contains(listeningTrackIdentity(track)) &&
              !recentKeys.contains(listeningTrackIdentity(track)),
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
      _queueManuallyCleared = false;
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
      backgroundColor: LumaTokens.of(context).surface,
      builder: (sheetContext) => ValueListenableBuilder<Color>(
        valueListenable: widget.artworkAccent,
        builder: (context, accent, _) => Theme(
          data: _themeWithAccent(sheetContext, accent),
          child: SafeArea(
            top: false,
            bottom: false,
            child: QueueSheet(
              snapshot: _queueSnapshot,
              onPlay: (track) {
                _invalidateQueueRefills();
                unawaited(_play(track, _queue, continueQueue: true));
              },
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
    _prepareLibraryTrackMetadata(result);
    switch (sort ?? _deviceSort) {
      case _DeviceTrackSort.title:
        result.sort((first, second) {
          final titleOrder = _compareLibraryTitles(first, second);
          return titleOrder != 0
              ? titleOrder
              : _metadataForLibraryTrack(first).artistSortKey
                    .compareTo(_metadataForLibraryTrack(second).artistSortKey);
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

    final recentIndexByIdentity = <String, int>{};
    for (var index = 0; index < _recent.length; index++) {
      recentIndexByIdentity.putIfAbsent(
        listeningTrackIdentity(_recent[index]),
        () => index,
      );
    }

    switch (_libraryTrackSort) {
      case _LibraryTrackSort.collection:
        break;
      case _LibraryTrackSort.title:
        result.sort(_compareLibraryTitles);
      case _LibraryTrackSort.artist:
        result.sort((first, second) {
          final firstMetadata = _metadataForLibraryTrack(first);
          final secondMetadata = _metadataForLibraryTrack(second);
          final artistOrder = firstMetadata.artistSortKey.compareTo(
            secondMetadata.artistSortKey,
          );
          return artistOrder != 0
              ? artistOrder
              : _compareLibraryTitles(first, second);
        });
      case _LibraryTrackSort.year:
        result.sort((first, second) {
          final firstMetadata = _metadataForLibraryTrack(first);
          final secondMetadata = _metadataForLibraryTrack(second);
          final firstYear = firstMetadata.yearNumber;
          final secondYear = secondMetadata.yearNumber;
          if (firstYear == 0) return secondYear == 0 ? 0 : 1;
          if (secondYear == 0) return -1;
          final yearOrder = secondYear.compareTo(firstYear);
          return yearOrder != 0
              ? yearOrder
              : _compareLibraryTitles(first, second);
        });
      case _LibraryTrackSort.genre:
        result.sort((first, second) {
          final firstMetadata = _metadataForLibraryTrack(first);
          final secondMetadata = _metadataForLibraryTrack(second);
          final genreOrder = firstMetadata.genreSortKey.compareTo(
            secondMetadata.genreSortKey,
          );
          return genreOrder != 0
              ? genreOrder
              : _compareLibraryTitles(first, second);
        });
      case _LibraryTrackSort.recent:
        result.sort((first, second) {
          final recencyOrder =
              (recentIndexByIdentity[listeningTrackIdentity(first)] ?? 1 << 30)
                  .compareTo(
                    recentIndexByIdentity[listeningTrackIdentity(second)] ??
                        1 << 30,
          );
          return recencyOrder != 0
              ? recencyOrder
              : _compareLibraryTitles(first, second);
        });
    }
    return result;
  }

  int _yearNumber(String value) {
    final match = RegExp(r'\b\d{4}\b').firstMatch(value);
    return int.tryParse(match?.group(0) ?? '') ?? 0;
  }

  int _compareLibraryTitles(Track first, Track second) {
    final firstMetadata = _metadataForLibraryTrack(first);
    final secondMetadata = _metadataForLibraryTrack(second);
    final firstLetter = firstMetadata.letter;
    final secondLetter = secondMetadata.letter;
    if (firstLetter == '#' && secondLetter != '#') return 1;
    if (secondLetter == '#' && firstLetter != '#') return -1;
    final letterOrder = firstLetter.compareTo(secondLetter);
    if (letterOrder != 0) return letterOrder;
    return firstMetadata.sortKey.compareTo(secondMetadata.sortKey);
  }

  void _clearLibraryTrackSearch() {
    _libraryTrackQuery = '';
    _libraryTrackSearch.clear();
  }

  void _prepareLibraryTrackMetadata(List<Track> tracks) {
    if (identical(_libraryTrackMetadataSource, tracks)) return;
    _libraryTrackMetadataSource = tracks;
    _libraryTrackMetadata.clear();
    for (final track in tracks) {
      final sortKey = LibraryLetterIndex.sortKeyForTitle(track.title);
      _libraryTrackMetadata[track.id] = (
        title: track.title,
        sortKey: sortKey,
        letter: LibraryLetterIndex.letterForNormalizedTitle(sortKey),
        artistSortKey: track.artist.trim().toLowerCase(),
        yearSortKey: track.year.trim().toLowerCase(),
        genreSortKey: track.genre.trim().toLowerCase(),
        yearNumber: _yearNumber(track.year),
      );
    }
  }

  ({
    String title,
    String sortKey,
    String letter,
    String artistSortKey,
    String yearSortKey,
    String genreSortKey,
    int yearNumber,
  })
  _metadataForLibraryTrack(Track track) {
    final cached = _libraryTrackMetadata[track.id];
    if (cached != null &&
        cached.title == track.title &&
        cached.artistSortKey == track.artist.trim().toLowerCase() &&
        cached.yearSortKey == track.year.trim().toLowerCase() &&
        cached.genreSortKey == track.genre.trim().toLowerCase()) {
      return cached;
    }
    final sortKey = LibraryLetterIndex.sortKeyForTitle(track.title);
    final metadata = (
      title: track.title,
      sortKey: sortKey,
      letter: LibraryLetterIndex.letterForNormalizedTitle(sortKey),
      artistSortKey: track.artist.trim().toLowerCase(),
      yearSortKey: track.year.trim().toLowerCase(),
      genreSortKey: track.genre.trim().toLowerCase(),
      yearNumber: _yearNumber(track.year),
    );
    _libraryTrackMetadata[track.id] = metadata;
    return metadata;
  }

  GlobalKey _libraryTrackKey(String id) =>
      _libraryTrackKeys.putIfAbsent(id, GlobalKey.new);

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
    final rowExtent = _visualTheme.rowHeight;
    var estimatedOffset = listStart + index * rowExtent;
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
        estimatedOffset = anchorOffset + delta * rowExtent;
      }
      await _scrollLibraryTo(estimatedOffset, animate: animate && attempt == 0);
      await WidgetsBinding.instance.endOfFrame;
    }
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
      _navIndex = entity.type == 'album' ? _navAlbums : _navArtists;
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
        _warmTracksForFastStart(details.tracks, limit: 2);
      } else {
        final details = await api.artist(id: entity.id, name: entity.title);
        if (!mounted || _catalogEntity?.title != entity.title) return;
        setState(() {
          _artistDetails = details;
          _catalogLoading = false;
        });
        _warmTracksForFastStart(details.topTracks, limit: 2);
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
        _navIndex = previous.entity.type == 'album' ? _navAlbums : _navArtists;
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
    if (_navIndex >= _navBrowse &&
        _navIndex <= _navMore &&
        _pageController.hasClients &&
        _pageController.page?.round() != _navIndex) {
      _pageController.jumpToPage(_navIndex);
    }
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

  void _toggleLibraryTrackSelection(Track track) {
    HapticFeedback.selectionClick();
    setState(() {
      if (!_selectedLibraryTrackIds.add(track.id)) {
        _selectedLibraryTrackIds.remove(track.id);
      }
    });
  }

  void _beginLibraryTrackSelection(
    Track track, {
    List<Track>? tracks,
    int? index,
  }) {
    if (tracks != null && index != null) {
      _dragSelectAnchorIndex = index;
      _lastDragSelectIndex = index;
    }
    if (_selectedLibraryTrackIds.contains(track.id)) return;
    HapticFeedback.selectionClick();
    setState(() => _selectedLibraryTrackIds.add(track.id));
  }

  void _updateLibraryDragSelection(List<Track> tracks, Offset globalPosition) {
    final anchor = _dragSelectAnchorIndex;
    final listStart = _libraryRowsStartOffset;
    final box =
        _libraryScrollViewKey.currentContext?.findRenderObject() as RenderBox?;
    if (anchor == null ||
        listStart == null ||
        box == null ||
        !_libraryScrollController.hasClients ||
        tracks.isEmpty) {
      return;
    }
    final localY = box.globalToLocal(globalPosition).dy;
    final contentY =
        _libraryScrollController.position.pixels + localY - listStart;
    final hoverIndex = (contentY / max(_visualTheme.rowHeight, 1))
        .floor()
        .clamp(0, tracks.length - 1)
        .toInt();
    if (hoverIndex == _lastDragSelectIndex) return;
    _lastDragSelectIndex = hoverIndex;
    final start = min(anchor, hoverIndex);
    final end = max(anchor, hoverIndex);
    HapticFeedback.selectionClick();
    setState(() {
      for (var index = start; index <= end; index++) {
        _selectedLibraryTrackIds.add(tracks[index].id);
      }
    });
  }

  void _endLibraryDragSelection() {
    _dragSelectAnchorIndex = null;
    _lastDragSelectIndex = null;
  }

  void _clearLibraryTrackSelection() {
    if (_selectedLibraryTrackIds.isEmpty) return;
    setState(_selectedLibraryTrackIds.clear);
  }

  Future<void> _removeSelectedDownloads(List<Track> tracks) async {
    final downloadedIds = _offline.map((track) => track.id).toSet();
    final downloaded = tracks
        .where((track) => downloadedIds.contains(track.id))
        .toList(growable: false);
    if (downloaded.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove downloads?'),
        content: Text(
          'Remove ${_songCount(downloaded.length)} from this device? They will stay in Favorites and playlists.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Remove downloads'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await ref.read(offlineTracksProvider.notifier).removeMany(downloaded);
    if (!mounted) return;
    setState(_selectedLibraryTrackIds.clear);
    _showFeedback('${_songCount(downloaded.length)} removed from downloads.');
  }

  Track _resolvePlayableTrack(Track requested) => requested.isLocal
      ? requested
      : _offline.where((item) => item.id == requested.id).firstOrNull ??
            requested;

  Track _resolveTrackForActiveConnection(Track requested) {
    final resolved = _resolvePlayableTrack(requested);
    return resolved.isLocal || _hasNetworkConnectivity == false
        ? resolved
        : requested;
  }

  void _updateSystemTrack(Track track) {
    if (track.usesVideoThumbnailArtwork) {
      // Never publish a video still to Android's lock screen or media pill as
      // if it were album art. Use a blank art URI until a release cover or
      // embedded audio cover is available.
      _audioHandler.updateTrack(track.copyWith(cover: ''));
      if (_systemArtworkRequests.add(track.id)) {
        unawaited(_resolveSystemAlbumArtwork(track));
      }
      return;
    }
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
              setState(() => _assignCurrentTrack(updated));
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

  Future<void> _resolveSystemAlbumArtwork(Track track) async {
    try {
      final offlineLibrary = ref.read(offlineLibraryProvider);
      var artworkPath = await offlineLibrary.cachedAlbumArtworkPath(track.id);
      if (artworkPath == null && !track.isOffline && _baseUrl.isNotEmpty) {
        final artworkUrl = await ref
            .read(albumArtworkResolverProvider)
            .resolve(track, baseUrl: _baseUrl);
        if (artworkUrl != null && artworkUrl.isNotEmpty) {
          artworkPath = await offlineLibrary.cacheResolvedAlbumArtwork(
            trackId: track.id,
            artworkUrl: artworkUrl,
            baseUrl: _baseUrl,
            client: _client,
          );
        }
      }
      if (artworkPath == null && track.isLocal && track.uri.isNotEmpty) {
        final embeddedPath = await ref
            .read(localAudioRepositoryProvider)
            .artworkFor(track);
        if (embeddedPath != null && embeddedPath.isNotEmpty) {
          artworkPath = track.isOffline
              ? (await offlineLibrary.persistEmbeddedArtwork(
                  track: track,
                  artworkPath: embeddedPath,
                )).cover
              : embeddedPath;
        }
      }
      if (artworkPath == null || !mounted || _current?.id != track.id) return;
      final updated = track.copyWith(cover: artworkPath);
      setState(() => _assignCurrentTrack(updated));
      _audioHandler.updateTrack(updated, artworkPath: artworkPath);
    } catch (_) {
      // A missing release cover must not interrupt audio playback.
    } finally {
      _systemArtworkRequests.remove(track.id);
    }
  }

  Future<void> _backfillDownloadedArtwork() async {
    if (_baseUrl.isEmpty || _artworkBackfillRunning) return;
    _artworkBackfillRunning = true;
    try {
      try {
        final connectivity = await Connectivity().checkConnectivity().timeout(
          const Duration(seconds: 2),
        );
        if (connectivity.isEmpty ||
            connectivity.every((result) => result == ConnectivityResult.none)) {
          return;
        }
      } catch (_) {
        // Artwork recovery is optional; never hold the offline library on a
        // connectivity plugin failure.
        return;
      }

      final offlineLibrary = ref.read(offlineLibraryProvider);
      final candidates = _offline
          .where(
            (track) =>
                track.usesVideoThumbnailArtwork &&
                RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(track.id),
          )
          .where((track) => !_artworkBackfillRequests.contains(track.id))
          .toList(growable: false);
      if (candidates.isEmpty) return;

      // Walk the full download index with only three requests in flight. A
      // fixed first-page cap caused the same early entries to occupy every
      // later backfill attempt and left older downloads with video frames.
      var nextIndex = 0;
      Future<void> worker() async {
        while (nextIndex < candidates.length) {
          if (!mounted || _navIndex != _navLibrary || _libraryIndex != 2) {
            return;
          }
          final track = candidates[nextIndex++];
          if (!_artworkBackfillRequests.add(track.id)) continue;
          try {
            var artworkPath = await offlineLibrary.cachedAlbumArtworkPath(
              track.id,
            );
            if (artworkPath == null) {
              final artworkUrl = await ref
                  .read(albumArtworkResolverProvider)
                  .resolve(track, baseUrl: _baseUrl);
              if (artworkUrl == null || artworkUrl.isEmpty) continue;
              artworkPath = await offlineLibrary.cacheResolvedAlbumArtwork(
                trackId: track.id,
                artworkUrl: artworkUrl,
                baseUrl: _baseUrl,
                client: _client,
              );
            }
            if (artworkPath != null && mounted && _current?.id == track.id) {
              final updated = track.copyWith(cover: artworkPath);
              setState(() => _assignCurrentTrack(updated));
              _audioHandler.updateTrack(updated, artworkPath: artworkPath);
            }
          } catch (_) {
            // Album art is best-effort; never block offline playback or lists.
          } finally {
            _artworkBackfillRequests.remove(track.id);
          }
        }
      }

      await Future.wait(
        List.generate(min(3, candidates.length), (_) => worker()),
      );
    } finally {
      _artworkBackfillRunning = false;
    }
  }

  List<Track> _queueForSelectedTrack(
    Track track,
    List<Track> sourceQueue, {
    required bool fromSearch,
  }) {
    final isLikedCollection =
        !fromSearch &&
        _navIndex == _navLibrary &&
        _selectedPlaylistId == null &&
        _libraryIndex == 0;
    final strictLocalCollection =
        _hasNetworkConnectivity == false ||
        track.source == 'device' ||
        track.id.startsWith('local:') ||
        (_navIndex == _navLibrary &&
            (_libraryIndex == 2 || _libraryIndex == 3));
    Track asOnlineCatalog(Track item) {
      if (item.source == 'offline' &&
          item.id.isNotEmpty &&
          !item.id.startsWith('local:')) {
        return Track(
          id: item.id,
          title: item.title,
          artist: item.artist,
          album: item.album,
          albumId: item.albumId,
          cover: item.cover,
          source: 'online',
          uri: '',
          durationSeconds: item.durationSeconds,
          modifiedAtSeconds: item.modifiedAtSeconds,
          year: item.year,
          genre: item.genre,
        );
      }
      return item;
    }

    final includeBrowseFeed =
        !fromSearch &&
        _navIndex == _navBrowse &&
        _activeGenre == null &&
        _search.text.trim().isEmpty;
    if (!isLikedCollection && !strictLocalCollection) {
      final selectedCatalog = asOnlineCatalog(track);
      final likedIds = _liked.map((item) => item.id).toSet();
      final nonLikedSuggestions = _suggestedTracks
          .where((item) => !likedIds.contains(item.id))
          .take(4);
      return PlaybackQueuePolicy.forSelection(
        selectedTrack: selectedCatalog,
        providedQueue: sourceQueue,
        discoveryCandidates: [
          ...nonLikedSuggestions,
          if (includeBrowseFeed)
            ..._online.where((item) => !likedIds.contains(item.id)).take(4),
        ],
        fromLikedCollection: false,
        trackKey: _queueTrackKey,
        likedQueueLimit: _maxLikedQueueTracks,
        discoveryQueueLimit: _maxOnlineQueueTracks,
      );
    }
    return PlaybackQueuePolicy.forSelection(
      selectedTrack: track,
      providedQueue: sourceQueue,
      discoveryCandidates: [
        if (_navIndex == _navBrowse && _activeGenre != null)
          ...sourceQueue.where((candidate) => !candidate.isLocal),
        ..._suggestedTracks,
        if (includeBrowseFeed) ..._online,
      ],
      fromLikedCollection: isLikedCollection,
      trackKey: _queueTrackKey,
      likedQueueLimit: _maxLikedQueueTracks,
      discoveryQueueLimit: _maxOnlineQueueTracks,
    );
  }

  Future<void> _play(
    Track track,
    List<Track> queue, {
    bool preserveQueue = false,
    bool useProvidedQueue = false,
    bool fromSearch = false,
    bool continueQueue = false,
    bool fromManualSkipDrain = false,
  }) async {
    if (!continueQueue || fromManualSkipDrain) {
      _invalidateQueueRefills();
    }
    if (!fromManualSkipDrain) {
      _manualSkipTimer?.cancel();
      _manualSkipTimer = null;
      _manualSkipState.clear();
    }
    final selectionGeneration = ++_playSelectionGeneration;
    if (continueQueue) preserveQueue = true;
    final isLikedCollectionPlayback =
        !fromSearch &&
        _navIndex == _navLibrary &&
        _selectedPlaylistId == null &&
        _libraryIndex == 0;
    final fixedSelectionQueue =
        useProvidedQueue ||
        _catalogEntity != null ||
        (_navIndex == _navLibrary && _selectedPlaylistId != null);
    if (!continueQueue) {
      _queueUsesLikedCollection = false;
      _queueIsFixedSelection =
          fixedSelectionQueue && !isLikedCollectionPlayback;
      _queueManuallyCleared = false;
    }
    if (!preserveQueue && !fixedSelectionQueue) {
      _queueUsesLikedCollection = isLikedCollectionPlayback;
      queue = _queueForSelectedTrack(
        track,
        queue,
        fromSearch: fromSearch || _navIndex == _navSearch,
      );
    } else if (fixedSelectionQueue && !continueQueue) {
      _queueUsesLikedCollection = false;
      if (!queue.any((item) => _queueTrackKey(item) == _queueTrackKey(track))) {
        queue = [track, ...queue];
      }
    }
    final requestTimer = Stopwatch()..start();
    _djTransitionGeneration++;
    _djMixStarting = false;
    final requestedTrackIsStrictlyLocal =
        track.source == 'device' ||
        (_navIndex == _navLibrary &&
            (_libraryIndex == 2 || _libraryIndex == 3));
    final strictLocalLibrarySession =
        _hasNetworkConnectivity == false ||
        (requestedTrackIsStrictlyLocal && !continueQueue);
    if (!continueQueue) {
      _queueIsLocalSession = strictLocalLibrarySession;
    }
    final playable = _resolveTrackForActiveConnection(track);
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
    if (!continueQueue &&
        (fromSearch ||
            (_navIndex == _navSearch && _search.text.trim().isNotEmpty))) {
      _activeSearchQueueQuery = _search.text.trim().isNotEmpty
          ? _search.text.trim()
          : _lastDiscoverQuery;
    } else if (!continueQueue) {
      _activeSearchQueueQuery = null;
    }

    final sequence = <Track>[];
    final sequenceKeys = <String>{};
    for (final item in queue) {
      final resolved = strictLocalLibrarySession
          ? _resolvePlayableTrack(item)
          : item;
      if (strictLocalLibrarySession) {
        if (!resolved.isLocal || resolved.source != playable.source) continue;
      }
      if (sequenceKeys.add(_queueDedupeKey(resolved))) sequence.add(resolved);
    }
    final queueHasOnline = sequence.any((item) => !item.isLocal);
    var activeIndex = sequence.indexWhere(
      (item) => _queueTrackKey(item) == _queueTrackKey(playable),
    );
    if (activeIndex < 0) {
      activeIndex = sequence.indexWhere(
        (item) => _queueTrackKey(item) == _queueTrackKey(track),
      );
    }
    if (activeIndex < 0) {
      final targetKey = _queueDedupeKey(playable);
      activeIndex = sequence.indexWhere(
        (item) => _queueDedupeKey(item) == targetKey,
      );
    }
    if (activeIndex >= 0) {
      sequence[activeIndex] = playable;
      sequenceKeys.add(_queueDedupeKey(playable));
    } else {
      sequence.add(playable);
      sequenceKeys.add(_queueDedupeKey(playable));
      activeIndex = sequence.length - 1;
    }
    if (!continueQueue &&
        !_queueManuallyCleared &&
        !fixedSelectionQueue &&
        !isLikedCollectionPlayback &&
        strictLocalLibrarySession &&
        sequence.length - activeIndex - 1 < 4) {
      final pool = playable.source == 'offline' ? _offline : _device;
      final recentKeys = _recent.take(15).map(_queueDedupeKey).toSet();
      final candidates = pool.where((item) {
        final key = _queueDedupeKey(item);
        return !sequenceKeys.contains(key) && !recentKeys.contains(key);
      });
      final ranked = _rankLocalQueueCandidates(candidates, playable).take(8);
      for (final item in ranked) {
        if (sequenceKeys.add(_queueDedupeKey(item))) sequence.add(item);
      }
    }
    final queueLimit = _queueUsesLikedCollection || _queueIsFixedSelection
        ? _maxLikedQueueTracks
        : _maxOnlineQueueTracks;
    final boundedSequence = PlaybackQueuePolicy.keepSelectionInWindow(
      tracks: sequence,
      selectedIndex: activeIndex,
      maximumLength: queueLimit,
    );
    var boundedActiveIndex = boundedSequence.indexWhere(
      (item) => _queueTrackKey(item) == _queueTrackKey(playable),
    );
    if (boundedActiveIndex < 0) {
      final targetKey = _queueDedupeKey(playable);
      boundedActiveIndex = boundedSequence.indexWhere(
        (item) => _queueDedupeKey(item) == targetKey,
      );
    }
    setState(() {
      _assignCurrentTrack(playable);
      _queue = boundedSequence.toList(growable: false);
      _queueIndex = max(0, boundedActiveIndex);
      _lyrics = [];
      _lyricsLoading = false;
      _lyricsError = null;
      _lyricsTrackId = playable.id;
      _lyricsRequestGeneration++;
      _preparingTrackId = playable.id;
    });
    _publishQueueSnapshot();
    unawaited(_saveLibrary());
    try {
      // Replacing a completed player can emit a state update while the old
      // source still reports `completed`. Suppress that completion so it
      // cannot enqueue an automatic Next over the listener's selection.
      _handlingCompletedState = true;
      await _playback.playTrack(
        track: playable,
        baseUrl: _baseUrl,
        volume: _volume,
        // A downloaded selection must remain on its local file. Merely
        // enabling Wi-Fi/mobile data is not consent to replace it with a
        // network stream, which can stall or keep buffering for that item.
        offlineFallback: playable.isLocal
            ? null
            : _offline.where((item) => item.id == playable.id).firstOrNull,
      );
      if (selectionGeneration != _playSelectionGeneration) return;
      _updateSystemTrack(playable);
      _recordTrackPlay(playable);
      unawaited(_saveLibrary());
      developer.log(
        'stage=flutter_play_command_returned source=${playable.source} '
        'track=${playable.id} ms=${requestTimer.elapsedMilliseconds}',
        name: 'luma.audio.performance',
      );
      unawaited(_ensureQueueBuffer());
      if (_queueIsLocalSession &&
          playable.isLocal &&
          !queueHasOnline &&
          !_queueIsFixedSelection) {
        _ensureLocalQueueBuffer();
      }
      final nextIndex = _currentQueueIndex + 1;
      if (nextIndex > 0 && nextIndex < _queue.length) {
        unawaited(_prepareNextTrack(_queue[nextIndex]));
        _warmTracksForFastStart(_queue.skip(nextIndex + 1), limit: 2);
      }
    } catch (error) {
      if (selectionGeneration != _playSelectionGeneration) return;
      _handlingCompletedState = false;
      developer.log(
        'stage=playback_failed source=${playable.source} track=${playable.id}',
        name: 'luma.audio.playback',
        error: error,
      );
      _showFeedback(
        '“${playable.title}” could not be played. Its source may be unavailable; check your connection or try another version.',
      );
    } finally {
      if (mounted &&
          selectionGeneration == _playSelectionGeneration &&
          _preparingTrackId == playable.id) {
        setState(() => _preparingTrackId = null);
      }
    }
  }

  Future<void> _togglePlayback() async {
    if (_current == null) return;
    if (_playback.isPlaying) {
      await _playback.pause();
    } else if (_player.processingState == ProcessingState.idle) {
      await _play(
        _current!,
        _queue.isEmpty ? _visibleTracks : _queue,
        continueQueue: _queue.isNotEmpty,
      );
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

  void _scheduleManualSkip(Track track, int index) {
    _manualSkipState.schedule(track, index);
    if (mounted) {
      final resolved = _resolveTrackForActiveConnection(track);
      setState(() {
        _assignCurrentTrack(resolved);
        _queueIndex = index;
        _preparingTrackId = resolved.id;
      });
      _publishQueueSnapshot();
    }
    _manualSkipTimer?.cancel();
    _manualSkipTimer = Timer(
      const Duration(milliseconds: 75),
      () => unawaited(_drainManualSkips()),
    );
  }

  Future<void> _drainManualSkips() async {
    if (!mounted) return;
    final request = _manualSkipState.takePending(_queue, _queueTrackKey);
    if (request == null) return;

    _manualSkipTimer = null;
    final generation = ++_manualSkipDrainGeneration;
    try {
      await _play(
        request.track,
        _queue,
        continueQueue: true,
        fromManualSkipDrain: true,
      );
    } finally {
      if (mounted && generation == _manualSkipDrainGeneration) {
        if (_manualSkipState.hasPending) {
          _manualSkipTimer?.cancel();
          _manualSkipTimer = Timer(
            const Duration(milliseconds: 60),
            () => unawaited(_drainManualSkips()),
          );
        } else {
          _manualSkipState.finish();
        }
      }
    }
  }

  void _step(int direction) {
    if (_current == null) return;
    if (_queueManuallyCleared && direction > 0) {
      if (mounted) {
        setState(
          () => _message = 'Your queue is empty. Choose a song to continue.',
        );
      }
      return;
    }
    final queueHasOnline = _queue.any((item) => !item.isLocal);
    final localSession =
        _queueIsLocalSession && _current!.isLocal && !queueHasOnline;
    final activeSkip = _manualSkipState.active;
    final pendingIndex = activeSkip == null
        ? -1
        : _queue.indexWhere(
            (item) =>
                _queueDedupeKey(item) == _queueDedupeKey(activeSkip.track),
          );
    var currentIndex = pendingIndex >= 0
        ? pendingIndex
        : activeSkip?.index ?? _currentQueueIndex;
    if (currentIndex < 0 && _queue.isNotEmpty) {
      currentIndex = _queueIndex.clamp(0, _queue.length - 1).toInt();
    }
    if (_playback.isTransitioning) {
      // Coalesce quick skips and only replace the active source after the
      // previous source change has completed.
      final index = _adjacentQueueIndex(
        currentIndex,
        direction.sign,
        localOnly: localSession,
        source: localSession ? _current!.source : null,
      );
      if (index >= 0) {
        _scheduleManualSkip(_queue[index], index);
      }
      return;
    }
    if (localSession) {
      var localIndex = _adjacentQueueIndex(
        currentIndex,
        direction.sign,
        localOnly: true,
        source: _current!.source,
      );
      if (localIndex < 0 && direction > 0 && !_queueIsFixedSelection) {
        _ensureLocalQueueBuffer();
        // Refilling can compact the queue around the active track. Resolve its
        // new position before choosing a destination; the old index could now
        // point beyond the queue or skip several songs.
        currentIndex = _currentQueueIndex;
        localIndex = _adjacentQueueIndex(
          currentIndex,
          1,
          localOnly: true,
          source: _current!.source,
        );
      }
      if (localIndex >= 0) {
        _scheduleManualSkip(_queue[localIndex], localIndex);
      } else if (direction < 0) {
        unawaited(_restartRepeatedTrack());
      } else if (direction > 0 && mounted) {
        setState(
          () => _message = _queueIsFixedSelection
              ? 'End of this playlist or mix.'
              : 'End of this local listening queue.',
        );
      }
      return;
    }
    if (direction < 0) {
      if (currentIndex <= 0) {
        unawaited(_restartRepeatedTrack());
        return;
      }
      final previousIndex = currentIndex - 1;
      _scheduleManualSkip(_queue[previousIndex], previousIndex);
      return;
    }
    final firstUpcoming = currentIndex + 1;
    if (firstUpcoming >= _queue.length) {
      if (_queueIsFixedSelection) {
        if (mounted) setState(() => _message = 'End of this playlist or mix.');
        return;
      }
      if (_queueUsesLikedCollection) {
        if (mounted) setState(() => _message = 'End of your liked songs.');
        return;
      }
      unawaited(_fetchMoreDiscover(autoplay: true, quiet: true));
      return;
    }
    // Shuffle is applied to the upcoming queue when the mode changes. Advancing
    // sequentially through that reordered list keeps the visible queue and the
    // Previous button aligned with what actually played.
    _scheduleManualSkip(_queue[firstUpcoming], firstUpcoming);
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

  Future<void> _importYouTubeLikes() async {
    final knownTracks = <Track>[
      ..._online,
      ..._suggestedTracks,
      ..._recent,
      ..._liked,
      ..._offline,
      ..._device,
      for (final playlist in _playlists) ...playlist.tracks,
    ];
    final imported = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => ValueListenableBuilder<Color>(
        valueListenable: widget.artworkAccent,
        builder: (context, accent, _) => Theme(
          data: _themeWithAccent(dialogContext, accent),
          child: YouTubeLikesImportDialog(
            accountRepository: ref.read(accountRepositoryProvider),
            client: _client,
            linkedGoogleEmail: _googleAccount?.email,
            alreadyLikedIds: _liked.map((track) => track.id).toSet(),
            knownTracks: knownTracks,
            onImport: _persistImportedYouTubeLikes,
          ),
        ),
      ),
    );
    if (!mounted || imported != true) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('New YouTube Music likes were added to Favorites.'),
      ),
    );
  }

  Future<void> _persistImportedYouTubeLikes(List<Track> tracks) async {
    final existingIds = _liked.map((track) => track.id).toSet();
    final additions = <Track>[
      for (final track in tracks)
        if (track.id.isNotEmpty && existingIds.add(track.id)) track,
    ];
    if (additions.isEmpty) return;

    final now = DateTime.now().millisecondsSinceEpoch;
    final likedChanges = _likedChanges.map(
      (id, change) => MapEntry(id, Map<String, dynamic>.of(change)),
    );
    setState(() {
      _liked = [...additions, ..._liked];
      for (var index = 0; index < additions.length; index++) {
        final track = additions[index];
        _removedLikedIds.remove(track.id);
        likedChanges[track.id] = {'liked': true, 'updatedAt': now + index};
      }
      _likedChanges = likedChanges;
    });

    await _saveLibrary(syncCloud: false);
    final profileId = _cloudProfileId;
    if (profileId == null || _googleAccount == null) return;
    try {
      await ref
          .read(profileSyncRepositoryProvider)
          .saveSnapshot(profileId, _cloudSnapshot());
    } catch (_) {
      if (mounted) {
        setState(() {
          _message =
              'Favorites are saved on this device and will sync when online.';
        });
      }
    }
  }

  Future<void> _importPlaylist() async {
    final urlController = TextEditingController();
    final repository = PlaylistImportRepository(_client, _baseUrl);
    final imported = await showDialog<Object>(
      context: context,
      builder: (dialogContext) {
        var busy = false;
        var error = '';
        return ValueListenableBuilder<Color>(
          valueListenable: widget.artworkAccent,
          builder: (context, accent, _) => Theme(
            data: _themeWithAccent(dialogContext, accent),
            child: StatefulBuilder(
              builder: (context, setDialogState) {
                final spotifyArtistId =
                    PlaylistImportRepository.spotifyArtistId(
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
                              hintText: 'Spotify or YouTube Music URL',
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
                      onPressed: busy
                          ? null
                          : () => Navigator.pop(dialogContext),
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
            ),
          ),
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
      _selectedLibraryTrackIds.clear();
      _selectedPlaylistId = playlist.id;
      _clearLibraryTrackSearch();
      _navIndex = _navLibrary;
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
    var latestImport = imported;
    var wasSaved = playlistSaved;
    var retrying = false;
    var retryCompleted = 0;
    var retryTotal = 0;
    var retryMessage = '';
    final alreadySearched = <String>{};
    String retryKey(UnmatchedPlaylistTrack track) =>
        '${track.title.trim().toLowerCase()}|${track.artist.trim().toLowerCase()}';
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final diagnosticSections =
              <
                    ({
                      String title,
                      int count,
                      List<UnmatchedPlaylistTrack> tracks,
                    })
                  >[
                    (
                      title: 'Not found in Luma',
                      count: latestImport.unmatchedCount,
                      tracks: latestImport.unmatched,
                    ),
                    (
                      title: 'Unavailable from source',
                      count: latestImport.unavailableCount,
                      tracks: latestImport.unavailable,
                    ),
                    (
                      title: 'Unsupported source items',
                      count: latestImport.unsupportedCount,
                      tracks: latestImport.unsupported,
                    ),
                    (
                      title: 'Already in this playlist',
                      count: latestImport.duplicateCount,
                      tracks: latestImport.duplicates,
                    ),
                  ]
                  .where((section) => section.count > 0)
                  .toList(growable: false);
          final listHeight = min(
            360.0,
            MediaQuery.sizeOf(dialogContext).height * .42,
          );
          final retryableCount = latestImport.unmatched
              .where((track) => !alreadySearched.contains(retryKey(track)))
              .length;

          return AlertDialog(
            title: Text(wasSaved ? 'Playlist imported' : 'No tracks matched'),
            content: SizedBox(
              width: 460,
              height: min(560.0, MediaQuery.sizeOf(dialogContext).height * .68),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      wasSaved
                          ? '${latestImport.matchedCount} of ${latestImport.sourceTrackCount} ${latestImport.sourceTrackCount == 1 ? 'track' : 'tracks'} matched in Luma.'
                          : 'Luma could not find a playable match for ${latestImport.sourceTrackCount == 1 ? 'this track' : 'any of the ${latestImport.sourceTrackCount} tracks'}.',
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Checked ${latestImport.checkedTrackCount}: ${latestImport.matchedCount} imported · ${latestImport.unmatchedCount} not found · ${latestImport.duplicateCount} duplicates · ${latestImport.unavailableCount} unavailable · ${latestImport.unsupportedCount} unsupported.',
                      style: Theme.of(dialogContext).textTheme.bodySmall,
                    ),
                    if (retrying) ...[
                      const SizedBox(height: 12),
                      LinearProgressIndicator(
                        value: retryTotal == 0
                            ? null
                            : retryCompleted / retryTotal,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Searching $retryCompleted of $retryTotal songs…',
                        style: Theme.of(dialogContext).textTheme.bodySmall,
                      ),
                    ],
                    if (retryMessage.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        retryMessage,
                        style: Theme.of(dialogContext).textTheme.bodySmall
                            ?.copyWith(
                              color: retryMessage.startsWith('Could not')
                                  ? Theme.of(dialogContext).colorScheme.error
                                  : null,
                            ),
                      ),
                    ],
                    if (latestImport.unprocessedTrackCount > 0) ...[
                      const SizedBox(height: 10),
                      Text(
                        '${latestImport.unprocessedTrackCount} source tracks were not returned by the provider. Luma could not inspect them; they are not counted as “not found.”',
                        style: Theme.of(dialogContext).textTheme.bodySmall
                            ?.copyWith(
                              color: Theme.of(dialogContext)
                                  .colorScheme
                                  .tertiary,
                            ),
                      ),
                    ],
                    if (latestImport.accountingGapCount > 0) ...[
                      const SizedBox(height: 8),
                      Text(
                        '${latestImport.accountingGapCount} returned entries could not be classified. They were not marked as imported.',
                        style: Theme.of(dialogContext).textTheme.bodySmall
                            ?.copyWith(
                              color: Theme.of(dialogContext).colorScheme.error,
                            ),
                      ),
                    ],
                    if (latestImport.truncated) ...[
                      const SizedBox(height: 8),
                      Text(
                        latestImport.checkedTrackCount >= 2000
                            ? 'Luma’s import limit is 2,000 tracks per playlist. Checked ${latestImport.checkedTrackCount} of ${latestImport.sourceTrackCount} source tracks.'
                            : 'The source returned ${latestImport.checkedTrackCount} of ${latestImport.sourceTrackCount} tracks. The import is incomplete; try again later or split the source playlist.',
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
                                        if (track.artist.isNotEmpty)
                                          track.artist,
                                        if (track.reason.isNotEmpty)
                                          track.reason,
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
              if (latestImport.unmatchedCount > 0 && retryableCount > 0)
                TextButton.icon(
                  onPressed: retrying
                      ? null
                      : () async {
                          setDialogState(() {
                            retrying = true;
                            retryCompleted = 0;
                            retryTotal = min(50, retryableCount);
                            retryMessage = '';
                          });
                          try {
                            final result =
                                await PlaylistImportRepository(
                                  _client,
                                  _baseUrl,
                                ).retryUnmatched(
                                  latestImport,
                                  alreadySearched: alreadySearched,
                                  onProgress: (completed, total) {
                                    if (!dialogContext.mounted) return;
                                    setDialogState(() {
                                      retryCompleted = completed;
                                      retryTotal = total;
                                    });
                                  },
                                );
                            alreadySearched.addAll(result.attemptedKeys);
                            latestImport = result.playlist;
                            if (latestImport.tracks.isNotEmpty) {
                              await _saveRetriedPlaylistImport(latestImport);
                              wasSaved = true;
                            }
                            if (dialogContext.mounted) {
                              setDialogState(() {
                                retryMessage = result.recoveredCount > 0
                                    ? '${result.recoveredCount} additional ${result.recoveredCount == 1 ? 'song was' : 'songs were'} added to the playlist.'
                                    : result.failedSearchCount > 0
                                    ? '${result.failedSearchCount} searches could not reach the catalog. You can retry them.'
                                    : 'No stronger title and artist matches were found.';
                              });
                            }
                          } catch (error) {
                            if (dialogContext.mounted) {
                              setDialogState(() {
                                retryMessage =
                                    'Could not retry matches: $error';
                              });
                            }
                          } finally {
                            if (dialogContext.mounted) {
                              setDialogState(() => retrying = false);
                            }
                          }
                        },
                  icon: retrying
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_rounded),
                  label: Text(
                    retrying
                        ? 'Retrying…'
                        : 'Retry up to ${min(50, retryableCount)}',
                  ),
                ),
              FilledButton(
                onPressed: retrying ? null : () => Navigator.pop(dialogContext),
                child: const Text('Done'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _saveRetriedPlaylistImport(ImportedPlaylist imported) async {
    if (imported.tracks.isEmpty) return;
    final importDescription =
        'Imported from ${imported.provider == 'spotify' ? 'Spotify' : 'YouTube Music'} · ${imported.sourceUrl}';
    final existing = _playlists
        .where((playlist) => playlist.description == importDescription)
        .firstOrNull;
    final existingIds =
        existing?.tracks.map((track) => track.id).toSet() ?? <String>{};
    final additions = imported.tracks
        .where((track) => existingIds.add(track.id))
        .toList(growable: false);
    if (existing != null && additions.isEmpty) return;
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
    if (!mounted) return;
    setState(() {
      _playlists = existing == null
          ? [..._playlists, playlist]
          : _playlists
                .map((item) => item.id == playlist.id ? playlist : item)
                .toList(growable: false);
      _selectedLibraryTrackIds.clear();
      _selectedPlaylistId = playlist.id;
      _clearLibraryTrackSearch();
      _navIndex = _navLibrary;
      _libraryIndex = 4;
    });
    await _saveLibrary();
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
      backgroundColor: LumaTokens.of(context).surface,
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
                              decoration: InputDecoration(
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
                              activeThumbColor: LumaTokens.of(context).canvas,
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
                                      foregroundColor: LumaColors.onAccent(
                                        widget.artworkAccent.value,
                                      ),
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
      _selectedLibraryTrackIds.clear();
      _selectedPlaylistId = null;
      _clearLibraryTrackSearch();
      _libraryIndex = 4;
      _navIndex = _navLibrary;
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

  Future<int> _addTracksToPlaylist(
    Playlist playlist,
    List<Track> tracks,
  ) async {
    final alreadySaved = playlist.tracks.map((track) => track.id).toSet();
    final additions = <Track>[];
    for (final track in tracks) {
      if (track.id.isNotEmpty && alreadySaved.add(track.id)) {
        additions.add(track);
      }
    }
    if (additions.isEmpty) return 0;
    setState(() {
      _playlists = _playlists.map((item) {
        if (item.id != playlist.id) return item;
        return item.copyWith(tracks: [...item.tracks, ...additions]);
      }).toList();
    });
    await _saveLibrary();
    return additions.length;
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
    final isCurrentTrack = _current?.id == track.id;
    _trackActionsForCurrentId = isCurrentTrack ? track.id : null;
    BuildContext? actionSheetContext;
    void closeActionSheet() {
      final sheetContext = actionSheetContext;
      if (sheetContext == null || !sheetContext.mounted) return;
      final route = ModalRoute.of(sheetContext);
      if (route == null || !route.isActive) return;
      final navigator = Navigator.of(sheetContext);
      if (route.isCurrent) {
        navigator.pop();
      } else {
        navigator.removeRoute(route);
      }
    }

    int? action;
    try {
      action = await showModalBottomSheet<int>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        sheetAnimationStyle: _sheetAnimation(context),
        builder: (sheetContext) {
          actionSheetContext = sheetContext;
          if (isCurrentTrack) _closeTrackActionsSheet = closeActionSheet;
          return ValueListenableBuilder<Color>(
            valueListenable: widget.artworkAccent,
            builder: (context, accent, _) => Theme(
              data: _themeWithAccent(sheetContext, accent),
              child: SafeArea(
                top: false,
                bottom: false,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(sheetContext).height * .82,
                  ),
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      12,
                      0,
                      12,
                      MediaQuery.viewPaddingOf(sheetContext).bottom + 16,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.fromLTRB(4, 2, 4, 10),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: LumaTokens.of(context).surfaceRaised,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              TrackCover(
                                track: track,
                                size: 52,
                                radius: 8,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      track.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(sheetContext)
                                          .textTheme
                                          .titleMedium,
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      track.artist,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(sheetContext)
                                          .textTheme
                                          .bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                          child: Row(
                            children: [
                              for (final item in <({
                                String label,
                                IconData icon,
                                bool active,
                                VoidCallback? onTap,
                              })>[
                                (
                                  label: 'Play next',
                                  icon: Icons.playlist_play_rounded,
                                  active: false,
                                  onTap: () => Navigator.pop(sheetContext, 1),
                                ),
                                (
                                  label: 'Queue',
                                  icon: Icons.queue_music_rounded,
                                  active: false,
                                  onTap: () => Navigator.pop(sheetContext, 4),
                                ),
                                (
                                  label: _isLiked(track) ? 'Liked' : 'Like',
                                  icon: _isLiked(track)
                                      ? Icons.favorite_rounded
                                      : Icons.favorite_border_rounded,
                                  active: _isLiked(track),
                                  onTap: () {
                                    Navigator.pop(sheetContext);
                                    _toggleLike(track);
                                  },
                                ),
                                (
                                  label: _offline.any(
                                    (offline) => offline.id == track.id,
                                  )
                                      ? 'Saved'
                                      : 'Offline',
                                  icon: _offline.any(
                                    (offline) => offline.id == track.id,
                                  )
                                      ? Icons.download_done_rounded
                                      : Icons.download_rounded,
                                  active: _offline.any(
                                    (offline) => offline.id == track.id,
                                  ),
                                  onTap: track.isLocal &&
                                          !_offline.any(
                                            (offline) => offline.id == track.id,
                                          )
                                      ? null
                                      : () => Navigator.pop(sheetContext, 0),
                                ),
                              ]) ...[
                                if (item.label != 'Play next')
                                  const SizedBox(width: 6),
                                Expanded(
                                  child: Material(
                                    color: item.active
                                        ? LumaColors.ink
                                        : LumaTokens.of(context).surfaceRaised,
                                    borderRadius: BorderRadius.circular(10),
                                    clipBehavior: Clip.antiAlias,
                                    child: InkWell(
                                      onTap: item.onTap,
                                      borderRadius: BorderRadius.circular(10),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 10,
                                          horizontal: 4,
                                        ),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              item.icon,
                                              size: 20,
                                              color: item.active
                                                  ? Colors.black
                                                  : item.onTap == null
                                                  ? LumaColors.muted
                                                  : LumaColors.ink,
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              item.label,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: item.active
                                                    ? Colors.black
                                                    : item.onTap == null
                                                    ? LumaColors.muted
                                                    : LumaColors.ink,
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        Material(
                          color: LumaTokens.of(context).surfaceRaised,
                          borderRadius: BorderRadius.circular(LumaRadii.card),
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ListTile(
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                minVerticalPadding: 12,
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
                                        !_offline.any(
                                          (item) => item.id == track.id,
                                        )
                                    ? null
                                    : () => Navigator.pop(sheetContext, 0),
                              ),
                              const Divider(
                                height: 1,
                                color: LumaColors.border,
                                indent: 52,
                              ),
                              ListTile(
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                minVerticalPadding: 12,
                                leading: const Icon(Icons.playlist_add_rounded),
                                title: const Text('Play next'),
                                subtitle: const Text(
                                  'Add to the listening sequence',
                                ),
                                onTap: () => Navigator.pop(sheetContext, 1),
                              ),
                              const Divider(
                                height: 1,
                                color: LumaColors.border,
                                indent: 52,
                              ),
                              ListTile(
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                minVerticalPadding: 12,
                                leading: const Icon(
                                  Icons.bookmark_add_outlined,
                                ),
                                title: const Text('Listen later'),
                                subtitle: const Text(
                                  'Add to the end of the listening sequence',
                                ),
                                onTap: () => Navigator.pop(sheetContext, 4),
                              ),
                              const Divider(
                                height: 1,
                                color: LumaColors.border,
                                indent: 52,
                              ),
                              ListTile(
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                minVerticalPadding: 12,
                                leading: const Icon(Icons.playlist_add_rounded),
                                title: const Text('Add to playlist'),
                                subtitle: Text(
                                  _playlists.isEmpty
                                      ? 'Choose or create a playlist'
                                      : '${_playlists.length} ${_playlists.length == 1 ? 'playlist' : 'playlists'} available',
                                ),
                                onTap: () => Navigator.pop(sheetContext, 2),
                              ),
                              const Divider(
                                height: 1,
                                color: LumaColors.border,
                                indent: 52,
                              ),
                              ListTile(
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                minVerticalPadding: 12,
                                leading: const Icon(Icons.add_rounded),
                                title: const Text('New playlist'),
                                subtitle: const Text('Start with this song'),
                                onTap: () => Navigator.pop(sheetContext, 3),
                              ),
                              if (LumaShareLinks.canShareTrack(track)) ...[
                                const Divider(
                                  height: 1,
                                  color: LumaColors.border,
                                  indent: 52,
                                ),
                                ListTile(
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  minVerticalPadding: 12,
                                  leading: const Icon(Icons.link_rounded),
                                  title: const Text('Copy song link'),
                                  subtitle: const Text(
                                    'Open this track on the Luma website',
                                  ),
                                  onTap: () => Navigator.pop(sheetContext, 5),
                                ),
                              ],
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
        },
      );
    } finally {
      if (identical(_closeTrackActionsSheet, closeActionSheet)) {
        _closeTrackActionsSheet = null;
      }
      if (_trackActionsForCurrentId == track.id) {
        _trackActionsForCurrentId = null;
      }
    }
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

  Future<void> _showPlaylistPicker(Track track) =>
      _showPlaylistPickerForTracks([track]);

  Future<void> _showPlaylistPickerForTracks(List<Track> tracks) async {
    if (tracks.isEmpty) return;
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
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      tracks.length == 1
                          ? '${tracks.first.title} · ${tracks.first.artist}'
                          : '${_songCount(tracks.length)} selected',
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
                                final existingIds = playlist.tracks
                                    .map((item) => item.id)
                                    .toSet();
                                final alreadyAdded = tracks.every(
                                  (track) => existingIds.contains(track.id),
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
      await _createPlaylist(initialTracks: tracks);
      return;
    }
    final playlist = _playlists.where((item) => item.id == action).firstOrNull;
    if (playlist == null) return;
    final addedCount = await _addTracksToPlaylist(playlist, tracks);
    if (_selectedLibraryTrackIds.isNotEmpty) {
      setState(_selectedLibraryTrackIds.clear);
    }
    if (mounted) {
      setState(() {
        _message = addedCount == 0
            ? 'Those songs are already in ${playlist.name}.'
            : 'Added ${_songCount(addedCount)} to ${playlist.name}.';
      });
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
    for (final candidate in bundle.tracks) {
      if (candidate.isLocal || candidate.id.length != 11) continue;
      if (LyricCatalogMatcher.matches(track, candidate)) return candidate;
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
      var offlineLyricsNeedRefresh = false;
      if (track.source == 'offline') {
        final library = ref.read(offlineLibraryProvider);
        // Previously cached lyrics for this recording were misattributed.
        if (track.id != '_tUOs5PAGqs') {
          lines = await library.readLyrics(track);
        }
        offlineLyricsNeedRefresh = !await library.hasCurrentLyrics(track);
        if (lines.isEmpty && track.id != '_tUOs5PAGqs') {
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
      if (lines.isEmpty || embeddedLyricsNeedSync || offlineLyricsNeedRefresh) {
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
                (offlineLyricsNeedRefresh ||
                    lines.isEmpty ||
                    catalogLines.any((line) => line.isTimed))) {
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

  bool _libraryTrackCacheMatches(List<Track> source, String query) =>
      identical(_cachedVisibleCollection, source) &&
      _cachedVisibleLibraryIndex == _libraryIndex &&
      _cachedVisiblePlaylistId == _selectedPlaylistId &&
      _cachedVisibleQuery == query &&
      _cachedVisibleSearchWithin == _librarySearchWithin &&
      _cachedVisibleSort == _libraryTrackSort &&
      _cachedVisibleDeviceSort == _deviceSort &&
      _cachedVisibleTracks != null;

  void _primeLibraryTrackCaches() {
    if (!mounted || _primingLibraryTrackCache || _navIndex != _navLibrary) {
      return;
    }
    final source = _libraryCollectionTracks;
    final query = _libraryTrackQuery.trim().toLowerCase();
    if (_libraryTrackCacheMatches(source, query)) return;

    _primingLibraryTrackCache = true;
    try {
      _prepareLibraryTrackMetadata(source);
      final tracks = _sortLibraryTracks(source);
      _cachedVisibleCollection = source;
      _cachedVisibleLibraryIndex = _libraryIndex;
      _cachedVisiblePlaylistId = _selectedPlaylistId;
      _cachedVisibleQuery = query;
      _cachedVisibleSearchWithin = _librarySearchWithin;
      _cachedVisibleSort = _libraryTrackSort;
      _cachedVisibleDeviceSort = _deviceSort;
      _cachedVisibleTracks = tracks;
      _cachedLetterIndexSource = tracks;
      _cachedLetterIndex = LibraryLetterIndex.fromLetters(
        tracks.map((track) => _metadataForLibraryTrack(track).letter),
      );
    } finally {
      _primingLibraryTrackCache = false;
    }
  }

  List<Track> get _visibleTracks {
    if (_navIndex != _navLibrary) return _online;
    final source = _libraryCollectionTracks;
    final query = _libraryTrackQuery.trim().toLowerCase();
    if (_libraryTrackCacheMatches(source, query)) return _cachedVisibleTracks!;
    // State changes prime this cache synchronously before Flutter schedules
    // their frame. This fallback only covers the initial empty state.
    return source;
  }

  double _bottomScrollClearance(BuildContext context) => 24.0;

  double _sheetBottomClearance(BuildContext context) =>
      MediaQuery.paddingOf(context).bottom + 24;

  AnimationStyle _sheetAnimation(BuildContext context) => AnimationStyle(
    curve: LumaMotion.enterCurve,
    duration: LumaMotion.duration(context, LumaMotion.sheet),
    reverseCurve: LumaMotion.exitCurve,
    reverseDuration: LumaMotion.duration(context, LumaMotion.sheetDismiss),
  );

  void _changeNav(
    int value, {
    bool fetchBrowseIfEmpty = true,
    bool fetchSearchWhenActive = true,
    bool recordHistory = true,
  }) {
    if (value != _navIndex) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
    if (value == _navSearch && value != _navIndex) {
      _activeSuggestionQuery = null;
    }
    if (value != _navSearch && _navIndex == _navSearch) {
      _isSearchActive = false;
    }
    final isPrimaryDestination = value >= _navBrowse && value <= _navMore;
    final isCurrentPrimaryDestination =
        _navIndex >= _navBrowse && _navIndex <= _navMore;
    if (recordHistory &&
        value != _navIndex &&
        isPrimaryDestination &&
        isCurrentPrimaryDestination) {
      _navigationHistory.add(_navIndex);
      if (_navigationHistory.length > 12) _navigationHistory.removeAt(0);
    }
    if (_navIndex == _navLibrary && value != _navLibrary) {
      _libraryFilterHistory.clear();
    }
    setState(() {
      if (value != _navLibrary || _navIndex != _navLibrary) {
        _resetLibraryScrubberState();
      }
      if (value != _navLibrary) _selectedLibraryTrackIds.clear();
      _navIndex = value;
      _message = '';
      _catalogEntity = null;
      _albumDetails = null;
      _artistDetails = null;
      _catalogError = null;
      _catalogHistory.clear();
    });
    _animatePrimaryPageTo(value);
    if (fetchSearchWhenActive &&
        value == _navSearch &&
        _search.text.trim().isNotEmpty &&
        _baseUrl.isNotEmpty) {
      _searchOnline(_search.text);
    } else if (fetchBrowseIfEmpty &&
        value == _navBrowse &&
        _online.isEmpty &&
        _baseUrl.isNotEmpty) {
      _searchOnline(_lastDiscoverQuery);
    }
    if (value == _navLibrary && _libraryIndex == 3 && !_deviceLoaded) {
      _loadDevice();
    }
    if (value == _navLibrary) _scheduleLibraryScrubberVisibilityCheck();
  }

  void _animatePrimaryPageTo(int value) {
    if (value < _navBrowse ||
        value > _navMore ||
        !_pageController.hasClients ||
        _pageController.page?.round() == value) {
      return;
    }
    final currentPage = _pageController.page?.round() ?? value;
    if (MediaQuery.disableAnimationsOf(context) ||
        (currentPage - value).abs() > 1) {
      _pageController.jumpToPage(value);
      return;
    }
    unawaited(
      _pageController.animateToPage(
        value,
        duration: LumaMotion.duration(context, LumaMotion.ui),
        curve: LumaMotion.enterCurve,
      ),
    );
  }

  bool get _canSwipePrimaryNavigation =>
      !_playerOpen &&
      _navIndex >= _navBrowse &&
      _navIndex <= _navMore &&
      _primaryNavigationIndex >= _navBrowse &&
      _primaryNavigationIndex <= _navMore &&
      _catalogEntity == null &&
      !(_navIndex == _navSearch && _activeGenre != null) &&
      !(_navIndex == _navLibrary && _selectedPlaylistId != null) &&
      !(_navIndex == _navSearch && _isSearchActive);

  void _goToBrowseHome() {
    _navigationHistory.clear();
    _libraryFilterHistory.clear();
    _liveSearchTimer?.cancel();
    _activeSuggestionQuery = null;
    _searchSuggestionGeneration++;
    final wasBrowseLanding =
        _navIndex == 0 &&
        !_isSearchActive &&
        _activeGenre == null &&
        _catalogEntity == null;
    _searchBarFocusNode.unfocus();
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
          _isSearchActive = false;
          _liveSuggestionBundle = null;
          _liveSuggestionLoading = false;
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
        _animatePrimaryPageTo(_navBrowse);
        if (_suggestedTracks.isEmpty && _baseUrl.isNotEmpty) {
          unawaited(_loadPersonalizedRecommendations(force: true));
        }
      }
    }

    navigateHome();
  }

  int _takePreviousNavigation() {
    while (_navigationHistory.isNotEmpty) {
      final previous = _navigationHistory.removeLast();
      if (previous != _navIndex) return previous;
    }
    return _navBrowse;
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
        backgroundColor: LumaTokens.of(context).surface,
        builder: (sheetContext) => ValueListenableBuilder<Color>(
          valueListenable: widget.artworkAccent,
          builder: (context, accent, _) => Theme(
            data: _themeWithAccent(sheetContext, accent),
            child: ListenTogetherSheet(
              track: track,
              canCreateRoom:
                  track != null && ListeningRoomTrackPolicy.canShare(track),
              roomState: _listenTogetherView,
              onJoinRoom: _joinListeningRoom,
              onCreateRoom: (minutes) =>
                  _createListeningRoom(durationMinutes: minutes),
              onShareRoom: _shareListeningRoom,
              onLeaveRoom: _leaveListeningRoom,
              onSearchRequestTracks: _searchListeningRoomTracks,
              onRequestTrack: _requestListeningRoomTrack,
              onResolveTrackRequest: _resolveListeningRoomTrackRequest,
              canQueueRequest: _canQueueListeningRoomRequest,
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
    _listenTogetherView.value = ListenTogetherViewState(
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
      _listenTogetherView.value = ListenTogetherViewState(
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

  Future<List<Track>> _searchListeningRoomTracks(String query) async {
    if (_baseUrl.isEmpty) {
      throw StateError('Connect to the Luma catalog to search for a song.');
    }
    final bundle = await LumaApi(_client, _baseUrl).searchBundle(
      query,
      trackLimit: 10,
      entityLimit: 1,
      timeout: const Duration(seconds: 15),
    );
    return bundle.tracks
        .where(ListeningRoomTrackPolicy.canBeRequested)
        .take(8)
        .toList(growable: false);
  }

  Future<void> _requestListeningRoomTrack(Track track) async {
    final state = _listenTogetherView.value;
    final code = state.roomCode;
    if (state.isHost ||
        code == null ||
        !ListeningRoomTrackPolicy.canBeRequested(track)) {
      return;
    }
    if (_listeningRoomRequestInFlight) return;
    _listeningRoomRequestInFlight = true;
    try {
      final snapshot = await _listeningRoomRepository.requestTrack(
        code: code,
        track: track,
        displayName: _profileName,
      );
      if (!mounted || _listenTogetherView.value.roomCode != code) return;
      _listenTogetherView.value = ListenTogetherViewState(
        snapshot: snapshot,
        roomCode: code,
        inviteLink: state.inviteLink,
        message: 'Song request sent to the host.',
      );
    } catch (error) {
      if (mounted && _listenTogetherView.value.roomCode == code) {
        _setListeningRoomFailure(error, roomCode: code, preserveRoom: true);
      }
    } finally {
      _listeningRoomRequestInFlight = false;
    }
  }

  bool _canQueueListeningRoomRequest(Track track) {
    final current = _current;
    final playable = _resolveTrackForActiveConnection(track);
    if (_queue.any((queued) => queued.id == playable.id) ||
        current?.id == playable.id) {
      return false;
    }
    if (current?.isLocal == true) {
      return playable.isLocal && playable.source == current!.source;
    }
    return !playable.isLocal;
  }

  Future<void> _resolveListeningRoomTrackRequest(
    ListeningRoomTrackRequest request,
    ListeningRoomRequestAction action,
  ) async {
    final state = _listenTogetherView.value;
    final code = state.roomCode;
    if (!state.isHost || code == null || !request.isPending) return;
    if (_listeningRoomRequestInFlight) return;
    _listeningRoomRequestInFlight = true;
    var playbackChanged = false;
    try {
      if (action == ListeningRoomRequestAction.playNow) {
        final playable = _resolveTrackForActiveConnection(request.track);
        if (_maintenanceMode &&
            !playable.isLocal &&
            !_offline.any((item) => item.id == playable.id)) {
          _showFeedback(
            'Maintenance is active; this song cannot play online right now.',
          );
          return;
        }
        final upcoming = _queue
            .skip(max(0, _currentQueueIndex + 1))
            .where((item) => item.id != playable.id)
            .toList(growable: false);
        await _play(request.track, [request.track, ...upcoming]);
        playbackChanged = _current?.id == playable.id;
      } else if (action == ListeningRoomRequestAction.playNext) {
        if (!_canQueueListeningRoomRequest(request.track)) {
          _showFeedback(
            'This song cannot be added to the current local queue. Choose Play now or use a matching download.',
          );
          return;
        }
        _enqueueTrack(request.track);
        final playable = _resolveTrackForActiveConnection(request.track);
        if (!_queue.any((item) => item.id == playable.id)) return;
      }

      final snapshot = await _listeningRoomRepository.resolveTrackRequest(
        code: code,
        requestId: request.id,
        action: action,
      );
      if (!mounted || _listenTogetherView.value.roomCode != code) return;
      _listenTogetherView.value = ListenTogetherViewState(
        snapshot: snapshot,
        roomCode: code,
        inviteLink: state.inviteLink,
        isHost: true,
        message: switch (action) {
          ListeningRoomRequestAction.playNow =>
            'Playing the requested song for everyone.',
          ListeningRoomRequestAction.playNext =>
            'The requested song was added to play next.',
          ListeningRoomRequestAction.reject => 'Song request dismissed.',
        },
      );
    } catch (error) {
      if (mounted && _listenTogetherView.value.roomCode == code) {
        _setListeningRoomFailure(error, roomCode: code, preserveRoom: true);
      }
    } finally {
      _listeningRoomRequestInFlight = false;
      if (playbackChanged && mounted) {
        unawaited(_syncHostListeningRoom(force: true));
      }
    }
  }

  Future<void> _createListeningRoom({int durationMinutes = 30}) async {
    final track = _current;
    if (track == null || !ListeningRoomTrackPolicy.canShare(track)) {
      _listenTogetherView.value = const ListenTogetherViewState(
        error: 'This track has no matching online Luma version to share with guests.',
      );
      return;
    }
    _listenTogetherView.value = const ListenTogetherViewState(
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
      _listenTogetherView.value = ListenTogetherViewState(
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
        _listenTogetherView.value = ListenTogetherViewState(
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
    _listenTogetherView.value = const ListenTogetherViewState();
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
    if (!ListeningRoomTrackPolicy.canShare(track)) {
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
      _listenTogetherView.value = ListenTogetherViewState(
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
      _listenTogetherView.value = ListenTogetherViewState(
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
    _listenTogetherView.value = ListenTogetherViewState(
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
    _listenTogetherView.value = ListenTogetherViewState(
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

  Future<void> _openAccountSettings() async {
    final profileNameController = TextEditingController(text: _profileName);
    var editAccent = _profileAccent;
    var profileEditorSaving = false;
    var profileDetailsExpanded = false;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      sheetAnimationStyle: _sheetAnimation(context),
      backgroundColor: LumaTokens.of(context).surface,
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
                  StatefulBuilder(
                    builder: (detailsContext, setDetailsState) => Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Listener profile',
                                style: Theme.of(detailsContext)
                                    .textTheme
                                    .titleLarge,
                              ),
                            ),
                            TextButton.icon(
                              onPressed: () => setDetailsState(
                                () => profileDetailsExpanded =
                                    !profileDetailsExpanded,
                              ),
                              icon: const Icon(Icons.edit_outlined, size: 17),
                              label: Text(
                                profileDetailsExpanded ? 'Done' : 'Edit',
                              ),
                            ),
                          ],
                        ),
                        AnimatedSize(
                          duration: LumaMotion.duration(
                            detailsContext,
                            LumaMotion.ui,
                          ),
                          curve: LumaMotion.enterCurve,
                          alignment: Alignment.topCenter,
                          child: profileDetailsExpanded
                              ? StatefulBuilder(
                                  builder: (editorContext, setEditorState) => Container(
                                    padding: const EdgeInsets.all(14),
                                    decoration: BoxDecoration(
                                      color: LumaTokens.of(context)
                                          .surfaceRaised,
                                      borderRadius: BorderRadius.circular(
                                        LumaRadii.card,
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'PROFILE DETAILS',
                                          style: Theme.of(editorContext)
                                              .textTheme
                                              .labelSmall
                                              ?.copyWith(letterSpacing: 1),
                                        ),
                                        const SizedBox(height: 9),
                                        TextField(
                                          controller: profileNameController,
                                          maxLength: 60,
                                          decoration: const InputDecoration(
                                            labelText: 'Listener name',
                                            counterText: '',
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        const Text('Profile color'),
                                        const SizedBox(height: 9),
                                        Wrap(
                                          spacing: 9,
                                          runSpacing: 9,
                                          children: [
                                            for (final color
                                                in LumaColors.profilePalette)
                                              InkWell(
                                                onTap: () => setEditorState(
                                                  () => editAccent = _colorHex(
                                                    color,
                                                  ),
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(99),
                                                child: AnimatedContainer(
                                                  duration: LumaMotion.duration(
                                                    editorContext,
                                                    LumaMotion.ui,
                                                  ),
                                                  width: 30,
                                                  height: 30,
                                                  decoration: BoxDecoration(
                                                    color: color,
                                                    shape: BoxShape.circle,
                                                    border: Border.all(
                                                      color:
                                                          editAccent ==
                                                              _colorHex(color)
                                                          ? LumaColors.ink
                                                          : Colors.transparent,
                                                      width: 2,
                                                    ),
                                                  ),
                                                  child:
                                                      editAccent ==
                                                          _colorHex(color)
                                                      ? const Icon(
                                                          Icons.check_rounded,
                                                          size: 16,
                                                          color: LumaColors.ink,
                                                        )
                                                      : null,
                                                ),
                                              ),
                                          ],
                                        ),
                                        const SizedBox(height: 12),
                                        Row(
                                          children: [
                                            Expanded(
                                              child: TextButton.icon(
                                                onPressed: _editProfile,
                                                icon: const Icon(
                                                  Icons.photo_camera_outlined,
                                                  size: 17,
                                                ),
                                                label: const Text(
                                                  'Photo & privacy',
                                                ),
                                              ),
                                            ),
                                            FilledButton.icon(
                                              onPressed:
                                                  _accountBusy ||
                                                      profileEditorSaving
                                                  ? null
                                                  : () async {
                                                      final name =
                                                          profileNameController
                                                              .text
                                                              .trim();
                                                      if (name.isEmpty) {
                                                        return;
                                                      }
                                                      if (editorContext
                                                          .mounted) {
                                                        setEditorState(
                                                          () =>
                                                              profileEditorSaving =
                                                                  true,
                                                        );
                                                      }
                                                      try {
                                                        await _persistProfileEdits(
                                                          name: name,
                                                          avatar:
                                                              _profileAvatar
                                                                  .isEmpty
                                                              ? _googleAccount
                                                                        ?.avatarUrl ??
                                                                    ''
                                                              : _profileAvatar,
                                                          accent: editAccent,
                                                          shareListeningStats:
                                                              _publicProfileEnabled ??
                                                              false,
                                                        );
                                                      } finally {
                                                        if (editorContext
                                                            .mounted) {
                                                          setEditorState(
                                                            () =>
                                                                profileEditorSaving =
                                                                    false,
                                                          );
                                                        }
                                                      }
                                                    },
                                              icon: profileEditorSaving
                                                  ? const SizedBox.square(
                                                      dimension: 16,
                                                      child:
                                                          CircularProgressIndicator(
                                                            strokeWidth: 2,
                                                          ),
                                                    )
                                                  : const Icon(
                                                      Icons.check_rounded,
                                                      size: 18,
                                                    ),
                                              label: Text(
                                                profileEditorSaving
                                                    ? 'Saving'
                                                    : 'Save',
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Your music, activity, and profiles for this device.',
                    style: TextStyle(color: LumaColors.muted),
                  ),
                  const SizedBox(height: 20),
                  _profileListeningStatsCard(),
                  const SizedBox(height: 16),
                  Material(
                    color: LumaTokens.of(context).surfaceRaised,
                    borderRadius: BorderRadius.circular(LumaRadii.card),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_googleAccount != null) ...[
                          InkWell(
                            onTap: _accountBusy || _cloudProfileId == null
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
                                      setState(
                                        () => _message = 'Sync complete.',
                                      );
                                      Navigator.pop(sheetContext);
                                    }
                                  },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 14,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.sync_rounded,
                                    size: 20,
                                    color: LumaTokens.of(context).content,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      'Sync now',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodyMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w500,
                                          ),
                                    ),
                                  ),
                                  Icon(
                                    Icons.chevron_right_rounded,
                                    size: 20,
                                    color: LumaTokens.of(context).contentMuted,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Divider(
                            height: 1,
                            thickness: 1,
                            indent: 46,
                            color: LumaTokens.of(context).divider,
                          ),
                        ],
                        InkWell(
                          onTap: () {
                            Navigator.pop(sheetContext);
                            unawaited(_openListenersAndGoogleSheet());
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 14,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.manage_accounts_outlined,
                                  size: 20,
                                  color: LumaTokens.of(context).content,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    'Google & Listeners',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(fontWeight: FontWeight.w500),
                                  ),
                                ),
                                if (_listenerProfiles.isNotEmpty) ...[
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: LumaTokens.of(context).surface,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      '${_listenerProfiles.length}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall
                                          ?.copyWith(
                                            color: LumaTokens.of(
                                              context,
                                            ).contentMuted,
                                          ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                Icon(
                                  Icons.chevron_right_rounded,
                                  size: 20,
                                  color: LumaTokens.of(context).contentMuted,
                                ),
                              ],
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
        ),
      ),
    );
    profileNameController.dispose();
  }

  Future<void> _openListenersAndGoogleSheet() async {
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      sheetAnimationStyle: _sheetAnimation(context),
      backgroundColor: LumaTokens.of(context).surface,
      builder: (sheetContext) => ValueListenableBuilder<Color>(
        valueListenable: widget.artworkAccent,
        builder: (context, accent, _) => Theme(
          data: _themeWithAccent(sheetContext, accent),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Google & Listeners',
                    style: Theme.of(sheetContext).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Manage your Google sync account and switch listener profiles on this device.',
                    style: TextStyle(color: LumaColors.muted),
                  ),
                  const SizedBox(height: 16),
                  if (_googleAccount == null) ...[
                    Container(
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                        color: LumaTokens.of(context).surfaceRaised,
                        borderRadius: BorderRadius.circular(LumaRadii.card),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.cloud_off_outlined, color: accent),
                          const SizedBox(width: 11),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Saved on this device',
                                  style: TextStyle(fontWeight: FontWeight.w700),
                                ),
                                SizedBox(height: 2),
                                Text(
                                  'Connect Google to use this library on other devices.',
                                  style: TextStyle(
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
                              if (mounted) {
                                unawaited(_openListenersAndGoogleSheet());
                              }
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
                            if (mounted) {
                              unawaited(_openListenersAndGoogleSheet());
                            }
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
                            final profileAccent = active
                                ? widget.artworkAccent.value
                                : _accentColor(profile.profileAccent);
                            return SizedBox(
                              width: 168,
                              child: Material(
                                color: active
                                    ? profileAccent.withValues(alpha: .12)
                                    : LumaTokens.of(context).surfaceRaised,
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
                                  child: Padding(
                                    padding: const EdgeInsets.all(12),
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
                                                          ? FontWeight.w700
                                                          : FontWeight.w500,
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
                                            color: profileAccent,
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
                          _cloudProfileId = null;
                          _listenerProfiles = [];
                          _message =
                              'Disconnected from Google. Your on-device library is still here.';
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
    final usableImage = _failedProfileAvatarUrls.contains(avatar)
        ? null
        : image;
    final color = _accentColor(accent);
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: color, width: 1.5),
      ),
      child: CircleAvatar(
        radius: radius,
        backgroundColor: usableImage == null
            ? color.withValues(alpha: .22)
            : LumaTokens.of(context).surfaceRaised,
        backgroundImage: usableImage,
        onBackgroundImageError: usableImage == null
            ? null
            : (error, stackTrace) {
                if (mounted && _failedProfileAvatarUrls.add(avatar)) {
                  setState(() {});
                }
              },
        child: usableImage != null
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
    nameController.dispose();
    if (saved != true || !mounted) return;
    await _persistProfileEdits(
      name: name,
      avatar: avatar,
      accent: accent,
      shareListeningStats: shareListeningStats,
    );
  }

  Future<void> _persistProfileEdits({
    required String name,
    required String avatar,
    required String accent,
    required bool shareListeningStats,
  }) async {
    if (name.trim().isEmpty || !mounted) return;
    setState(() {
      _profileName = name.trim();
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
      backgroundColor: LumaTokens.of(context).surface,
      builder: (sheetContext) => ValueListenableBuilder<Color>(
        valueListenable: widget.artworkAccent,
        builder: (themeContext, accent, _) => Theme(
          data: _themeWithAccent(themeContext, accent),
          child: SafeArea(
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
                    final countOrder =
                        ((right['trackCount'] as num?)?.toInt() ?? 0).compareTo(
                          (left['trackCount'] as num?)?.toInt() ?? 0,
                        );
                    if (countOrder != 0) return countOrder;
                  } else if (sortOrder == 'az') {
                    return '${left['name'] ?? ''}'.toLowerCase().compareTo(
                      '${right['name'] ?? ''}'.toLowerCase(),
                    );
                  } else {
                    int timestamp(Map<String, dynamic> playlist) {
                      final raw = playlist['publishedAt'];
                      if (raw is num) return raw.toInt();
                      return DateTime.tryParse('$raw')
                              ?.millisecondsSinceEpoch ??
                          0;
                    }

                    final dateOrder = timestamp(right)
                        .compareTo(timestamp(left));
                    if (dateOrder != 0) return dateOrder;
                  }
                  return '${left['name'] ?? ''}'.toLowerCase().compareTo(
                    '${right['name'] ?? ''}'.toLowerCase(),
                  );
                });
                final shownCount = min(visibleCount, items.length);
                final visibleItems = items
                    .take(shownCount)
                    .toList(growable: false);

                Widget sortPill(String value, String label) {
                  final selected = sortOrder == value;
                  return Semantics(
                    button: true,
                    selected: selected,
                    child: Material(
                      color: selected
                          ? LumaColors.ink
                          : LumaTokens.of(context).surfaceRaised,
                      borderRadius: BorderRadius.circular(8),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => setSheetState(() => sortOrder = value),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 36),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          alignment: Alignment.center,
                          child: Text(
                            label,
                            style: TextStyle(
                              color: selected
                                  ? LumaColors.background
                                  : LumaColors.ink,
                              fontSize: 13,
                              fontWeight: selected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }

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
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleLarge
                                        ?.copyWith(fontWeight: FontWeight.w700),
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
                              'Find a mix by title or listener, then play it or save it to your library.',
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
                                fillColor: LumaTokens.of(context).surfaceRaised,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: BorderSide.none,
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: BorderSide.none,
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              _communityPlaylists.isEmpty
                                  ? 'No playlists shared yet'
                                  : 'Showing $shownCount of ${items.length} matches',
                              style: const TextStyle(
                                color: LumaColors.muted,
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                sortPill('recent', 'Recent'),
                                sortPill('popular', 'Popular'),
                                sortPill('az', 'A–Z'),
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
                                    style: const TextStyle(
                                      color: LumaColors.muted,
                                    ),
                                  ),
                                ),
                              )
                            : ListView.builder(
                                padding: EdgeInsets.fromLTRB(
                                  18,
                                  0,
                                  18,
                                  MediaQuery.viewPaddingOf(sheetContext)
                                          .bottom +
                                      16,
                                ),
                                itemCount:
                                    shownCount +
                                    (shownCount < items.length ? 1 : 0),
                                itemBuilder: (listContext, index) {
                                  if (index == shownCount) {
                                    return Padding(
                                      padding: const EdgeInsets.only(top: 8),
                                      child: OutlinedButton.icon(
                                        onPressed: () => setSheetState(
                                          () => visibleCount += 20,
                                        ),
                                        icon: const Icon(
                                          Icons.expand_more_rounded,
                                        ),
                                        label: Text(
                                          'Show 20 more (${items.length - shownCount} left)',
                                        ),
                                      ),
                                    );
                                  }
                                  return _communityPlaylistCard(
                                    context: sheetContext,
                                    item: visibleItems[index],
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
        const LoadingCardRail()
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
            color: LumaTokens.of(context).surfaceRaised,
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
                  color: LumaTokens.of(context).surfaceRaised,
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
    padding: const EdgeInsets.only(bottom: 8),
    child: Material(
      color: LumaTokens.of(context).surfaceRaised,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () =>
            _openCommunityPlaylistDetail(context, item, addToLibrary: false),
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _playlistArtwork(item['coverUrl'], size: 52),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${item['name'] ?? 'Playlist'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        _listenerAvatar(
                          item['ownerAvatarUrl'],
                          item['ownerName'],
                          radius: 9,
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: InkWell(
                            onTap: '${item['ownerProfileId'] ?? ''}'.isEmpty
                                ? null
                                : () => _openPublicListenerProfile(
                                    '${item['ownerProfileId']}',
                                  ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Text(
                                '${item['ownerName'] ?? 'Luma listener'}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: LumaColors.muted,
                                  fontSize: 11,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const Text(
                          ' · ',
                          style: TextStyle(
                            color: LumaColors.muted,
                            fontSize: 11,
                          ),
                        ),
                        Text(
                          '${item['trackCount'] ?? 0} songs',
                          maxLines: 1,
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
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Play playlist',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints.tightFor(
                  width: 40,
                  height: 40,
                ),
                onPressed: () => _openCommunityPlaylistDetail(
                  context,
                  item,
                  addToLibrary: false,
                ),
                icon: const Icon(Icons.play_arrow_rounded, size: 22),
              ),
              IconButton(
                tooltip: 'Save to library',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints.tightFor(
                  width: 40,
                  height: 40,
                ),
                onPressed: () => _openCommunityPlaylistDetail(
                  context,
                  item,
                  addToLibrary: true,
                ),
                icon: const Icon(Icons.add_rounded, size: 21),
              ),
              IconButton(
                tooltip: 'Copy playlist link',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints.tightFor(
                  width: 36,
                  height: 40,
                ),
                onPressed: () => _copyPublicPlaylistLink('${item['id'] ?? ''}'),
                icon: const Icon(Icons.ios_share_rounded, size: 18),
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
                        : LumaTokens.of(context).canvas,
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
      color: (color ?? LumaTokens.of(context).surface).withValues(alpha: .22),
      borderRadius: BorderRadius.circular(5),
    ),
    alignment: Alignment.center,
    child: label != null && label.trim().isNotEmpty
        ? Text(
            _initial(label),
            style: TextStyle(
              color: color ?? LumaColors.ink,
              fontSize: size * .42,
              fontWeight: FontWeight.w700,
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
      backgroundColor: LumaTokens.of(context).surfaceRaised,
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
      backgroundColor: LumaTokens.of(context).surface,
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
                            color: LumaTokens.of(context).surfaceRaised,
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
                                            fontWeight: FontWeight.w500,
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
                                  color: LumaTokens.of(context).surfaceRaised,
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
                                color: LumaTokens.of(context).surfaceRaised,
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
    final playsByTrackId = <String, ({Track track, int plays})>{};
    for (final record in records) {
      final track = Track.fromJson(
        Map<String, dynamic>.from(record['track'] as Map),
      );
      final trackId = listeningTrackIdentity(track).trim().isNotEmpty
          ? listeningTrackIdentity(track)
          : '${track.title.trim().toLowerCase()}|${track.artist.trim().toLowerCase()}';
      final previous = playsByTrackId[trackId];
      playsByTrackId[trackId] = (
        track: previous?.track ?? track,
        plays: (previous?.plays ?? 0) + _profilePlayCount(record),
      );
    }
    final topTracks = playsByTrackId.values.toList()
      ..sort((left, right) => right.plays.compareTo(left.plays));

    final accent = _accentColor(_profileAccent);
    final avatar = _profileAvatar.isNotEmpty
        ? _profileAvatar
        : (_googleAccount?.avatarUrl ?? '');
    return Container(
      decoration: BoxDecoration(
        color: LumaTokens.of(context).surfaceRaised,
        borderRadius: BorderRadius.circular(LumaRadii.card),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: LumaEffects.djGlowOpacity),
            blurRadius: LumaEffects.djGlowBlur,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(LumaRadii.card),
        child: Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(-.85, -.95),
                      radius: 1.2,
                      colors: [
                        accent.withValues(alpha: .17),
                        accent.withValues(alpha: .035),
                        Colors.transparent,
                      ],
                      stops: const [0, .42, 1],
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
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
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                _profileName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _googleAccount?.email ?? 'Saved on this device',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: LumaColors.muted,
                                  fontSize: 11,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '$totalPlays plays  ·  ${_liked.length} liked  ·  ${_playlists.length} lists',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: LumaColors.ink,
                                  fontSize: 11,
                                  fontFeatures: LumaTypography.tabularFigures,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(Icons.graphic_eq_rounded, color: accent, size: 22),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _weeklyActivityChart(records, accent),
                    if (records.isEmpty) ...[
                      const SizedBox(height: 14),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: LumaTokens.of(context).surface,
                          borderRadius: BorderRadius.circular(
                            LumaRadii.control,
                          ),
                        ),
                        child: const Text(
                          'Your top songs and artists will appear as you listen.',
                          style: TextStyle(
                            color: LumaColors.muted,
                            fontSize: 12,
                          ),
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
                            borderRadius: BorderRadius.circular(
                              LumaRadii.control,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.mic_rounded, color: accent, size: 17),
                              const SizedBox(width: 9),
                              const Text(
                                'Top artist',
                                style: TextStyle(
                                  color: LumaColors.muted,
                                  fontSize: 11,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  topArtists.first.key,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 10),
                      const Text(
                        'Most replayed',
                        style: TextStyle(
                          color: LumaColors.muted,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      for (final entry in topTracks.take(2))
                        Builder(
                          builder: (context) {
                            final track = entry.track;
                            return Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Row(
                                children: [
                                  TrackCover(track: track, size: 40, radius: 6),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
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
                                      color: LumaTokens.of(context).surface,
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: Text(
                                      '${entry.plays} plays',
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
            ),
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
        color: LumaTokens.of(context).surface,
        borderRadius: BorderRadius.circular(LumaRadii.control),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Your listening week',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: 3),
          Text(
            'Tracks played each day · last 7 days',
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
      color: LumaTokens.of(context).surface,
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
                  fontWeight: FontWeight.w700,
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
        await _play(tracks.first, tracks, useProvidedQueue: true);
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
      backgroundColor: LumaTokens.of(context).surface,
      builder: (sheetContext) => ValueListenableBuilder<Color>(
        valueListenable: widget.artworkAccent,
        builder: (themeContext, accent, _) => Theme(
          data: _themeWithAccent(themeContext, accent),
          child: SafeArea(
            top: false,
            bottom: false,
            child: StatefulBuilder(
              builder: (context, setSheetState) {
                Widget categoryPill(String value, String label, IconData icon) {
                  final selected = category == value;
                  return Semantics(
                    button: true,
                    selected: selected,
                    child: Material(
                      color: selected
                          ? accent.withValues(alpha: .14)
                          : LumaTokens.of(context).surfaceRaised,
                      borderRadius: BorderRadius.circular(999),
                      child: InkWell(
                        onTap: sending
                            ? null
                            : () => setSheetState(() => category = value),
                        borderRadius: BorderRadius.circular(999),
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 44),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                icon,
                                size: 16,
                                color: selected ? accent : LumaColors.muted,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                label,
                                style: TextStyle(
                                  color: selected ? accent : LumaColors.muted,
                                  fontSize: 12,
                                  fontWeight: selected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }

                return SizedBox(
                  height: min(MediaQuery.sizeOf(context).height * .9, 820),
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(
                      20,
                      4,
                      20,
                      max(
                        20,
                        MediaQuery.viewInsetsOf(context).bottom +
                            MediaQuery.viewPaddingOf(context).bottom +
                            16,
                      ),
                    ),
                    children: [
                      Text(
                        'Send feedback',
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Tell us what happened or what would make Luma better.',
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: LumaColors.muted),
                      ),
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: LumaTokens.of(context).surfaceRaised,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: [
                            _listenerAvatar(
                              _profileAvatar.isNotEmpty
                                  ? _profileAvatar
                                  : _googleAccount?.avatarUrl,
                              _profileName,
                              radius: 17,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'REPORTING AS',
                                    style: TextStyle(
                                      color: LumaColors.muted,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: .8,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    _googleAccount?.email ?? _profileName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      const Text(
                        'Category',
                        style: TextStyle(fontWeight: FontWeight.w500),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          categoryPill('bug', 'Bug', Icons.bug_report_outlined),
                          categoryPill(
                            'suggestion',
                            'Idea',
                            Icons.lightbulb_outline_rounded,
                          ),
                          categoryPill(
                            'preference',
                            'Preference',
                            Icons.tune_rounded,
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: titleController,
                        maxLength: 100,
                        buildCounter: (
                          _, {
                          required currentLength,
                          required isFocused,
                          maxLength,
                        }) => null,
                        decoration: InputDecoration(
                          labelText: 'Short title',
                          hintText: 'For example: Queue does not keep my order',
                          filled: true,
                          fillColor: LumaTokens.of(context).surfaceRaised,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide.none,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide.none,
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide.none,
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 14,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: detailsController,
                        minLines: 5,
                        maxLines: 8,
                        maxLength: 2400,
                        buildCounter: (
                          _, {
                          required currentLength,
                          required isFocused,
                          maxLength,
                        }) => null,
                        decoration: InputDecoration(
                          labelText: 'What happened?',
                          hintText: 'What did you do, what did you expect, and what happened instead?',
                          alignLabelWithHint: true,
                          filled: true,
                          fillColor: LumaTokens.of(context).surfaceRaised,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide.none,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide.none,
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide.none,
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 14,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Material(
                        color: LumaTokens.of(context).surfaceRaised,
                        borderRadius: BorderRadius.circular(14),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.image_outlined, size: 19),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Text(
                                      'Screenshot',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                    Text(
                                      screenshot.isEmpty
                                          ? 'Optional · compressed before upload'
                                          : 'Screenshot attached',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(color: LumaColors.muted),
                                    ),
                                  ],
                                ),
                              ),
                              if (screenshot.isEmpty)
                                TextButton.icon(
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
                                              ScaffoldMessenger.of(context)
                                                  .showSnackBar(
                                                    SnackBar(
                                                      content: Text('$error'),
                                                    ),
                                                  );
                                            }
                                          }
                                        },
                                  icon: const Icon(
                                    Icons.add_photo_alternate_outlined,
                                    size: 18,
                                  ),
                                  label: const Text('Attach'),
                                )
                              else
                                IconButton(
                                  tooltip: 'Remove screenshot',
                                  onPressed: sending
                                      ? null
                                      : () => setSheetState(
                                          () => screenshot = '',
                                        ),
                                  icon: const Icon(Icons.close_rounded),
                                ),
                            ],
                          ),
                        ),
                      ),
                      if (screenshot.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: Image.memory(
                            base64Decode(
                              screenshot.substring(screenshot.indexOf(',') + 1),
                            ),
                            height: 150,
                            width: double.infinity,
                            fit: BoxFit.cover,
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      FilledButton.icon(
                        onPressed: sending
                            ? null
                            : () async {
                                final title = titleController.text.trim();
                                final description = detailsController.text
                                    .trim();
                                if (title.length < 8 ||
                                    description.length < 20) {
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
                                final account = ref.read(
                                  accountRepositoryProvider,
                                );
                                try {
                                  final profileId =
                                      _cloudProfileId ??
                                      _googleAccount?.profileId ??
                                      await account.deviceId();
                                  final joinGoogleGroup =
                                      _googleAccount != null;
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
                                  } on AccountRepositoryException catch (
                                    error
                                  ) {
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
                                  if (context.mounted) {
                                    Navigator.pop(context, true);
                                  }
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
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.send_rounded),
                        label: Text(sending ? 'Sending…' : 'Send report'),
                        style: FilledButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: LumaColors.onAccent(accent),
                          minimumSize: const Size.fromHeight(52),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          textStyle: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                );
              },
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
    _connectivitySubscription?.cancel();
    _playerStateSubscription?.cancel();
    _playerErrorSubscription?.cancel();
    _playbackRecoverySubscription?.cancel();
    _playbackPositionSubscription?.cancel();
    _cloudSaveTimer?.cancel();
    _cloudRefreshTimer?.cancel();
    _recommendationRefreshTimer?.cancel();
    _maintenanceTimer?.cancel();
    _manualSkipTimer?.cancel();
    _manualSkipState.clear();
    _queuedQueueSuggestions.cancel(const <Track>[]);
    _liveSearchTimer?.cancel();
    _librarySearchDebounce?.cancel();
    _pageController.dispose();
    _searchHint.dispose();
    _searchBarFocusNode
      ..removeListener(_handleSearchBarFocusChange)
      ..dispose();
    _listenTogetherView.dispose();
    _search.dispose();
    _libraryTrackSearch.dispose();
    _libraryTrackSearchFocusNode.dispose();
    _exploreScrollController.dispose();
    _libraryScrollController.dispose();
    _queueSnapshot.dispose();
    _playerUiChanges.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _scheduleArtworkThemeUpdate();
    ref.watch(offlineTracksProvider);
    ref.listen(offlineTracksProvider, (previous, next) {
      if (_navIndex == _navLibrary) setState(() {});
    });
    final downloadProgress = ref.watch(offlineDownloadQueueProvider);
    return PopScope<Object?>(
      canPop:
          _navIndex == 0 &&
          _navigationHistory.isEmpty &&
          _libraryFilterHistory.isEmpty &&
          _selectedPlaylistId == null &&
          _selectedLibraryTrackIds.isEmpty &&
          _libraryTrackQuery.isEmpty &&
          !_isSearchActive &&
          _search.text.trim().isEmpty &&
          _catalogEntity == null,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || !mounted) return;
        if (_catalogEntity != null) {
          _closeCatalogDetails();
          return;
        }
        if (_navIndex == _navLibrary && _selectedLibraryTrackIds.isNotEmpty) {
          setState(() => _selectedLibraryTrackIds.clear());
          return;
        }
        if (_navIndex == _navLibrary && _libraryTrackQuery.isNotEmpty) {
          setState(_clearLibraryTrackSearch);
          return;
        }
        if (_navIndex == _navSearch && _activeGenre != null) {
          _genreRequestId++;
          setState(() {
            _activeGenre = null;
            _activeGenreParams = null;
            _genreTracks = const [];
            _genreLoading = false;
            _genreCanLoadMore = true;
          });
          return;
        }
        if (_navIndex == _navSearch) {
          if (_isSearchActive || _search.text.trim().isNotEmpty) {
            _exitInlineSearch();
            return;
          }
          while (_navigationHistory.isNotEmpty &&
              _navigationHistory.last == _navSearch) {
            _navigationHistory.removeLast();
          }
          final destination = _takePreviousNavigation();
          _changeNav(
            destination == _navSearch ? _navBrowse : destination,
            fetchBrowseIfEmpty: false,
            fetchSearchWhenActive: false,
            recordHistory: false,
          );
          return;
        }
        if (_navIndex == _navLibrary && _selectedPlaylistId != null) {
          setState(() {
            _selectedPlaylistId = null;
            _clearLibraryTrackSearch();
          });
          return;
        }
        if (_navIndex == _navLibrary && _libraryFilterHistory.isNotEmpty) {
          _selectLibraryFilter(
            _libraryFilterHistory.removeLast(),
            recordHistory: false,
          );
          return;
        }
        final destination = _takePreviousNavigation();
        if (_navIndex == _navLibrary) _clearLibraryTrackSearch();
        setState(() => _selectedPlaylistId = null);
        _changeNav(
          destination,
          fetchBrowseIfEmpty: false,
          fetchSearchWhenActive: false,
          recordHistory: false,
        );
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final sizeClass = windowSizeClassFor(constraints.maxWidth);
          final compact = sizeClass.isCompact;
          // Each view owns a SearchAnchor connected to the shared controller.
          // Keep only one page subtree mounted so back navigation cannot leave
          // two search routes attached during an AnimatedSwitcher transition.
          final content = Builder(
            builder: (themedContext) {
              final activeView = _activeView(themedContext);
              return Row(
                children: [
                  Visibility(
                    visible: !compact,
                    maintainState: true,
                    child: _wideNavigation(constraints.maxWidth),
                  ),
                  Visibility(
                    visible: !compact,
                    maintainState: true,
                    child: const VerticalDivider(width: 1, thickness: 1),
                  ),
                  Expanded(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1440),
                        child: activeView,
                      ),
                    ),
                  ),
                ],
              );
            },
          );

          return ValueListenableBuilder<Color>(
            valueListenable: widget.artworkAccent,
            builder: (context, accent, _) => Theme(
              data: _themeWithAccent(context, accent),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Scaffold(
                    // Keep the scrollable viewport above the mini-player and nav bar.
                    // Extending behind them hid the last rows and genre actions.
                    extendBody: false,
                    body: DecoratedBox(
                      decoration: BoxDecoration(
                        color: _visualTheme.canvasColor(
                          _visualTheme.resolveAccent(accent),
                        ),
                      ),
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
                                        onPressed: () {
                                          setState(() => _libraryIndex = 2);
                                          _changeNav(_navLibrary);
                                        },
                                        child: const Text('Downloads'),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            if (downloadProgress != null)
                              _downloadProgressBanner(downloadProgress),
                            Expanded(child: content),
                          ],
                        ),
                      ),
                    ),
                    bottomNavigationBar: compact
                        ? _bottomArea()
                        : _widePlayerBar(),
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
                          : const SizedBox.shrink(
                              key: ValueKey('profile-ready'),
                            ),
                    ),
                  ),
                ],
              ),
            ),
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
    if (track.usesVideoThumbnailArtwork) {
      final cachedAlbumArtwork = await ref
          .read(offlineLibraryProvider)
          .cachedAlbumArtworkPath(track.id);
      if (cachedAlbumArtwork != null) {
        final file = File(cachedAlbumArtwork);
        if (await file.exists()) candidates.add(FileImage(file));
      }
    }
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
    } else if (cover.isNotEmpty && !track.usesVideoThumbnailArtwork) {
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
    return candidates;
  }

  Widget _listenerSwitchLoadingOverlay(BuildContext context) {
    final accent = _accentColor(_switchingProfileAccent);
    return Material(
      color: LumaTokens.of(context).canvas.withValues(alpha: .98),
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
                      ?.copyWith(fontWeight: FontWeight.w700),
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
    _navAlbums || _navArtists => _navSearch,
    final value => min(value, _navMore),
  };

  ThemeData _themeWithAccent(BuildContext context, Color accent) {
    final theme = Theme.of(context);
    final resolvedAccent = _visualTheme.resolveAccent(accent);
    final canvas = _visualTheme.canvasColor(resolvedAccent);
    final surface = _visualTheme.surfaceColor(resolvedAccent);
    final surfaceRaised = _visualTheme.surfaceRaisedColor(resolvedAccent);
    final controlShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(_visualTheme.controlRadius),
    );
    final panelShape = _visualTheme.cardShape(resolvedAccent);
    final extensions = theme.extensions.values
        .where(
          (extension) =>
              extension is! LumaTokens && extension is! LumaVisualTheme,
        )
        .toList();
    extensions.add(
      LumaTokens.of(context).copyWith(
        canvas: canvas,
        surface: surface,
        surfaceRaised: surfaceRaised,
        playbackAccent: resolvedAccent,
        playerGlowOpacity: _visualTheme.glowOpacity,
        controlRadius: _visualTheme.controlRadius,
        panelRadius: _visualTheme.cardRadius,
      ),
    );
    extensions.add(_visualTheme);
    return theme.copyWith(
      scaffoldBackgroundColor: canvas,
      cardTheme: theme.cardTheme.copyWith(
        color: _visualTheme.cardSurfaceColor(resolvedAccent),
        surfaceTintColor: Colors.transparent,
        shape: panelShape,
        clipBehavior: Clip.antiAlias,
      ),
      colorScheme: theme.colorScheme.copyWith(
        surface: surface,
        surfaceContainerLowest: canvas,
        surfaceContainerLow: surface,
        surfaceContainer: surface,
        surfaceContainerHigh: surfaceRaised,
        surfaceContainerHighest: surfaceRaised,
        primary: resolvedAccent,
        onPrimary: LumaColors.onAccent(resolvedAccent),
      ),
      dividerTheme: theme.dividerTheme.copyWith(color: LumaColors.border),
      inputDecorationTheme: theme.inputDecorationTheme.copyWith(
        fillColor: surface,
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(_visualTheme.controlRadius),
          borderSide: const BorderSide(color: LumaColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(_visualTheme.controlRadius),
          borderSide: BorderSide(color: resolvedAccent),
        ),
      ),
      chipTheme: theme.chipTheme.copyWith(shape: controlShape),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: theme.outlinedButtonTheme.style?.copyWith(
          shape: WidgetStatePropertyAll<OutlinedBorder>(controlShape),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: theme.elevatedButtonTheme.style?.copyWith(
          shape: WidgetStatePropertyAll<OutlinedBorder>(controlShape),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: theme.filledButtonTheme.style?.copyWith(
          shape: WidgetStatePropertyAll<OutlinedBorder>(controlShape),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: theme.textButtonTheme.style?.copyWith(
          shape: WidgetStatePropertyAll<OutlinedBorder>(controlShape),
        ),
      ),
      bottomSheetTheme: theme.bottomSheetTheme.copyWith(
        backgroundColor: surface,
        modalBackgroundColor: surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(_visualTheme.cardRadius),
          ),
        ),
      ),
      dialogTheme: theme.dialogTheme.copyWith(
        backgroundColor: surface,
        shape: panelShape,
      ),
      extensions: extensions,
    );
  }

  Widget _studioView(Color accent) => StudioView(
    topBar: _topBar(),
    bottomPadding: _bottomScrollClearance(context),
    visualTheme: _visualTheme,
    artworkAccent: accent,
    currentTrack: _current,
    sampleTracks: _suggestedTracks.isNotEmpty ? _suggestedTracks : _recent,
    isPlaying: _playback.isPlaying,
    onThemeChanged: (next) => unawaited(_setVisualTheme(next)),
    onResetDefaults: () => unawaited(_setVisualTheme(LumaVisualTheme.defaults)),
  );

  Widget _activeView(BuildContext themedContext) {
    final accent = LumaTokens.of(themedContext).playbackAccent;
    final overlayView = _catalogEntity != null
        ? _catalogDetailView()
        : _navIndex == _navAlbums
        ? _albumsView()
        : _navIndex == _navArtists
        ? _artistsView()
        : null;
    return Stack(
      fit: StackFit.expand,
      children: [
        Offstage(
          offstage: overlayView != null,
          child: PageView(
            key: const PageStorageKey('luma-primary-navigation-pages'),
            controller: _pageController,
            physics: _canSwipePrimaryNavigation
                ? const PageScrollPhysics()
                : const NeverScrollableScrollPhysics(),
            onPageChanged: (index) {
              if (index != _navIndex) {
                _changeNav(index);
              }
            },
            children: [
              RepaintBoundary(
                child: KeyedSubtree(
                  key: const PageStorageKey('tab-browse'),
                  child: Builder(builder: (_) => _homeView(accent)),
                ),
              ),
              RepaintBoundary(
                child: KeyedSubtree(
                  key: const PageStorageKey('tab-search'),
                  child: Builder(builder: (_) => _exploreView(accent)),
                ),
              ),
              RepaintBoundary(
                child: KeyedSubtree(
                  key: const PageStorageKey('tab-studio'),
                  child: Builder(builder: (_) => _studioView(accent)),
                ),
              ),
              RepaintBoundary(
                child: KeyedSubtree(
                  key: const PageStorageKey('tab-library'),
                  child: Builder(builder: (_) => _libraryView(accent)),
                ),
              ),
              RepaintBoundary(
                child: KeyedSubtree(
                  key: const PageStorageKey('tab-more'),
                  child: Builder(builder: (_) => _moreView()),
                ),
              ),
            ],
          ),
        ),
        if (overlayView != null)
          ColoredBox(
            color: _visualTheme.canvasColor(_visualTheme.resolveAccent(accent)),
            child: overlayView,
          ),
      ],
    );
  }

  Widget _moreView() => MoreScreen(
    topBar: _topBar(),
    bottomPadding: _bottomScrollClearance(context),
    profileAvatar: _profileAvatarWidget(
      avatar: _profileAvatar.isEmpty
          ? _googleAccount?.avatarUrl ?? ''
          : _profileAvatar,
      name: _profileName,
      accent: _profileAccent,
      radius: 25,
    ),
    profileName: _profileName,
    accountLabel: _googleAccount?.email ?? 'Saved on this device',
    dynamicColorEnabled: _dynamicArtworkColorEnabled,
    seekBarStyle: _seekBarStyle,
    compactRecentsEnabled: _browseRecentCompact,
    segmentedCrossfadeEnabled: _segmentedCrossfadeEnabled,
    artworkAccent: widget.artworkAccent,
    onOpenAccount: () => unawaited(_openAccountSettings()),
    onDynamicColorChanged: (value) =>
        unawaited(_setDynamicArtworkColorEnabled(value)),
    onSeekBarStyleChanged: (value) => unawaited(_setSeekBarStyle(value)),
    onCompactRecentsChanged: (value) =>
        unawaited(_setBrowseRecentCompactEnabled(value)),
    onSegmentedCrossfadeChanged: (value) =>
        unawaited(_setSegmentedCrossfadeEnabled(value)),
    onOpenCommunity: () => unawaited(_openCommunityPlaylists()),
    onOpenFeedback: () => unawaited(_openReportComposer()),
    onOpenListenTogether: () => unawaited(_openListenTogetherSheet()),
    onOpenAlbums: () => _changeNav(_navAlbums),
    onOpenArtists: () => _changeNav(_navArtists),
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
              icon: Icon(Icons.palette_outlined),
              selectedIcon: Icon(Icons.palette_rounded),
              label: Text('Studio'),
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
          icon: Icon(Icons.palette_outlined),
          selectedIcon: Icon(Icons.palette_rounded),
          label: Text('Studio'),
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
          color: LumaTokens.of(context).canvas,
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
    final activeQuery = _search.text.trim().isNotEmpty
        ? _search.text
        : _activeSuggestionQuery ?? '';
    if (generation != _searchSuggestionGeneration &&
        !isSameSearchQuery(query, activeQuery)) {
      return const SearchBundle(tracks: [], artists: [], albums: []);
    }
    final suggestion = _baseUrl.isEmpty || _hasNetworkConnectivity == false
        ? (bundle: _offlineSearchSuggestionBundle(query), cacheable: false)
        : await _fetchSearchSuggestionWithFallback(query);
    final result = suggestion.bundle;
    final latestQuery = _search.text.trim().isNotEmpty
        ? _search.text
        : _activeSuggestionQuery ?? '';
    if (isSameSearchQuery(query, latestQuery)) {
      if (suggestion.cacheable) _searchSuggestionCache[key] = result;
      if (result.tracks.isNotEmpty) {
        _queueAudioWarmup(result.tracks.first);
      }
      while (_searchSuggestionCache.length > 24) {
        _searchSuggestionCache.remove(_searchSuggestionCache.keys.first);
      }
    }
    return result;
  }

  Future<({SearchBundle bundle, bool cacheable})>
  _fetchSearchSuggestionWithFallback(String query) async {
    try {
      return (
        bundle: await LumaApi(_client, _baseUrl).suggest(query),
        cacheable: true,
      );
    } catch (_) {
      // Suggestions should remain useful when the API is restarting or the
      // current network cannot reach it. Use only tracks already on-device,
      // but don't cache this temporary fallback over a later online response.
      return (bundle: _offlineSearchSuggestionBundle(query), cacheable: false);
    }
  }

  List<Track> _localSearchCandidates() {
    final signature =
        '${_liked.length}:${_offline.length}:${_recent.length}:$_deviceLoaded:${_device.length}:${_current?.id ?? ''}';
    final cached = _cachedLocalSearchCandidates;
    if (_cachedLocalCandidatesSignature == signature && cached != null) {
      return cached;
    }
    final deduped = <String, Track>{};
    for (final track in <Track>[
      ..._offline,
      if (_deviceLoaded) ..._device,
      ..._liked,
      ..._recent,
      ?_current,
    ]) {
      deduped.putIfAbsent(_queueTrackKey(track), () => track);
    }
    _cachedLocalCandidatesSignature = signature;
    _cachedLocalSearchCandidates = List<Track>.unmodifiable(deduped.values);
    return _cachedLocalSearchCandidates!;
  }

  SearchBundle _offlineSearchSuggestionBundle(String query) {
    final candidates = _localSearchCandidates()
        .where((track) => track.isLocal)
        .toList(growable: false);
    return SearchBundle(
      tracks: OfflineTrackSearch.search(
        query: query,
        candidates: candidates,
        limit: 6,
      ),
      artists: const [],
      albums: const [],
    );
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

  void _openInlineSearch() {
    _catalogEntity = null;
    _albumDetails = null;
    _artistDetails = null;
    _catalogError = null;
    _catalogHistory.clear();
    setState(() {
      _activeGenre = null;
      _activeGenreParams = null;
      _genreTracks = const [];
      _genreLoading = false;
      _isSearchActive = true;
      _navIndex = _navSearch;
    });
    if (_pageController.hasClients &&
        _pageController.page?.round() != _navSearch) {
      _pageController.jumpToPage(_navSearch);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchBarFocusNode.requestFocus();
    });
  }

  void _exitInlineSearch() {
    _liveSearchTimer?.cancel();
    _search.clear();
    _searchBarFocusNode.unfocus();
    setState(() {
      _isSearchActive = false;
      _searchBarFocused = false;
      _searchResultFilter = 'All';
      _liveSuggestionBundle = null;
      _liveSuggestionLoading = false;
      _online = const [];
      _searchArtists = const [];
      _searchAlbums = const [];
      _loading = false;
      _message = '';
    });
  }

  void _submitSearch(String query) {
    final term = query.trim();
    if (term.isEmpty) return;
    _liveSearchTimer?.cancel();
    _rememberSearchQuery(term);
    if (_search.text != term) {
      _search.value = TextEditingValue(
        text: term,
        selection: TextSelection.collapsed(offset: term.length),
      );
    }
    _searchBarFocusNode.unfocus();
    setState(() {
      _isSearchActive = true;
      _activeGenre = null;
      _navIndex = _navSearch;
    });
    if (_pageController.hasClients &&
        _pageController.page?.round() != _navSearch) {
      _pageController.jumpToPage(_navSearch);
    }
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
                          LumaMark(
                            size: LumaLayout.brandMarkSize,
                            accent: widget.artworkAccent,
                          ),
                          SizedBox(width: sizeClass.isCompact ? 6 : LumaLayout.brandMarkTextGap),
                          Text(
                            'LUMA',
                            style: Theme.of(context).textTheme.labelLarge
                                ?.copyWith(
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 0.8,
                                ),
                          ),
                          if (!sizeClass.isCompact) ...[
                            const SizedBox(width: 8),
                            Text(
                              'Your frequency',
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(color: LumaColors.muted),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const Spacer(),
            const SizedBox(width: 4),
            IconButton(
              tooltip: 'Listen together · Rooms',
              visualDensity: VisualDensity.compact,
              onPressed: () => unawaited(_openListenTogetherSheet()),
              icon: const Icon(
                Icons.headphones_rounded,
                size: 21,
                color: LumaColors.ink,
              ),
            ),
            if (_navIndex != _navSearch || _activeGenre != null)
              IconButton(
                tooltip: 'Search',
                visualDensity: VisualDensity.compact,
                onPressed: _openInlineSearch,
                icon: const Icon(
                  Icons.search_rounded,
                  size: 22,
                  color: LumaColors.ink,
                ),
              ),
            const SizedBox(width: 2),
            Semantics(
              button: true,
              label:
                  'Active listener: $_profileName. Open profiles and account.',
              child: Tooltip(
                message: 'Listening as $_profileName · Profiles and account',
                child: InkWell(
                  onTap: _openAccountSettings,
                  customBorder: const CircleBorder(),
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: _profileAvatarWidget(
                      avatar: _profileAvatar.isEmpty
                          ? _googleAccount?.avatarUrl ?? ''
                          : _profileAvatar,
                      name: _profileName,
                      accent: _profileAccent,
                      radius: 15,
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

  Widget _discoverSearchBar({bool showBack = false}) => Row(
    children: [
      if (showBack) ...[
        Material(
          color: LumaTokens.of(context).surfaceRaised,
          borderRadius: BorderRadius.circular(LumaRadii.control),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: _exitInlineSearch,
            child: const SizedBox(
              width: 40,
              height: 44,
              child: Icon(
                Icons.arrow_back_rounded,
                size: 20,
                color: LumaColors.ink,
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
      ],
      Expanded(
        child: ValueListenableBuilder<String>(
          valueListenable: _searchHint,
          builder: (context, hint, _) => TextField(
            key: _searchTextFieldKey,
            controller: _search,
            focusNode: _searchBarFocusNode,
            onTap: () {
              if (!_isSearchActive) {
                setState(() => _isSearchActive = true);
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && !_searchBarFocusNode.hasFocus) {
                    _searchBarFocusNode.requestFocus();
                  }
                });
              }
            },
            onChanged: _handleSearchTyping,
            onSubmitted: _submitSearch,
            textInputAction: TextInputAction.search,
            textCapitalization: TextCapitalization.none,
            style: const TextStyle(
              color: LumaColors.ink,
              fontSize: 14.5,
              fontWeight: FontWeight.w500,
            ),
            decoration: InputDecoration(
              filled: true,
              fillColor: LumaTokens.of(context).surfaceRaised,
              hintText: hint,
              hintStyle: const TextStyle(color: LumaColors.muted, fontSize: 14),
              prefixIcon: const Icon(
                Icons.search_rounded,
                size: 19,
                color: LumaColors.muted,
              ),
              suffixIcon: ValueListenableBuilder<TextEditingValue>(
                valueListenable: _search,
                builder: (context, value, _) => value.text.isEmpty
                    ? const SizedBox.shrink()
                    : IconButton(
                        tooltip: 'Clear search',
                        onPressed: () {
                          _liveSearchTimer?.cancel();
                          _search.clear();
                          setState(() {
                            _liveSuggestionBundle = null;
                            _liveSuggestionLoading = false;
                            _online = const [];
                            _searchArtists = const [];
                            _searchAlbums = const [];
                            _loading = false;
                            _message = '';
                          });
                        },
                        icon: const Icon(Icons.close_rounded, size: 18),
                      ),
              ),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 11,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(LumaRadii.control),
                borderSide: BorderSide(
                  color: LumaColors.border.withValues(alpha: .4),
                  width: 0.6,
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(LumaRadii.control),
                borderSide: BorderSide(
                  color: LumaColors.border.withValues(alpha: .4),
                  width: 0.6,
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(LumaRadii.control),
                borderSide: BorderSide(
                  color: LumaColors.ink.withValues(alpha: .35),
                  width: 0.9,
                ),
              ),
            ),
          ),
        ),
      ),
    ],
  );

  Widget _catalogSearchTrigger() => Material(
    color: LumaTokens.of(context).surfaceRaised,
    borderRadius: BorderRadius.circular(LumaRadii.control),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: _openInlineSearch,
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(LumaRadii.control),
          border: Border.all(
            color: LumaColors.border.withValues(alpha: .4),
            width: 0.6,
          ),
        ),
        child: Row(
          children: [
            const Icon(Icons.search_rounded, size: 19, color: LumaColors.muted),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _search.text.trim().isEmpty
                    ? 'Search songs, artists, or albums'
                    : _search.text.trim(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: _search.text.trim().isEmpty
                      ? LumaColors.muted
                      : LumaColors.ink,
                  fontSize: 14,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  Future<void> _refreshBrowse() async {
    await _refreshCloudLibrary();
    if (!mounted) return;
    setState(() {
      _artistRotation++;
    });
    await Future.wait([
      _loadPersonalizedRecommendations(force: true),
      _refreshCommunityPlaylistShelf(),
    ]);
  }

  Widget _tonalPill({
    required String label,
    required VoidCallback onTap,
    bool selected = false,
    IconData? icon,
    EdgeInsetsGeometry padding = const EdgeInsets.symmetric(
      horizontal: 14,
      vertical: 8,
    ),
    double radius = 8,
  }) {
    final bg = selected
        ? LumaColors.ink
        : LumaTokens.of(context).surfaceRaised;
    final fg = selected ? LumaColors.background : LumaColors.ink;
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(radius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(radius),
        child: Padding(
          padding: padding,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 16, color: fg),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  color: fg,
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _quickPicksGrid(Color accent) {
    final seen = <String>{};
    final likedIds = _liked.map((track) => track.id).toSet();
    final primaryPool = <Track>[
      ..._suggestedTracks.where((t) => !likedIds.contains(t.id)),
      ..._online.where((t) => !likedIds.contains(t.id)),
      ..._suggestedTracks,
      ..._online,
      ..._recent.where((t) => !likedIds.contains(t.id)),
    ];
    final fallbackPool = <Track>[
      ..._recent,
      if (_hasNetworkConnectivity == false || primaryPool.length < 8) ...[
        ..._liked,
        ..._offline,
      ],
    ];
    final candidates = <Track>[
      for (final track in [...primaryPool, ...fallbackPool])
        if ((!track.isLocal || track.source == 'offline') &&
            seen.add(track.id.isNotEmpty ? track.id : _queueTrackKey(track)))
          track,
    ].take(48).toList(growable: false);
    final buckets = <String, List<Track>>{};
    for (final track in candidates) {
      final key = _primaryArtistKey(track);
      final bucketKey = key.isNotEmpty
          ? key
          : track.displayArtist.trim().toLowerCase();
      buckets.putIfAbsent(bucketKey, () => <Track>[]).add(track);
    }
    final picks = <Track>[];
    final queues = buckets.values.toList(growable: false);
    var round = 0;
    while (picks.length < 16) {
      var added = false;
      for (final bucket in queues) {
        if (round < bucket.length) {
          picks.add(bucket[round]);
          added = true;
          if (picks.length >= 16) break;
        }
      }
      if (!added) break;
      round++;
    }
    if (picks.isEmpty) return const SizedBox.shrink();
    _warmTracksForFastStart(picks, limit: 2);
    final pageCount = (picks.length / 4).ceil();
    final rowCount = min(4, picks.length);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'FOR YOU',
                    style: TextStyle(
                      color: LumaColors.muted,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.0,
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'Quick picks',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -.3,
                    ),
                  ),
                ],
              ),
            ),
            _tonalPill(
              label: 'Play all',
              onTap: () => unawaited(
                _play(picks.first, picks, useProvidedQueue: true),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
              radius: 16,
            ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: rowCount * 62.0 + 14 + (pageCount > 1 ? 18 : 0),
          child: pageCount <= 1
              ? _quickPicksColumn(picks.take(4).toList(growable: false), picks, accent)
              : _QuickPicksPager(
                  pageCount: pageCount,
                  pageBuilder: (context, pageIndex) {
                    final start = pageIndex * 4;
                    final columnTracks = picks
                        .skip(start)
                        .take(4)
                        .toList(growable: false);
                    return _quickPicksColumn(columnTracks, picks, accent);
                  },
                ),
        ),
      ],
    );
  }

  Widget _quickPicksColumn(
    List<Track> columnTracks,
    List<Track> picks,
    Color accent,
  ) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: LumaTokens.of(context).surfaceRaised.withValues(alpha: .72),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(
        color: LumaColors.border.withValues(alpha: .45),
        width: 0.6,
      ),
    ),
    child: Column(
      children: [
      for (final track in columnTracks)
        Builder(
          builder: (context) {
            final active = _current?.id == track.id;
            return SizedBox(
              height: 62,
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => unawaited(_play(track, [track])),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                                    child: Row(
                                      children: [
                                        Stack(
                                          children: [
                                            TrackCover(
                                              track: track,
                                              size: 50,
                                              radius: 6,
                                              offlineUnavailable:
                                                  _hasNetworkConnectivity ==
                                                  false,
                                            ),
                                            if (active)
                                              Positioned.fill(
                                                child: CoverEqualizerOverlay(
                                                  isPlaying: _playback.isPlaying,
                                                  accent: accent,
                                                  radius: 6,
                                                ),
                                              ),
                                          ],
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                track.title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 14.5,
                                                  fontWeight: active
                                                      ? FontWeight.w700
                                                      : FontWeight.w600,
                                                  color: LumaColors.ink,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                track.displayArtist,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 12.5,
                                                  color: LumaColors.muted,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Track options',
                                          visualDensity: VisualDensity.compact,
                                          icon: const Icon(
                                            Icons.more_vert_rounded,
                                            size: 19,
                                            color: LumaColors.muted,
                                          ),
                                          onPressed: () => unawaited(
                                            _showTrackActions(track),
                                          ),
                                        ),
                                      ],
                                    ),
                ),
              ),
            );
          },
        ),
      ],
    ),
  );

  Widget _homeView(Color accent) => RefreshIndicator(
    onRefresh: _refreshBrowse,
    color: LumaColors.ink,
    backgroundColor: LumaTokens.of(context).surface,
    child: CustomScrollView(
      key: const ValueKey('browse'),
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(child: _topBar()),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            18,
            10,
            18,
            _bottomScrollClearance(context),
          ),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              SizedBox(
                height: 36,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    _tonalPill(
                      label: 'Daily Mix',
                      icon: Icons.play_arrow_rounded,
                      onTap: _startSuggestedMix,
                    ),
                    const SizedBox(width: 8),
                    _tonalPill(
                      label: 'Shuffle',
                      icon: Icons.shuffle_rounded,
                      selected: _shuffle,
                      onTap: _toggleShufflePlay,
                    ),
                    const SizedBox(width: 8),
                    _tonalPill(
                      label: 'Offline · ${_offline.length}',
                      onTap: () {
                        setState(() {
                          _libraryIndex = 2;
                          _selectedPlaylistId = null;
                        });
                        _changeNav(_navLibrary);
                      },
                    ),
                    for (final genre in const [
                      'Pop',
                      'Latin',
                      'Hip-Hop',
                      'R&B',
                      'Electronic',
                      'Chill',
                      'Workout',
                    ]) ...[
                      const SizedBox(width: 8),
                      _tonalPill(
                        label: genre,
                        onTap: () {
                          _changeNav(_navSearch, fetchSearchWhenActive: false);
                          unawaited(_openGenre(genre));
                        },
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              if (_updateEvaluation.blocksOnlineFeatures)
                _buildUpdateBanner(mandatory: true)
              else if (_updateEvaluation.status == UpdateStatus.optionalUpdate ||
                  _updateEvaluation.isCriticalSecurity)
                _buildUpdateBanner(mandatory: false),
              if (_current == null && _recent.isNotEmpty) ...[
                _hero(_recent.first, accent),
                const SizedBox(height: 22),
              ],
              _quickPicksGrid(accent),
              _smartMixesSection(accent),
              if (_recent.isNotEmpty) ...[
                const SizedBox(height: 24),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Listen again',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -.3,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _openRecentLibrary,
                      child: const Text('See all'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_browseRecentCompact)
                  Column(
                    children: [
                      for (final track in _recent.take(5))
                        _trackTile(track, _recent, compactTrailing: true),
                    ],
                  )
                else
                  _horizontalCards(_recent.take(12).toList(growable: false)),
              ],
              const SizedBox(height: 24),
              const Text(
                'Suggested for you',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -.3,
                ),
              ),
              const SizedBox(height: 12),
              if (_loadingRecommendations && _suggestedTracks.isEmpty)
                const LoadingCardRail()
              else
                Builder(
                  builder: (context) {
                    final seen = <String>{};
                    final suggestedFeed = <Track>[
                      for (final track in [
                        ..._suggestedTracks,
                        ..._online,
                        ..._liked,
                        ..._recent,
                      ])
                        if (!track.isLocal && seen.add(_queueTrackKey(track)))
                          track,
                    ].take(12).toList(growable: false);
                    return _horizontalCards(
                      suggestedFeed,
                      emptyMessage: 'Play or like tracks to shape your mix.',
                      emptyActionLabel: 'Play a mix',
                      onEmptyAction: _startSuggestedMix,
                    );
                  },
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: _tonalPill(
                    label: _loadingMoreDiscover
                        ? 'Loading songs…'
                        : 'Load more songs',
                    icon: Icons.add_rounded,
                    onTap: () {
                      if (!_loadingMoreDiscover) _fetchMoreDiscover();
                    },
                  ),
                ),
              ),
              if (_artistPicks.isNotEmpty) ...[
                const SizedBox(height: 24),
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
                const SizedBox(height: 12),
                _artistRail(_artistPicks),
              ],
              if (_albumPicks.isNotEmpty) ...[
                const SizedBox(height: 24),
                _sectionTitle('Albums for you'),
                const SizedBox(height: 12),
                _horizontalCards(_albumPicks, useAlbumTitle: true),
              ],
              if (_communityShelfItems.isNotEmpty) ...[
                const SizedBox(height: 24),
                _communityPlaylistShelf(),
              ],
              const SizedBox(height: 24),
              _moodGenreSection(),
              if (_message.isNotEmpty && _message != 'Finding more music…')
                _messageBox(),
            ]),
          ),
        ),
      ],
    ),
  );

  Widget _smartMixesSection(Color accent) {
    final mostPlayed = <Track>[];
    final seenMost = <String>{};
    final sortedHistory = List<Map<String, dynamic>>.of(_listeningHistory)
      ..sort((a, b) => _profilePlayCount(b).compareTo(_profilePlayCount(a)));
    for (final entry in sortedHistory) {
      final raw = entry['track'];
      if (raw is! Map) continue;
      final track = Track.fromJson(Map<String, dynamic>.from(raw));
      if (track.id.isEmpty && track.title.isEmpty) continue;
      if (seenMost.add(_queueTrackKey(track))) mostPlayed.add(track);
      if (mostPlayed.length >= 25) break;
    }

    final recentIds = _recent.take(15).map(_queueTrackKey).toSet();
    final rediscover = _liked
        .where((track) => !recentIds.contains(_queueTrackKey(track)))
        .take(25)
        .toList(growable: false);

    final discovery = <Track>[
      for (final track in [..._suggestedTracks, ..._online])
        if (!track.isLocal && !recentIds.contains(_queueTrackKey(track))) track,
    ].take(25).toList();
    if (discovery.length < 4) {
      final seenDisc = discovery.map(_queueTrackKey).toSet();
      for (final track in [..._offline, ..._liked]) {
        if (!recentIds.contains(_queueTrackKey(track)) &&
            seenDisc.add(_queueTrackKey(track))) {
          discovery.add(track);
          if (discovery.length >= 25) break;
        }
      }
    }

    final mixes =
        <({String eyebrow, String title, Color tint, List<Track> tracks})>[
          if (mostPlayed.isNotEmpty)
            (
              eyebrow: 'ON REPEAT',
              title: 'Most played',
              tint: const Color(0xFF202B1A),
              tracks: mostPlayed,
            ),
          if (rediscover.isNotEmpty)
            (
              eyebrow: 'FORGOTTEN FAVORITES',
              title: 'Rediscover',
              tint: const Color(0xFF2B2018),
              tracks: rediscover,
            ),
          if (discovery.isNotEmpty)
            (
              eyebrow: 'FRESH MIX',
              title: 'Discovery mix',
              tint: const Color(0xFF1D1B2E),
              tracks: discovery,
            ),
        ];
    if (mixes.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 24),
        const Text(
          'Your mixes',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            letterSpacing: -.3,
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 214,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: mixes.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final mix = mixes[index];
              final mosaic = <Track>[];
              final seenCovers = <String>{};
              final seenAlbums = <String>{};
              final seenIds = <String>{};
              for (final track in mix.tracks) {
                final coverKey = track.cover.trim();
                final albumKey = track.albumId.trim();
                final trackKey = track.id.isNotEmpty
                    ? track.id
                    : _queueTrackKey(track);
                if (coverKey.isNotEmpty &&
                    seenCovers.add(coverKey) &&
                    (albumKey.isEmpty || seenAlbums.add(albumKey))) {
                  seenIds.add(trackKey);
                  mosaic.add(track);
                  if (mosaic.length == 4) break;
                }
              }
              if (mosaic.length < 4) {
                for (final track in mix.tracks) {
                  final trackKey = track.id.isNotEmpty
                      ? track.id
                      : _queueTrackKey(track);
                  if (seenIds.add(trackKey)) {
                    mosaic.add(track);
                    if (mosaic.length == 4) break;
                  }
                }
              }
              return SizedBox(
                width: 164,
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () async {
                    final mixTracks = List<Track>.of(mix.tracks);
                    if (mix.title == 'Rediscover' ||
                        mix.title == 'Discovery mix') {
                      mixTracks.shuffle(_random);
                    }
                    await _play(
                      mixTracks.first,
                      mixTracks,
                      useProvidedQueue: true,
                    );
                    if (mounted) setState(() => _queueIsFixedSelection = false);
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: SizedBox(
                          width: 164,
                          height: 154,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              if (mosaic.length >= 4)
                                ColoredBox(
                                  color: LumaColors.background,
                                  child: Column(
                                    children: [
                                      Expanded(
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: TrackCover(track: mosaic[0], size: 82, radius: 0),
                                            ),
                                            const SizedBox(width: 1.5),
                                            Expanded(
                                              child: TrackCover(track: mosaic[1], size: 82, radius: 0),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(height: 1.5),
                                      Expanded(
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: TrackCover(track: mosaic[2], size: 82, radius: 0),
                                            ),
                                            const SizedBox(width: 1.5),
                                            Expanded(
                                              child: TrackCover(track: mosaic[3], size: 82, radius: 0),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              else
                                TrackCover(track: mosaic.first, size: 164, radius: 0),
                              Positioned(
                                right: 10,
                                bottom: 10,
                                child: Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(alpha: .35),
                                        blurRadius: 8,
                                        offset: const Offset(0, 2),
                                      ),
                                    ],
                                  ),
                                  child: const Icon(
                                    Icons.play_arrow_rounded,
                                    color: LumaColors.background,
                                    size: 20,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        mix.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${mix.eyebrow} · ${mix.tracks.length} songs',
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
              );
            },
          ),
        ),
      ],
    );
  }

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

  Track? _mostPlayedTrack() {
    Track? bestTrack;
    var bestPlayCount = -1;
    for (final record in _listeningHistory) {
      final rawTrack = record['track'];
      if (rawTrack is! Map) continue;
      final playCount = _profilePlayCount(record);
      if (playCount <= bestPlayCount) continue;
      final parsedTrack = Track.fromJson(Map<String, dynamic>.from(rawTrack));
      if (parsedTrack.id.isEmpty && parsedTrack.title.isEmpty) continue;
      bestTrack = parsedTrack;
      bestPlayCount = playCount;
    }
    if (bestTrack == null) {
      return _recent.firstOrNull ??
          _liked.firstOrNull ??
          _suggestedTracks.firstOrNull;
    }

    Track? findKnownTrack(Iterable<Track> tracks) {
      for (final track in tracks) {
        if (track.id == bestTrack!.id) return track;
      }
      return null;
    }

    for (final tracks in [
      _recent,
      _liked,
      _offline,
      _device,
      _suggestedTracks,
      _online,
    ]) {
      final knownTrack = findKnownTrack(tracks);
      if (knownTrack != null) return knownTrack;
    }
    for (final playlist in _playlists) {
      final knownTrack = findKnownTrack(playlist.tracks);
      if (knownTrack != null) return knownTrack;
    }
    return _current?.id == bestTrack.id ? _current : bestTrack;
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
    _changeNav(_navLibrary);
  }

  Widget _artistRail(List<Track> artists) => SizedBox(
    height: 136,
    child: artists.isEmpty
        ? const SizedBox.shrink()
        : ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: artists.length,
            separatorBuilder: (_, _) => const SizedBox(width: 14),
            itemBuilder: (context, index) {
              final track = artists[index];
              return SizedBox(
                width: 96,
                child: InkWell(
                  onTap: () => _openCatalogEntity(
                    SearchEntity(
                      type: 'artist',
                      id: '',
                      title: track.displayArtist,
                      artist: '',
                      cover: track.cover,
                    ),
                    parentIndex: 0,
                  ),
                  borderRadius: BorderRadius.circular(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      ClipOval(
                        child: TrackCover(track: track, size: 84, radius: 42),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        track.displayArtist,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
  );

  Widget _moodGenreSection() {
    final genres = MoodGenreCarousel.genres;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('Mood mixes'),
        const SizedBox(height: 12),
        MoodGenreCarousel(
          artworkByGenre: _genreArtworkSelections(
            genres.map((genre) => genre.name),
          ),
          activeGenre: _activeGenre,
          onSelected: _openGenre,
          onPlayMix: _playGenreMix,
        ),
      ],
    );
  }

  Widget _hero(Track track, Color accent) {
    final visualTheme = LumaVisualTheme.of(context);
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              accent.withValues(alpha: .22),
              visualTheme.cardSurfaceColor(widget.artworkAccent.value),
            ],
          ),
          border: Border.all(
            color: Colors.white.withValues(alpha: .07),
            width: 0.6,
          ),
          borderRadius: BorderRadius.circular(12),
        ),
        child: InkWell(
          splashFactory: InkSparkle.splashFactory,
          onTap: _openPlayer,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                SizedBox.square(
                  dimension: 64,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      TrackCover(
                        track: track,
                        size: 64,
                        radius: 8,
                      ),
                      Positioned.fill(
                        child: CoverEqualizerOverlay(
                          isPlaying: _player.playing,
                          accent: accent,
                          radius: 8,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'CONTINUE LISTENING',
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.0,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -.2,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        track.displayArtist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: LumaColors.muted,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Semantics(
                  button: true,
                  label: _player.playing ? 'Pause' : 'Play',
                  child: Material(
                    color: Colors.white.withValues(alpha: .14),
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: _togglePlayback,
                      child: SizedBox.square(
                        dimension: 42,
                        child: Icon(
                          _player.playing
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 24,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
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
            height: 200,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: tracks.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, index) {
                final track = tracks[index];
                return StaggerReveal(
                  index: index,
                  child: SizedBox(
                    width: 146,
                    child: Material(
                      color: Colors.transparent,
                      child: PressScale(
                        onTap: useAlbumTitle
                            ? () => _openAlbumFromTrack(track)
                            : () => _play(track, tracks),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            TrackCover(track: track, size: 146, radius: 8),
                            const SizedBox(height: 8),
                            Text(
                              useAlbumTitle &&
                                      _albumLabel(track) != track.title
                                  ? _albumLabel(track)
                                  : track.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleSmall
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              track.displayArtist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall,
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
  );

  Widget _emptyMusicShelf(
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
  }) => Card(
    color: LumaTokens.of(context).surface,
    clipBehavior: Clip.antiAlias,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: LumaTokens.of(context).surfaceRaised,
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
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              Text(
                'Albums',
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -.4,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                isSearch
                    ? 'Records matching “$query”.'
                    : 'A shelf of records from your listening.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              _catalogSearchTrigger(),
              const SizedBox(height: 12),
              _catalogTabs(),
              const SizedBox(height: 18),
            ]),
          ),
        ),
        if (isSearch && _loading && _searchAlbums.isEmpty)
          const SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: 18),
            sliver: SliverToBoxAdapter(child: LoadingRows()),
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
                maxCrossAxisExtent: 200,
                childAspectRatio: 0.76,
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
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              Text(
                'Artists',
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -.4,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                isSearch
                    ? 'Artists matching “$query”.'
                    : 'People behind the music you return to.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              _catalogSearchTrigger(),
              const SizedBox(height: 12),
              _catalogTabs(),
              const SizedBox(height: 18),
            ]),
          ),
        ),
        if (isSearch && _loading && _searchArtists.isEmpty)
          const SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: 18),
            sliver: SliverToBoxAdapter(child: LoadingRows()),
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
                maxCrossAxisExtent: 170,
                childAspectRatio: 0.78,
                crossAxisSpacing: 14,
                mainAxisSpacing: 16,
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
        _tonalPill(
          label: 'Search catalog',
          icon: Icons.search_rounded,
          onTap: () => _changeNav(_navSearch, fetchBrowseIfEmpty: false),
        ),
      ],
    ),
  );

  Widget _albumGridCard(Track track) => InkWell(
    borderRadius: BorderRadius.circular(10),
    onTap: () => _openAlbumFromTrack(track),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AspectRatio(
          aspectRatio: 1,
          child: LayoutBuilder(
            builder: (context, constraints) =>
                TrackCover(track: track, size: constraints.maxWidth),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          _albumLabel(track),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: LumaColors.ink,
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          track.displayArtist,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: LumaColors.muted, fontSize: 12),
        ),
      ],
    ),
  );

  Widget _artistGridCard(Track track) => InkWell(
    borderRadius: BorderRadius.circular(12),
    onTap: () => _openCatalogEntity(
      SearchEntity(
        type: 'artist',
        id: '',
        title: track.displayArtist,
        artist: '',
        cover: track.cover,
      ),
      parentIndex: _navIndex,
    ),
    child: Column(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = min(constraints.maxWidth * .86, 116.0);
              return Center(
                child: ClipOval(
                  child: TrackCover(track: track, size: size, radius: size / 2),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        Text(
          track.displayArtist,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: LumaColors.ink,
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 2),
        const Text(
          'Artist',
          style: TextStyle(color: LumaColors.muted, fontSize: 11.5),
        ),
      ],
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
                    fontWeight: FontWeight.w700,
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
                              fontWeight: FontWeight.w700,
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
                              fontWeight: FontWeight.w700,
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
                  child: FilledButton.icon(
                    onPressed: album.tracks.isEmpty
                        ? null
                        : () => _play(
                            album.tracks.first,
                            album.tracks,
                            useProvidedQueue: true,
                          ),
                    style: FilledButton.styleFrom(
                      backgroundColor: _accentColor(_profileAccent),
                      foregroundColor:
                          ThemeData.estimateBrightnessForColor(
                                _accentColor(_profileAccent),
                              ) ==
                              Brightness.dark
                          ? Colors.white
                          : Colors.black,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(LumaRadii.control),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 12,
                      ),
                    ),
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
                              fontWeight: FontWeight.w700,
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
                              fontWeight: FontWeight.w700,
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
                    child: FilledButton.icon(
                      onPressed: () => _play(
                        artist.topTracks.first,
                        artist.topTracks,
                        useProvidedQueue: true,
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: _accentColor(_profileAccent),
                        foregroundColor:
                            ThemeData.estimateBrightnessForColor(
                                  _accentColor(_profileAccent),
                                ) ==
                                Brightness.dark
                            ? Colors.white
                            : Colors.black,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(LumaRadii.control),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 12,
                        ),
                      ),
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
      _changeNav(_navLibrary);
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
    final accent = widget.artworkAccent.value;
    final tokens = LumaTokens.of(context);
    final coverTrack = Track(
      id: album.id,
      title: album.title,
      artist: album.artist,
      album: album.title,
      albumId: album.id,
      cover: album.cover,
      source: 'catalog',
      uri: '',
      durationSeconds: 0,
    );

    return CustomScrollView(
      key: ValueKey('album-${album.id}'),
      slivers: [
        SliverAppBar(
          pinned: true,
          automaticallyImplyLeading: false,
          backgroundColor: tokens.canvas,
          surfaceTintColor: Colors.transparent,
          leading: IconButton(
            tooltip: 'Back',
            onPressed: _closeCatalogDetails,
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          actions: [
            IconButton(
              tooltip: saved ? 'Saved in Library' : 'Save album',
              onPressed: album.tracks.isEmpty
                  ? null
                  : saved
                  ? () {
                      _libraryIndex = 4;
                      _selectedPlaylistId = null;
                      _changeNav(_navLibrary);
                    }
                  : () => _saveAlbumToLibrary(album),
              icon: Icon(
                saved ? Icons.bookmark_added_rounded : Icons.bookmark_add_outlined,
              ),
            ),
            IconButton(
              tooltip: allOffline ? 'Downloaded' : 'Download album',
              onPressed: album.tracks.isEmpty || allOffline || anotherBatchRunning
                  ? null
                  : () => _saveCollectionOffline(album.tracks, album.title),
              icon: isThisAlbumDownloading
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      allOffline
                          ? Icons.download_done_rounded
                          : Icons.download_for_offline_outlined,
                    ),
            ),
            const SizedBox(width: 4),
          ],
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            18,
            4,
            18,
            _bottomScrollClearance(context),
          ),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: .42),
                              blurRadius: 24,
                              offset: const Offset(0, 10),
                            ),
                          ],
                        ),
                        child: TrackCover(track: coverTrack, size: 216),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        album.title,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: LumaColors.ink,
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -.4,
                          height: 1.15,
                        ),
                      ),
                      if (album.artist.trim().isNotEmpty) ...[
                        const SizedBox(height: 5),
                        InkWell(
                          borderRadius: BorderRadius.circular(6),
                          onTap: () => _openCatalogEntity(
                            SearchEntity(
                              type: 'artist',
                              id: '',
                              title: album.artist,
                              artist: '',
                              cover: album.cover,
                            ),
                            parentIndex: _catalogParentIndex,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            child: Text(
                              album.artist,
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: LumaColors.ink,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 4),
                      Text(
                        [
                          'ALBUM',
                          if (album.year.trim().isNotEmpty) album.year.trim(),
                          _songCount(album.tracks.length),
                        ].join(' · '),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: LumaColors.muted,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          letterSpacing: .5,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: Material(
                              color: tokens.surfaceRaised,
                              borderRadius: BorderRadius.circular(10),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: album.tracks.isEmpty
                                    ? null
                                    : () => _play(
                                        album.tracks.first,
                                        album.tracks,
                                      ),
                                child: const SizedBox(
                                  height: 44,
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.play_arrow_rounded,
                                        size: 20,
                                        color: LumaColors.ink,
                                      ),
                                      SizedBox(width: 6),
                                      Text(
                                        'Play',
                                        style: TextStyle(
                                          color: LumaColors.ink,
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Material(
                              color: tokens.surfaceRaised,
                              borderRadius: BorderRadius.circular(10),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: album.tracks.isEmpty
                                    ? null
                                    : () {
                                        final tracks = List<Track>.of(
                                          album.tracks,
                                        )..shuffle(_random);
                                        _play(tracks.first, tracks);
                                      },
                                child: const SizedBox(
                                  height: 44,
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.shuffle_rounded,
                                        size: 18,
                                        color: LumaColors.ink,
                                      ),
                                      SizedBox(width: 6),
                                      Text(
                                        'Shuffle',
                                        style: TextStyle(
                                          color: LumaColors.ink,
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: [
                          _tonalPill(
                            label: saved ? 'Saved' : 'Save',
                            icon: saved
                                ? Icons.bookmark_added_rounded
                                : Icons.bookmark_add_outlined,
                            selected: saved,
                            onTap: album.tracks.isEmpty
                                ? () {}
                                : saved
                                ? () {
                                    _libraryIndex = 4;
                                    _selectedPlaylistId = null;
                                    _changeNav(_navLibrary);
                                  }
                                : () => _saveAlbumToLibrary(album),
                          ),
                          _tonalPill(
                            label: allOffline
                                ? 'Downloaded'
                                : isThisAlbumDownloading
                                ? '${downloadProgress!.completed}/${downloadProgress.total}'
                                : anotherBatchRunning
                                ? 'Busy'
                                : 'Download',
                            icon: allOffline
                                ? Icons.download_done_rounded
                                : Icons.download_for_offline_outlined,
                            selected: allOffline,
                            onTap:
                                album.tracks.isEmpty ||
                                    allOffline ||
                                    anotherBatchRunning
                                ? () {}
                                : () => _saveCollectionOffline(
                                    album.tracks,
                                    album.title,
                                  ),
                          ),
                        ],
                      ),
                      if (offlineCount > 0 && !allOffline) ...[
                        const SizedBox(height: 10),
                        Text(
                          '$offlineCount of ${album.tracks.length} songs ready offline',
                          style: const TextStyle(
                            color: LumaColors.muted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                      const SizedBox(height: 22),
                      if (album.tracks.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 24),
                          child: Text(
                            'No playable tracks are available for this album.',
                            style: TextStyle(color: LumaColors.muted),
                          ),
                        )
                      else
                        for (
                          var index = 0;
                          index < album.tracks.length;
                          index++
                        )
                          _albumTrackRow(
                            album.tracks[index],
                            index + 1,
                            album,
                            offlineIds.contains(album.tracks[index].id),
                            accent,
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

  Widget _albumTrackRow(
    Track track,
    int trackNumber,
    AlbumDetails album,
    bool isOffline,
    Color accent,
  ) {
    final isCurrent = _current?.id == track.id;
    final showArtist =
        track.artist.trim().isNotEmpty &&
        track.artist.trim().toLowerCase() != album.artist.trim().toLowerCase();
    final duration = track.durationSeconds > 0
        ? '${track.durationSeconds ~/ 60}:${(track.durationSeconds % 60).toString().padLeft(2, '0')}'
        : '';
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => _play(track, album.tracks, useProvidedQueue: true),
          onLongPress: () => _showTrackActions(track),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
            child: Row(
              children: [
                SizedBox(
                  width: 30,
                  child: isCurrent
                      ? Icon(
                          _playback.isPlaying
                              ? Icons.graphic_eq_rounded
                              : Icons.pause_rounded,
                          size: 18,
                          color: accent,
                        )
                      : Text(
                          trackNumber.toString(),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: LumaColors.muted,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                            fontFeatures: LumaTypography.tabularFigures,
                          ),
                        ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: isCurrent ? accent : LumaColors.ink,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (showArtist) ...[
                        const SizedBox(height: 2),
                        Text(
                          track.artist,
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
                if (isOffline) ...[
                  const SizedBox(width: 6),
                  const Icon(
                    Icons.download_done_rounded,
                    size: 15,
                    color: LumaColors.muted,
                  ),
                ],
                if (duration.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Text(
                    duration,
                    style: const TextStyle(
                      color: LumaColors.muted,
                      fontSize: 12,
                      fontFeatures: LumaTypography.tabularFigures,
                    ),
                  ),
                ],
                IconButton(
                  tooltip: 'More options',
                  visualDensity: VisualDensity.compact,
                  onPressed: () =>
                      _showTrackActions(track),
                  icon: const Icon(
                    Icons.more_horiz_rounded,
                    color: LumaColors.muted,
                    size: 20,
                  ),
                ),
              ],
            ),
          ),
        ),
        Container(
          height: 0.4,
          margin: const EdgeInsets.only(left: 38),
          color: LumaColors.border.withValues(alpha: .42),
        ),
      ],
    );
  }

  List<Track> _artistMixTracks(ArtistDetails artist) {
    final seen = <String>{};
    return [...artist.topTracks, ...artist.collaborations]
        .where((track) => track.id.isNotEmpty && seen.add(track.id))
        .toList(growable: false);
  }

  Widget _artistDetailView(ArtistDetails artist) {
    final mix = _artistMixTracks(artist);
    final following = _followedArtistKeys.contains(_artistFollowKey(artist));
    final image = _imageProvider(artist.cover);
    final tokens = LumaTokens.of(context);
    return CustomScrollView(
      key: ValueKey('artist-${artist.id}-${artist.name}'),
      slivers: [
        SliverAppBar(
          pinned: true,
          expandedHeight: 248,
          automaticallyImplyLeading: false,
          backgroundColor: tokens.canvas,
          surfaceTintColor: Colors.transparent,
          leading: Padding(
            padding: const EdgeInsets.all(8),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: .42),
                shape: BoxShape.circle,
              ),
              child: IconButton(
                tooltip: 'Back',
                onPressed: _closeCatalogDetails,
                icon: const Icon(
                  Icons.arrow_back_rounded,
                  color: LumaColors.ink,
                ),
              ),
            ),
          ),
          flexibleSpace: FlexibleSpaceBar(
            background: Stack(
              fit: StackFit.expand,
              children: [
                if (image != null)
                  Image(
                    image: ResizeImage.resizeIfNeeded(640, 640, image),
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) =>
                        ColoredBox(color: tokens.surfaceRaised),
                  )
                else
                  ColoredBox(color: tokens.surfaceRaised),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: .18),
                        Colors.transparent,
                        tokens.canvas.withValues(alpha: .72),
                        tokens.canvas,
                      ],
                      stops: const [0, .38, .82, 1],
                    ),
                  ),
                ),
                Positioned(
                  left: 18,
                  right: 18,
                  bottom: 14,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        artist.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: LumaColors.ink,
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -.5,
                          height: 1.05,
                        ),
                      ),
                      if (artist.subscribers.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          '${artist.subscribers} subscribers',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: LumaColors.muted,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            18,
            8,
            18,
            _bottomScrollClearance(context),
          ),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 820),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            Material(
                              color: LumaColors.ink,
                              shape: const StadiumBorder(),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: mix.isEmpty
                                    ? null
                                    : () => _play(
                                        mix.first,
                                        mix,
                                        useProvidedQueue: true,
                                      ),
                                child: const SizedBox(
                                  height: 38,
                                  child: Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 18,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.play_arrow_rounded,
                                          size: 20,
                                          color: LumaColors.background,
                                        ),
                                        SizedBox(width: 5),
                                        Text(
                                          'Play',
                                          style: TextStyle(
                                            color: LumaColors.background,
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            _tonalPill(
                              label: 'Shuffle',
                              icon: Icons.shuffle_rounded,
                              onTap: mix.isEmpty
                                  ? () {}
                                  : () {
                                      final shuffled = List<Track>.of(mix)
                                        ..shuffle(_random);
                                      _play(
                                        shuffled.first,
                                        shuffled,
                                        useProvidedQueue: true,
                                      );
                                    },
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 9,
                              ),
                            ),
                            const SizedBox(width: 8),
                            _tonalPill(
                              label: following ? 'Following' : 'Follow',
                              icon: following
                                  ? Icons.check_rounded
                                  : Icons.person_add_alt_1_rounded,
                              selected: following,
                              onTap: () => _toggleFollowArtist(artist),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 9,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (artist.bio.trim().isNotEmpty) ...[
                        const SizedBox(height: 14),
                        Text(
                          artist.bio.trim(),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: LumaColors.muted,
                            fontSize: 13,
                            height: 1.4,
                          ),
                        ),
                      ],
                      if (artist.topTracks.isNotEmpty) ...[
                        const SizedBox(height: 22),
                        _sectionTitle('Top songs'),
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
                        const SizedBox(height: 24),
                        _sectionTitle('Albums'),
                        const SizedBox(height: 10),
                        _artistReleaseCarousel(artist.albums),
                      ],
                      if (artist.singles.isNotEmpty) ...[
                        const SizedBox(height: 22),
                        _sectionTitle('Singles & EPs'),
                        const SizedBox(height: 10),
                        _artistReleaseCarousel(artist.singles),
                      ],
                      if (artist.collaborations.isNotEmpty) ...[
                        const SizedBox(height: 22),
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

  Widget _artistReleaseCarousel(List<SearchEntity> items) => SizedBox(
    height: 196,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(width: 12),
      itemBuilder: (context, index) {
        final item = items[index];
        return SizedBox(
          width: 144,
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => _openCatalogEntity(item),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SearchEntityCover(
                  entity: item,
                  circular: false,
                  size: 144,
                ),
                const SizedBox(height: 8),
                Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: LumaColors.ink,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  item.year.isNotEmpty ? item.year : 'Release',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: LumaColors.muted,
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );

  Widget _rankedArtistTrackTile(Track track, int rank, List<Track> mix) {
    final isCurrent = _current?.id == track.id;
    final accent = widget.artworkAccent.value;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => _play(track, mix, useProvidedQueue: true),
          onLongPress: () => _showTrackActions(track),
          child: SizedBox(
            height: 62,
            child: Row(
              children: [
                SizedBox(
                  width: 30,
                  child: isCurrent
                      ? Icon(
                          _playback.isPlaying
                              ? Icons.graphic_eq_rounded
                              : Icons.pause_rounded,
                          size: 18,
                          color: accent,
                        )
                      : Text(
                          rank.toString(),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: LumaColors.muted,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            fontFeatures: LumaTypography.tabularFigures,
                          ),
                        ),
                ),
                TrackCover(track: track, size: 46),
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
                        style: TextStyle(
                          color: isCurrent ? accent : LumaColors.ink,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        track.artist,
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
                IconButton(
                  tooltip: 'More options',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _showTrackActions(track),
                  icon: const Icon(
                    Icons.more_horiz_rounded,
                    color: LumaColors.muted,
                    size: 20,
                  ),
                ),
              ],
            ),
          ),
        ),
        Container(
          height: 0.4,
          margin: const EdgeInsets.only(left: 87),
          color: LumaColors.border.withValues(alpha: .42),
        ),
      ],
    );
  }

  Widget _catalogEntityTile(SearchEntity entity) {
    final isArtist = entity.type == 'artist';
    final detail = isArtist
        ? entity.subtitle
        : [
            entity.artist,
            if (entity.year.isNotEmpty) entity.year,
          ].where((part) => part.trim().isNotEmpty).join(' · ');
    final subtitle = isArtist
        ? (detail.trim().isEmpty ? 'Artist' : detail.trim())
        : [
            'Album',
            if (detail.trim().isNotEmpty) detail.trim(),
          ].join(' · ');
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => _openCatalogEntity(entity),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                SearchEntityCover(
                  entity: entity,
                  circular: isArtist,
                  size: 52,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entity.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: LumaColors.ink,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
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
                const Icon(
                  Icons.chevron_right_rounded,
                  color: LumaColors.muted,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
        Container(
          height: 0.4,
          margin: const EdgeInsets.only(left: 64),
          color: LumaColors.border.withValues(alpha: .42),
        ),
      ],
    );
  }

  Widget _genreStationPreview(String genre, List<Track> covers, Color accent) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Material(
          color: LumaTokens.of(context).surfaceRaised,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                SizedBox(
                  width: 84,
                  height: 74,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      if (covers.length > 1)
                        Positioned(
                          left: 0,
                          top: 12,
                          child: _genreCoverWithShadow(covers[1], 52, -.12),
                        ),
                      if (covers.isNotEmpty)
                        Positioned(
                          right: 0,
                          top: 0,
                          child: _genreCoverWithShadow(covers.first, 68, .08),
                        )
                      else
                        Positioned(
                          right: 5,
                          top: 10,
                          child: Icon(
                            Icons.graphic_eq_rounded,
                            size: 48,
                            color: accent,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'GENRE STATION',
                        style: TextStyle(
                          color: LumaColors.muted,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: .8,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'A fresh mix of $genre',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Material(
                  color: LumaColors.ink,
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () {
                      if (_genreTracks.isNotEmpty) {
                        unawaited(_play(_genreTracks.first, _genreTracks));
                      } else {
                        unawaited(_playGenreMix(genre));
                      }
                    },
                    child: const SizedBox.square(
                      dimension: 40,
                      child: Icon(
                        Icons.play_arrow_rounded,
                        color: LumaColors.background,
                        size: 22,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _genreCoverWithShadow(Track track, double size, double angle) =>
      Transform.rotate(
        angle: angle,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(LumaRadii.artwork),
            boxShadow: [
              BoxShadow(
                color: LumaTokens.of(context).canvas
                    .withValues(alpha: LumaEffects.artworkShadowOpacity),
                blurRadius: LumaEffects.artworkShadowBlur,
              ),
            ],
          ),
          child: TrackCover(
            track: track,
            size: size,
            radius: LumaRadii.artwork,
          ),
        ),
      );

  String _searchQuickFilter = 'Explore all';

  Future<void> _surpriseMeRadio() async {
    if (_surpriseMeLoading) return;
    setState(() {
      _surpriseMeLoading = true;
    });
    unawaited(HapticFeedback.selectionClick());
    try {
      // Never block this action on a network response. Start a refresh in the
      // background and use the recommendations already available now.
      if (_suggestedTracks.isEmpty && !_loadingRecommendations) {
        unawaited(_loadPersonalizedRecommendations(force: true));
      }
      if (!mounted) return;
      final pool = <Track>[
        ..._suggestedTracks.where((track) => !track.isLocal),
        if (_navIndex == _navBrowse &&
            _activeGenre == null &&
            _search.text.trim().isEmpty)
          ..._online.where((track) => !track.isLocal),
        ..._localTasteSuggestions(),
      ];
      final seen = <String>{};
      final uniquePool = pool
          .where(
            (track) =>
                track.id != _current?.id && seen.add(_queueTrackKey(track)),
          )
          .toList(growable: false);
      if (uniquePool.isEmpty) {
        setState(() => _message = 'Connect to Luma to build a fresh mix.');
        await Future<void>.delayed(
          LumaMotion.duration(context, LumaMotion.interactionAck),
        );
        return;
      }
      final pick = uniquePool[_random.nextInt(uniquePool.length)];
      final queue = <Track>[
        pick,
        ...uniquePool.where(
          (track) => _queueTrackKey(track) != _queueTrackKey(pick),
        ),
      ].take(_maxOnlineQueueTracks).toList(growable: false);
      unawaited(_play(pick, queue, useProvidedQueue: true));
      await Future<void>.delayed(
        LumaMotion.duration(context, LumaMotion.interactionAck),
      );
    } finally {
      if (mounted) setState(() => _surpriseMeLoading = false);
    }
  }

  List<Track> _filteredQuickSearchTracks() {
    switch (_searchQuickFilter) {
      case 'Offline':
        return _offline;
      case 'Liked':
        return _liked;
      case 'High rotation':
        return _recent.take(15).toList(growable: false);
      case 'Explore all':
        return const <Track>[];
    }

    final all = <Track>[
      ..._suggestedTracks,
      ..._recent,
      ..._liked,
      ..._offline,
    ];
    final seen = <String>{};
    final unique = <Track>[
      for (final t in all)
        if (seen.add(t.id)) t,
    ];
    if (_searchQuickFilter == '2024–2025') {
      return unique
          .where((t) => t.year.contains('2024') || t.year.contains('2025'))
          .toList(growable: false);
    }
    if (_searchQuickFilter == 'Long cuts 3m+') {
      return unique
          .where((t) => t.durationSeconds >= 180)
          .toList(growable: false);
    }
    return const <Track>[];
  }

  int? get _quickFilterLibraryIndex => switch (_searchQuickFilter) {
    'Liked' => 0,
    'High rotation' => 1,
    'Offline' => 2,
    _ => null,
  };

  void _openQuickFilterCollection() {
    final libraryIndex = _quickFilterLibraryIndex;
    if (libraryIndex == null) return;
    _changeNav(_navLibrary);
    _selectLibraryFilter(libraryIndex);
  }

  Widget _quickFilterShelf(List<Track> tracks) {
    final libraryIndex = _quickFilterLibraryIndex;
    final visualTheme = LumaVisualTheme.of(context);
    final accent = LumaTokens.of(context).playbackAccent;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _searchQuickFilter,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${_songCount(tracks.length)} · swipe to browse',
                    style: const TextStyle(
                      color: LumaColors.muted,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            if (libraryIndex != null)
              TextButton(
                onPressed: _openQuickFilterCollection,
                child: const Text('View all'),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (tracks.isEmpty)
          _emptyMusicShelf('No tracks match $_searchQuickFilter yet.')
        else
          SizedBox(
            height: 82,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: tracks.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final track = tracks[index];
                final active = _current?.id == track.id;
                return SizedBox(
                  width: 218,
                  child: Material(
                    color: visualTheme.cardSurfaceColor(
                      widget.artworkAccent.value,
                    ),
                    shape: visualTheme.cardShape(accent),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      splashFactory: InkSparkle.splashFactory,
                      onTap: () => unawaited(_play(track, tracks)),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Row(
                          children: [
                            TrackCover(track: track, size: 56, radius: 6),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    track.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelLarge,
                                  ),
                                  Text(
                                    track.artist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              active && _playback.isPlaying
                                  ? Icons.graphic_eq_rounded
                                  : Icons.play_arrow_rounded,
                              size: 20,
                              color: active
                                  ? LumaTokens.of(context).playbackAccent
                                  : LumaColors.muted,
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
  }

  Widget _sonicSpotlightBanner(Track track, Color accent) => Material(
    color: LumaVisualTheme.of(context)
        .cardSurfaceColor(widget.artworkAccent.value),
    shape: LumaVisualTheme.of(context).cardShape(accent),
    clipBehavior: Clip.antiAlias,
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          TrackCover(track: track, size: 68, radius: 8),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'SONIC SPOTLIGHT · #1 MOST PLAYED',
                  style: TextStyle(
                    color: accent,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: .9,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(
                  track.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _tonalPill(
                      label: 'Play radio',
                      icon: Icons.radio_rounded,
                      selected: true,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      radius: 10,
                      onTap: () =>
                          unawaited(_play(track, [track, ..._suggestedTracks])),
                    ),
                    if (track.artist.trim().isNotEmpty)
                      _tonalPill(
                        label: 'Open artist',
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        radius: 10,
                        onTap: () => unawaited(
                          _openCatalogEntity(
                            SearchEntity(
                              type: 'artist',
                              id: '',
                              title: track.artist,
                              artist: '',
                              cover: track.cover,
                            ),
                            parentIndex: _navSearch,
                          ),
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
  );

  Widget _exploreView(Color accent) {
    final activeGenre = _activeGenre;
    final query = _search.text.trim();
    final isDiscoverHome =
        activeGenre == null && !_isSearchActive && query.isEmpty;
    final isSearchIdle =
        activeGenre == null && _isSearchActive && query.isEmpty;
    final isSearchQuery = activeGenre == null && query.isNotEmpty;
    final loadedGenreCovers = _firstGenreCovers(_genreTracks);
    final genrePreviewCovers = loadedGenreCovers.isNotEmpty
        ? loadedGenreCovers
        : activeGenre == null
        ? const <Track>[]
        : _genrePreviewCache[activeGenre] ?? const <Track>[];
    final spotlightTrack = isDiscoverHome ? _mostPlayedTrack() : null;
    final quickChipTracks = _searchQuickFilter == 'Explore all'
        ? const <Track>[]
        : _filteredQuickSearchTracks();
    const quickChips = <String>[
      'Explore all',
      'Offline',
      'Liked',
      'High rotation',
    ];
    const categoryTints = <Color>[
      Color(0xFF2A1824),
      Color(0xFF172236),
      Color(0xFF162B24),
      Color(0xFF2D2116),
      Color(0xFF231A35),
      Color(0xFF182A2E),
      Color(0xFF2E1B1B),
      Color(0xFF1F2718),
      Color(0xFF291D2E),
      Color(0xFF1A232D),
    ];
    final genreArtworkMap = isDiscoverHome
        ? _genreArtworkSelections(
            MoodGenreCarousel.genres.take(10).map((genre) => genre.name),
          )
        : const <String, List<Track>>{};
    final combinedTracks = isSearchQuery
        ? (_online.isNotEmpty
              ? _online
              : (_liveSuggestionBundle?.tracks ?? const <Track>[]))
        : const <Track>[];
    final combinedArtists = isSearchQuery
        ? (_searchArtists.isNotEmpty
              ? _searchArtists
              : (_liveSuggestionBundle?.artists ?? const <SearchEntity>[]))
        : const <SearchEntity>[];
    final combinedAlbums = isSearchQuery
        ? (_searchAlbums.isNotEmpty
              ? _searchAlbums
              : (_liveSuggestionBundle?.albums ?? const <SearchEntity>[]))
        : const <SearchEntity>[];
    final localMatches = isSearchQuery
        ? OfflineTrackSearch.search(
            query: query,
            candidates: _localSearchCandidates(),
            limit: 12,
          )
        : const <Track>[];
    final List<Track>? lazyTrackResults =
        activeGenre != null && _genreTracks.isNotEmpty
        ? _genreTracks
        : isSearchQuery &&
              _searchResultFilter == 'Songs' &&
              combinedTracks.isNotEmpty
        ? combinedTracks
        : isSearchQuery &&
              _searchResultFilter == 'Library' &&
              localMatches.isNotEmpty
        ? localMatches
        : null;
    return CustomScrollView(
      key: const ValueKey('songs'),
      controller: _exploreScrollController,
      slivers: [
        SliverToBoxAdapter(child: _topBar()),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            18,
            8,
            18,
            lazyTrackResults == null ? _bottomScrollClearance(context) : 0,
          ),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              if (activeGenre != null || isDiscoverHome) ...[
                Text(
                  activeGenre ?? 'Search',
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -.4,
                  ),
                ),
                if (activeGenre != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    'A genre-led mix, extended with artists and sounds connected to it.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ],
              if (activeGenre == null) ...[
                SizedBox(height: isDiscoverHome ? 10 : 2),
                _discoverSearchBar(
                  showBack: _isSearchActive || query.isNotEmpty,
                ),
                const SizedBox(height: 12),
              ],
              if (activeGenre != null) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _tonalPill(
                      label: 'All categories',
                      icon: Icons.arrow_back_rounded,
                      onTap: () => setState(() {
                        _activeGenre = null;
                        _activeGenreParams = null;
                        _genreTracks = const [];
                        _genrePage = 0;
                        _genreCanLoadMore = true;
                        _message = '';
                      }),
                    ),
                  ),
                ),
                _genreStationPreview(activeGenre, genrePreviewCovers, accent),
                if (_genreLoading && _genreTracks.isEmpty)
                  const LoadingRows()
                else if (_genreTracks.isEmpty)
                  _emptyLibrary(
                    message: _message.isEmpty
                        ? 'No tracks are available in this mix yet.'
                        : _message,
                  )
                else ...[
                  _sectionTitle(
                    'Popular in $activeGenre',
                    subtitle: _activeGenreParams == null
                        ? 'Songs matching this style.'
                        : 'A curated genre station, followed by related discoveries.',
                  ),
                  const SizedBox(height: 8),
                ],
              ] else if (isSearchIdle) ...[
                if (_recentSearches.isNotEmpty) ...[
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Recent searches',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: _clearRecentSearches,
                        child: const Text('Clear'),
                      ),
                    ],
                  ),
                  for (final term in _recentSearches.take(6))
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(
                        Icons.history_rounded,
                        size: 19,
                        color: LumaColors.muted,
                      ),
                      title: Text(
                        term,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Fill search',
                            visualDensity: VisualDensity.compact,
                            onPressed: () {
                              _search.value = TextEditingValue(
                                text: term,
                                selection: TextSelection.collapsed(
                                  offset: term.length,
                                ),
                              );
                              _handleSearchTyping(term);
                            },
                            icon: const Icon(
                              Icons.north_west_rounded,
                              size: 17,
                              color: LumaColors.muted,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Remove',
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _removeRecentSearch(term),
                            icon: const Icon(
                              Icons.close_rounded,
                              size: 17,
                              color: LumaColors.muted,
                            ),
                          ),
                        ],
                      ),
                      onTap: () => _submitSearch(term),
                    ),
                  const SizedBox(height: 12),
                ],
                if (_recent.isNotEmpty) ...[
                  _sectionTitle('Recently played'),
                  const SizedBox(height: 6),
                  for (final track in _recent.take(6))
                    _trackTile(track, _recent, compactTrailing: true),
                ],
              ] else if (isDiscoverHome) ...[
                SizedBox(
                  height: 34,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      _tonalPill(
                        label: 'Surprise me',
                        icon: Icons.shuffle_rounded,
                        onTap: _surpriseMeLoading ? () {} : _surpriseMeRadio,
                      ),
                      const SizedBox(width: 8),
                      _tonalPill(
                        label: 'Albums',
                        onTap: () => _changeNav(_navAlbums),
                      ),
                      const SizedBox(width: 8),
                      _tonalPill(
                        label: 'Artists',
                        onTap: () => _changeNav(_navArtists),
                      ),
                      for (final chip in quickChips.skip(1)) ...[
                        const SizedBox(width: 8),
                        _tonalPill(
                          label: chip,
                          selected: _searchQuickFilter == chip,
                          onTap: () => setState(
                            () => _searchQuickFilter =
                                _searchQuickFilter == chip ? 'Explore all' : chip,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                if (_searchQuickFilter != 'Explore all') ...[
                  _quickFilterShelf(quickChipTracks),
                  const SizedBox(height: 20),
                ],
                const Text(
                  'Browse categories',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -.3,
                  ),
                ),
                const SizedBox(height: 12),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: min(10, MoodGenreCarousel.genres.length),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisExtent: 80,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                  ),
                  itemBuilder: (context, index) {
                    final genre = MoodGenreCarousel.genres[index];
                    final tint = categoryTints[index % categoryTints.length];
                    final previewTracks =
                        genreArtworkMap[genre.name] ?? const <Track>[];
                    final previewTrack = previewTracks.firstOrNull;
                    return Material(
                      color: tint,
                      borderRadius: BorderRadius.circular(10),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => _openGenre(genre.name),
                        borderRadius: BorderRadius.circular(10),
                        child: Stack(
                          children: [
                            Positioned(
                              right: -8,
                              bottom: -8,
                              child: Transform.rotate(
                                angle: .22,
                                child: previewTrack != null
                                    ? Opacity(
                                        opacity: .86,
                                        child: TrackCover(
                                          track: previewTrack,
                                          size: 54,
                                          radius: 6,
                                        ),
                                      )
                                    : Icon(
                                        genre.icon,
                                        size: 46,
                                        color: Colors.white.withValues(alpha: .16),
                                      ),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 10, 44, 10),
                              child: Align(
                                alignment: Alignment.bottomLeft,
                                child: Text(
                                  genre.name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w700,
                                    height: 1.15,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 24),
                if (spotlightTrack != null) ...[
                  _sonicSpotlightBanner(spotlightTrack, accent),
                  const SizedBox(height: 24),
                ],
                _sectionTitle('Suggested songs'),
                const SizedBox(height: 12),
                _horizontalCards(
                  _suggestedTracks.take(10).toList(),
                  emptyMessage: 'Play or like tracks to shape your mix.',
                  emptyActionLabel: 'Play a mix',
                  onEmptyAction: _startSuggestedMix,
                ),
              ] else ...[
                SizedBox(
                  height: 34,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final chip in const [
                        'All',
                        'Songs',
                        'Artists',
                        'Albums',
                        'Library',
                      ]) ...[
                        if (chip != 'All') const SizedBox(width: 8),
                        _tonalPill(
                          label: chip,
                          selected: _searchResultFilter == chip,
                          onTap: () => setState(() => _searchResultFilter = chip),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                if (_loading || _liveSuggestionLoading)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                        minHeight: 2,
                        color: accent,
                        backgroundColor: LumaTokens.of(context).surfaceRaised,
                      ),
                    ),
                  ),
                if (combinedTracks.isEmpty &&
                    combinedArtists.isEmpty &&
                    combinedAlbums.isEmpty &&
                    localMatches.isEmpty &&
                    !_loading &&
                    !_liveSuggestionLoading)
                  _emptyLibrary(
                    message: _message.isNotEmpty
                        ? _message
                        : 'Try another spelling or search for an artist.',
                  )
                else if (_searchResultFilter == 'All') ...[
                  if (combinedTracks.isNotEmpty) ...[
                    const Text(
                      'Top result',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -.2,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Builder(
                      builder: (context) {
                        final top = combinedTracks.first;
                        return Material(
                          color: LumaTokens.of(context).surfaceRaised,
                          borderRadius: BorderRadius.circular(12),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () => unawaited(
                              _play(top, combinedTracks, fromSearch: true),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Row(
                                children: [
                                  TrackCover(
                                    track: top,
                                    size: 60,
                                    radius: 8,
                                    offlineUnavailable:
                                        _hasNetworkConnectivity == false,
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          top.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.w700,
                                            color: LumaColors.ink,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          'Song · ${top.displayArtist}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 13,
                                            color: LumaColors.muted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Play top result',
                                    onPressed: () => unawaited(
                                      _play(top, combinedTracks, fromSearch: true),
                                    ),
                                    icon: Icon(
                                      _current?.id == top.id && _player.playing
                                          ? Icons.pause_circle_filled_rounded
                                          : Icons.play_circle_filled_rounded,
                                      size: 36,
                                      color: LumaColors.ink,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Track options',
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () =>
                                        unawaited(_showTrackActions(top)),
                                    icon: const Icon(
                                      Icons.more_vert_rounded,
                                      size: 19,
                                      color: LumaColors.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: _sectionTitle(
                            'Songs',
                            subtitle: _songCount(combinedTracks.length),
                          ),
                        ),
                        if (combinedTracks.length > 6)
                          TextButton(
                            onPressed: () =>
                                setState(() => _searchResultFilter = 'Songs'),
                            child: Text('See all (${combinedTracks.length})'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    for (final track in combinedTracks.take(6))
                      _trackTile(track, combinedTracks),
                  ],
                  if (combinedArtists.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    _sectionTitle('Artists'),
                    const SizedBox(height: 6),
                    for (final artist in combinedArtists.take(4))
                      _catalogEntityTile(artist),
                  ],
                  if (combinedAlbums.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    _sectionTitle('Albums'),
                    const SizedBox(height: 6),
                    for (final album in combinedAlbums.take(4))
                      _catalogEntityTile(album),
                  ],
                  if (localMatches.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    _sectionTitle(
                      'In your library',
                      subtitle: _songCount(localMatches.length),
                    ),
                    const SizedBox(height: 6),
                    for (final track in localMatches.take(4))
                      _trackTile(track, localMatches),
                  ],
                ] else if (_searchResultFilter == 'Artists') ...[
                  for (final artist in combinedArtists)
                    _catalogEntityTile(artist),
                ] else if (_searchResultFilter == 'Albums') ...[
                  for (final album in combinedAlbums) _catalogEntityTile(album),
                ] else if (_searchResultFilter == 'Songs' &&
                    combinedTracks.isNotEmpty) ...[
                  _sectionTitle('Songs', subtitle: _songCount(combinedTracks.length)),
                  const SizedBox(height: 8),
                ] else if (_searchResultFilter == 'Library' &&
                    localMatches.isNotEmpty) ...[
                  _sectionTitle(
                    'In your library',
                    subtitle: _songCount(localMatches.length),
                  ),
                  const SizedBox(height: 8),
                ],
              ],
            ]),
          ),
        ),
        if (lazyTrackResults != null) ...[
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            sliver: SliverFixedExtentList.builder(
              itemExtent: _visualTheme.rowHeight,
              itemCount: lazyTrackResults.length,
              itemBuilder: (context, index) =>
                  _trackTile(lazyTrackResults[index], lazyTrackResults),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              18,
              10,
              18,
              _bottomScrollClearance(context),
            ),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (activeGenre != null) ...[
                    if (_loadingMoreDiscover)
                      const GenreLoadingFooter()
                    else
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          OutlinedButton.icon(
                            onPressed: () => _fetchMoreGenreDiscover(
                              maxAppends: 12,
                              queueRevision: _queueRevision,
                              explicitQueueRequest: true,
                            ),
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: Text(
                              _genreCanLoadMore
                                  ? 'More like $activeGenre'
                                  : 'Another $activeGenre mix',
                            ),
                          ),
                          IconButton.outlined(
                            tooltip: 'Show another $activeGenre mix',
                            onPressed: () => _fetchMoreGenreDiscover(
                              maxAppends: 12,
                              replaceVisible: true,
                              queueRevision: _queueRevision,
                            ),
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                          ),
                        ],
                      ),
                  ] else if (_current != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: _loadingMoreDiscover
                              ? null
                              : () => _fetchMoreDiscover(),
                          icon: const Icon(Icons.explore_outlined, size: 17),
                          label: Text(
                            _loadingMoreDiscover
                                ? 'Finding related songs…'
                                : 'Find related songs',
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: LumaColors.ink,
                            backgroundColor: LumaColors.surface,
                            side: const BorderSide(color: LumaColors.border),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                LumaRadii.playlistRow,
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
        ],
      ],
    );
  }

  Widget _catalogTabs() => Row(
    children: [
      for (final item in const [
        (index: _navSearch, label: 'Songs'),
        (index: _navAlbums, label: 'Albums'),
        (index: _navArtists, label: 'Artists'),
      ]) ...[
        if (item.index != _navSearch) const SizedBox(width: 8),
        _tonalPill(
          label: item.label,
          selected: _navIndex == item.index,
          onTap: () => _changeNav(item.index),
        ),
      ],
    ],
  );

  Widget _offlineVaultCard(Color accent) {
    final rawMb = _offline.length * 3.8;
    final sizeLabel = rawMb >= 1024
        ? '~${(rawMb / 1024).toStringAsFixed(1)} GB'
        : '~${rawMb.toStringAsFixed(1)} MB';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: LumaTokens.of(context).surfaceRaised,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.offline_pin_rounded,
                color: LumaColors.ink,
                size: 19,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Offline Vault',
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                '${_offline.length} songs · $sizeLabel',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _tonalPill(
                  label: 'Offline mix',
                  icon: Icons.radio_rounded,
                  selected: _offline.isNotEmpty,
                  onTap: _offline.isEmpty
                      ? () {}
                      : () {
                          final shuffled = List<Track>.from(_offline)
                            ..shuffle(_random);
                          unawaited(_play(shuffled.first, shuffled));
                        },
                ),
                const SizedBox(width: 8),
                _tonalPill(
                  label: 'YouTube likes',
                  icon: Icons.favorite_outline_rounded,
                  onTap: _importYouTubeLikes,
                ),
                const SizedBox(width: 8),
                _tonalPill(
                  label: 'Import',
                  icon: Icons.playlist_add_rounded,
                  onTap: _importPlaylist,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _libraryView(Color accent) {
    _scheduleLibraryScrubberVisibilityCheck();
    final tracks = _visibleTracks;
    final collectionTracks = _libraryCollectionTracks;
    final selectedTracks = collectionTracks
        .where((track) => _selectedLibraryTrackIds.contains(track.id))
        .toList(growable: false);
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
    final showLetterRail = showLetterSections && tracks.length >= 16;
    final showFastScrubber =
        !isPlaylistOverview &&
        !isLoadingDevice &&
        tracks.length >= 8 &&
        !showLetterRail;
    final letterIndex = showLetterRail
        ? _letterIndexFor(tracks)
        : LibraryLetterIndex.empty;
    final letterRailLetters = letterIndex.letters;
    final letterRailHeight = letterRailLetters.isEmpty
        ? 0.0
        : min(390.0, max(84.0, letterRailLetters.length * 12.0 + 8));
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

    void jumpToLibraryIndex(int targetIndex) {
      if (!_libraryScrollController.hasClients || tracks.isEmpty) return;
      final listStart = _libraryRowsStartOffset;
      if (listStart == null) return;
      final index = targetIndex.clamp(0, tracks.length - 1);
      final position = _libraryScrollController.position;
      final offset = (listStart + index * _visualTheme.rowHeight)
          .clamp(position.minScrollExtent, position.maxScrollExtent)
          .toDouble();
      _libraryScrollController.jumpTo(offset);
    }

    return Stack(
      children: [
        CustomScrollView(
          key: _libraryScrollViewKey,
            controller: _libraryScrollController,
            slivers: [
              SliverToBoxAdapter(child: _topBar()),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Library',
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineMedium
                                    ?.copyWith(
                                      fontSize: 28,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -.4,
                                    ),
                              ),

                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        _tonalPill(
                          label: 'New',
                          icon: Icons.add_rounded,
                          onTap: _createPlaylist,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 7,
                          ),
                        ),
                        const SizedBox(width: 6),
                        _tonalPill(
                          label: 'Import',
                          icon: Icons.download_rounded,
                          onTap: _importPlaylist,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 7,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    _libraryFilters(accent),
                    if (isPlaylistOverview) ...[
                      const SizedBox(height: 16),
                      _offlineVaultCard(accent),
                      const SizedBox(height: 20),
                      _playlistShelf(),
                    ],
                    if (isDeviceLibrary) ...[
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _tonalPill(
                            label: 'Refresh library',
                            icon: Icons.refresh_rounded,
                            onTap: _loading ? () {} : _loadDevice,
                          ),
                          _tonalPill(
                            label: 'Choose audio files',
                            icon: Icons.add_rounded,
                            onTap: _loading ? () {} : _pickDeviceAudio,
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
                        child: Row(
                          children: [
                            if (selectedPlaylist case final playlist?) ...[
                              _playlistMosaic(playlist, size: 52),
                              const SizedBox(width: 12),
                            ],
                            Expanded(
                              child: KeyedSubtree(
                                key: ValueKey(collectionTitle),
                                child: _sectionTitle(
                                  collectionTitle,
                                  subtitle: _songCount(tracks.length),
                                ),
                              ),
                            ),
                            if (showNowPlaying)
                              IconButton(
                                tooltip: 'Locate playing song',
                                visualDensity: VisualDensity.compact,
                                onPressed: () =>
                                    unawaited(_jumpToLibraryTrack(currentTrack)),
                                icon: const Icon(
                                  Icons.my_location_rounded,
                                  size: 19,
                                  color: LumaColors.muted,
                                ),
                              ),
                            if (!isDeviceLibrary) ...[
                              IconButton(
                                tooltip: _librarySearchOpen ? 'Close list search' : 'Find in list',
                                visualDensity: VisualDensity.compact,
                                onPressed: () {
                                  final next = !_librarySearchOpen;
                                  setState(() {
                                    _librarySearchOpen = next;
                                    if (!next) _clearLibraryTrackSearch();
                                  });
                                  if (next) {
                                    WidgetsBinding.instance.addPostFrameCallback((_) {
                                      if (mounted) _libraryTrackSearchFocusNode.requestFocus();
                                    });
                                  }
                                },
                                icon: Icon(
                                  Icons.search_rounded,
                                  size: 20,
                                  color: _librarySearchOpen || _libraryTrackQuery.isNotEmpty ? accent : LumaColors.muted,
                                ),
                              ),
                              IconButton(
                                tooltip: _libraryTrackSort == _LibraryTrackSort.title ? 'Turn off A-Z browsing' : 'Sort A-Z',
                                visualDensity: VisualDensity.compact,
                                onPressed: () => _setLibraryTrackSort(_libraryTrackSort == _LibraryTrackSort.title ? _LibraryTrackSort.collection : _LibraryTrackSort.title),
                                icon: Icon(
                                  Icons.sort_by_alpha_rounded,
                                  size: 19,
                                  color: _libraryTrackSort == _LibraryTrackSort.title ? accent : LumaColors.muted,
                                ),
                              ),
                              PopupMenuButton<_LibraryTrackSort>(
                                tooltip: 'Sort songs',
                                initialValue: _libraryTrackSort,
                                onSelected: _setLibraryTrackSort,
                                icon: Icon(
                                  Icons.swap_vert_rounded,
                                  size: 20,
                                  color: _libraryTrackSort != _LibraryTrackSort.collection &&
                                          _libraryTrackSort != _LibraryTrackSort.title
                                      ? accent
                                      : LumaColors.muted,
                                ),
                                itemBuilder: (context) => [
                                  const PopupMenuItem(
                                    value: _LibraryTrackSort.collection,
                                    child: Text('Collection order'),
                                  ),
                                  const PopupMenuItem(
                                    value: _LibraryTrackSort.title,
                                    child: Text('A–Z'),
                                  ),
                                  if (collectionTracks.any((t) => t.artist.trim().isNotEmpty))
                                    const PopupMenuItem(
                                      value: _LibraryTrackSort.artist,
                                      child: Text('Artist · A to Z'),
                                    ),
                                  if (collectionTracks.any((t) => t.year.trim().isNotEmpty))
                                    const PopupMenuItem(
                                      value: _LibraryTrackSort.year,
                                      child: Text('Year · newest first'),
                                    ),
                                  if (collectionTracks.any((t) => t.genre.trim().isNotEmpty))
                                    const PopupMenuItem(
                                      value: _LibraryTrackSort.genre,
                                      child: Text('Genre · A to Z'),
                                    ),
                                  const PopupMenuItem(
                                    value: _LibraryTrackSort.recent,
                                    child: Text('Recently played'),
                                  ),
                                ],
                              ),
                            ],
                            if (selectedPlaylist != null || _libraryIndex == 0)
                              _tonalPill(
                                label: 'Download',
                                icon: Icons.download_for_offline_rounded,
                                onTap: () => _saveCollectionOffline(
                                  selectedPlaylist?.tracks ?? _liked,
                                  selectedPlaylist?.name ?? 'Liked songs',
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 11,
                                  vertical: 7,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (selectedPlaylist case final playlist?)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                _tonalPill(
                                  label: 'Playlists',
                                  icon: Icons.arrow_back_rounded,
                                  onTap: () => setState(() {
                                    _selectedPlaylistId = null;
                                  }),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 11,
                                    vertical: 7,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                _tonalPill(
                                  label: 'Edit',
                                  icon: Icons.edit_outlined,
                                  onTap: () => _editPlaylist(playlist),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 11,
                                    vertical: 7,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                _tonalPill(
                                  label: playlist.published
                                      ? 'Unpublish'
                                      : 'Publish',
                                  icon: playlist.published
                                      ? Icons.public_off_rounded
                                      : Icons.public_rounded,
                                  onTap: () =>
                                      _togglePlaylistPublishing(playlist),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 11,
                                    vertical: 7,
                                  ),
                                ),
                                if (playlist.published) ...[
                                  const SizedBox(width: 8),
                                  _tonalPill(
                                    label: 'Copy link',
                                    icon: Icons.link_rounded,
                                    onTap: () => _copyPlaylistLink(playlist),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 11,
                                      vertical: 7,
                                    ),
                                  ),
                                ],
                                const SizedBox(width: 8),
                                _tonalPill(
                                  label: 'Delete',
                                  icon: Icons.delete_outline_rounded,
                                  onTap: () => _deletePlaylist(playlist),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 11,
                                    vertical: 7,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (tracks.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: Material(
                                color: LumaColors.ink,
                                borderRadius: BorderRadius.circular(10),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: () =>
                                      unawaited(_play(tracks.first, tracks)),
                                  child: SizedBox(
                                    height: 40,
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: const [
                                        Icon(
                                          Icons.play_arrow_rounded,
                                          size: 20,
                                          color: LumaColors.background,
                                        ),
                                        SizedBox(width: 6),
                                        Text(
                                          'Play',
                                          style: TextStyle(
                                            color: LumaColors.background,
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Material(
                                color: LumaTokens.of(context).surfaceRaised,
                                borderRadius: BorderRadius.circular(10),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: () {
                                    final shuffled = List<Track>.from(tracks)
                                      ..shuffle(_random);
                                    unawaited(_play(shuffled.first, shuffled));
                                  },
                                  child: SizedBox(
                                    height: 40,
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: const [
                                        Icon(
                                          Icons.shuffle_rounded,
                                          size: 18,
                                          color: LumaColors.ink,
                                        ),
                                        SizedBox(width: 6),
                                        Text(
                                          'Shuffle',
                                          style: TextStyle(
                                            color: LumaColors.ink,
                                            fontSize: 14,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                      ],
                      _libraryTrackControls(
                        totalTracks: collectionTracks.length,
                        visibleTracks: tracks.length,
                        showSort: !isDeviceLibrary,
                        jumpTracks: tracks,
                        metadataTracks: collectionTracks,
                        accent: accent,
                      ),
                      if (isDeviceLibrary) _deviceSortControls(),
                      const SizedBox(height: 8),
                      if (isLoadingDevice) const LoadingRows(),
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
                    showLetterRail
                        ? 64
                      : showFastScrubber
                      ? 24
                        : 18,
                    0,
                  ),
                  sliver: SliverReorderableList(
                    itemCount: tracks.length,
                    onReorderItem: _reorderDeviceTracks,
                    itemBuilder: (context, index) {
                      final track = tracks[index];
                      return KeyedSubtree(
                        key: _libraryTrackKey(track.id),
                        child: SizedBox(
                          height: _visualTheme.rowHeight,
                          child: _deviceTrackTile(
                            track,
                            tracks,
                            index,
                            compactTrailing: showLetterSections,
                          ),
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
                    showLetterRail
                        ? 56
                      : showFastScrubber
                      ? 24
                        : 18,
                    0,
                  ),
                  sliver: SliverFixedExtentList.builder(
                    itemExtent: _visualTheme.rowHeight,
                    itemCount: tracks.length,
                    itemBuilder: (context, index) => _trackTile(
                      tracks[index],
                      tracks,
                      compactTrailing: showLetterSections,
                    libraryIndex: index,
                    ),
                  ),
                ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: selectedTracks.isNotEmpty
                      ? 108.0
                      : _bottomScrollClearance(context),
                ),
              ),
            ],
          ),
        if (!isPlaylistOverview &&
            !isLoadingDevice &&
            tracks.isNotEmpty &&
            showLetterSections &&
            showLetterRail)
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _libraryScrollController,
              builder: (context, _) {
                final scrollOffset = _libraryScrollController.hasClients
                    ? _libraryScrollController.position.pixels
                    : 0.0;
                final listStart = _libraryRowsStartOffset;
                if (listStart == null) return const SizedBox.shrink();
                final listEnd =
                    listStart + tracks.length * _visualTheme.rowHeight;
                return LayoutBuilder(
                  builder: (context, constraints) {
                    final bottomObstruction = selectedTracks.isNotEmpty
                        ? 104.0
                        : 12.0;
                    final viewportBottom = max(
                      0.0,
                      constraints.maxHeight - bottomObstruction,
                    );
                    final visibleListTop = (listStart - scrollOffset).clamp(
                      0.0,
                      viewportBottom,
                    );
                    final visibleListBottom = (listEnd - scrollOffset).clamp(
                      0.0,
                      viewportBottom,
                    );
                    final visibleListHeight = max(
                      0.0,
                      visibleListBottom - visibleListTop,
                    );
                    final visibleRailHeight = min(
                      letterRailHeight,
                      visibleListHeight,
                    );
                    final top =
                        visibleListTop +
                        max(0.0, visibleListHeight - visibleRailHeight) / 2;
                    final minimumRailHeight =
                        letterRailLetters.length * 10.0 + 8;
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        if (visibleRailHeight >= minimumRailHeight)
                          Positioned(
                            right: 8,
                            top: top,
                            child: AlphabetScrubber(
                              indexData: letterIndex,
                              railHeight: visibleRailHeight,
                              accent: accent,
                              onJumpToIndex: jumpToLibraryIndex,
                            ),
                          ),
                      ],
                    );
                  },
                );
                              },
                            ),
                          ),
        if (showFastScrubber)
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _libraryScrollController,
              builder: (context, _) {
                final scrollOffset = _libraryScrollController.hasClients
                    ? _libraryScrollController.position.pixels
                    : 0.0;
                final listStart = _libraryRowsStartOffset;
                if (listStart == null) return const SizedBox.shrink();
                final listEnd =
                    listStart + tracks.length * _visualTheme.rowHeight;
                return LayoutBuilder(
                  builder: (context, constraints) {
                    final bottomObstruction = selectedTracks.isNotEmpty
                        ? 104.0
                        : 12.0;
                    final viewportBottom = max(
                      0.0,
                      constraints.maxHeight - bottomObstruction,
                    );
                    final visibleListTop = (listStart - scrollOffset).clamp(
                      0.0,
                      viewportBottom,
                    );
                    final visibleListBottom = (listEnd - scrollOffset).clamp(
                      0.0,
                      viewportBottom,
                    );
                    final visibleListHeight = max(
                      0.0,
                      visibleListBottom - visibleListTop,
                    );
                    final railHeight = min(420.0, visibleListHeight - 12);
                    if (railHeight < 96) return const SizedBox.shrink();
                    final top =
                        visibleListTop +
                        max(0.0, (visibleListHeight - railHeight) / 2);
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned(
                          right: 2,
                          top: top,
                          child: LibraryFastScrubber(
                            itemCount: tracks.length,
                            currentIndex:
                                ((scrollOffset - listStart) /
                                        max(_visualTheme.rowHeight, 1))
                                    .floor()
                                    .clamp(0, tracks.length - 1)
                                    .toInt(),
                            railHeight: railHeight,
                            accent: accent,
                            labelForIndex: (index) => tracks[index].title,
                            onJumpToIndex: jumpToLibraryIndex,
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        if (selectedTracks.isNotEmpty)
          Positioned(
            left: 12,
            right: 12,
            bottom: 8,
            child: _librarySelectionActions(selectedTracks, accent),
          ),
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
              color: LumaTokens.of(context).surfaceRaised,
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

  Widget _librarySelectionActions(List<Track> selectedTracks, Color accent) {
    final downloadedIds = _offline.map((track) => track.id).toSet();
    final notDownloaded = selectedTracks
        .where((track) => !track.isLocal && !downloadedIds.contains(track.id))
        .toList(growable: false);
    final selectedDownloadCount = selectedTracks
        .where((track) => downloadedIds.contains(track.id))
        .length;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: LumaTokens.of(context).surfaceRaised,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Icon(
                Icons.check_circle_outline_rounded,
                color: LumaColors.ink,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${_songCount(selectedTracks.length)} selected',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
              IconButton(
                tooltip: 'Clear selection',
                visualDensity: VisualDensity.compact,
                onPressed: _clearLibraryTrackSelection,
                icon: const Icon(Icons.close_rounded, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _tonalPill(
                label: 'Add to playlist',
                icon: Icons.playlist_add_rounded,
                selected: true,
                onTap: () => _showPlaylistPickerForTracks(selectedTracks),
              ),
              if (notDownloaded.isNotEmpty)
                _tonalPill(
                  label: 'Download · ${notDownloaded.length}',
                  icon: Icons.download_rounded,
                  onTap: () => _saveCollectionOffline(
                    notDownloaded,
                    '${_songCount(notDownloaded.length)} selected',
                  ),
                ),
              if (selectedDownloadCount > 0)
                _tonalPill(
                  label: 'Remove · $selectedDownloadCount',
                  icon: Icons.delete_outline_rounded,
                  onTap: () => _removeSelectedDownloads(selectedTracks),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _libraryTrackControls({
    required int totalTracks,
    required int visibleTracks,
    required bool showSort,
    required List<Track> jumpTracks,
    required List<Track> metadataTracks,
    required Color accent,
  }) {
    if (!_librarySearchOpen && _libraryTrackQuery.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _libraryTrackSearch,
            focusNode: _libraryTrackSearchFocusNode,
          onChanged: (value) {
            _librarySearchDebounce?.cancel();
            if (value.isEmpty) {
              setState(() => _libraryTrackQuery = '');
              return;
            }
            _librarySearchDebounce = Timer(
              const Duration(milliseconds: 120),
              () {
                if (mounted) setState(() => _libraryTrackQuery = value);
              },
            );
          },
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            filled: true,
            fillColor: LumaTokens.of(context).surfaceRaised,
            prefixIcon: const Icon(Icons.search_rounded, size: 19),
            hintText: switch (_librarySearchWithin) {
              _LibrarySearchWithin.all => 'Find in list',
              _LibrarySearchWithin.artist => 'Search artists',
              _LibrarySearchWithin.year => 'Search release year',
              _LibrarySearchWithin.genre => 'Search genres',
            },
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              vertical: 8,
              horizontal: 12,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide.none,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide.none,
            ),
            suffixIcon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_libraryTrackQuery.isNotEmpty || _librarySearchOpen)
                  IconButton(
                    tooltip: 'Clear search',
                    onPressed: () {
                      setState(() {
                        _librarySearchOpen = false;
                        _clearLibraryTrackSearch();
                      });
                    },
                    icon: const Icon(Icons.close_rounded),
                  ),
              ],
            ),
          ),
        ),
        if (_libraryTrackQuery.isNotEmpty) ...[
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
                for (final option in _LibrarySearchWithin.values.where((option) {
                  if (option == _LibrarySearchWithin.all) return true;
                  return metadataTracks.any(
                    (track) => switch (option) {
                      _LibrarySearchWithin.all => true,
                      _LibrarySearchWithin.artist =>
                        track.artist.trim().isNotEmpty,
                      _LibrarySearchWithin.year => track.year.trim().isNotEmpty,
                      _LibrarySearchWithin.genre => track.genre.trim().isNotEmpty,
                    },
                  );
                })) ...[
                  if (option != _LibrarySearchWithin.all)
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
                    backgroundColor: LumaTokens.of(context).surface,
                  selectedColor: accent.withValues(alpha: .16),
                  labelStyle: TextStyle(
                    color: _librarySearchWithin == option
                        ? accent
                        : LumaColors.muted,
                  ),
                  side: BorderSide.none,
                  onSelected: (_) => setState(() {
                    _librarySearchWithin = option;
                    if (_libraryTrackQuery.isEmpty) {
                      _libraryTrackSort = switch (option) {
                        _LibrarySearchWithin.all =>
                          _LibraryTrackSort.collection,
                        _LibrarySearchWithin.artist => _LibraryTrackSort.artist,
                        _LibrarySearchWithin.year => _LibraryTrackSort.year,
                        _LibrarySearchWithin.genre => _LibraryTrackSort.genre,
                      };
                    }
                  }),
                ),
              ],
              ],
            ),
          ),
        ],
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
              Tooltip(
                message: _libraryTrackSort == _LibraryTrackSort.title
                    ? 'Turn off A–Z browsing'
                    : 'Sort A–Z and browse by letter',
                child: TextButton.icon(
                  onPressed: () => _setLibraryTrackSort(
                    _libraryTrackSort == _LibraryTrackSort.title
                        ? _LibraryTrackSort.collection
                        : _LibraryTrackSort.title,
                  ),
                  icon: Icon(
                    Icons.sort_by_alpha_rounded,
                    size: 18,
                    color: _libraryTrackSort == _LibraryTrackSort.title
                        ? accent
                        : LumaColors.muted,
                  ),
                  label: const Text('A–Z'),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    foregroundColor:
                        _libraryTrackSort == _LibraryTrackSort.title
                        ? accent
                        : LumaColors.ink,
                  ),
                ),
              ),
              PopupMenuButton<_LibraryTrackSort>(
                tooltip: 'Sort songs',
                initialValue: _libraryTrackSort,
                onSelected: _setLibraryTrackSort,
                itemBuilder: (context) => [
                  const PopupMenuItem(
                    value: _LibraryTrackSort.collection,
                    child: Text('Collection order'),
                  ),
                  const PopupMenuItem(
                    value: _LibraryTrackSort.title,
                    child: Text('A–Z'),
                  ),
                  if (metadataTracks.any(
                    (track) => track.artist.trim().isNotEmpty,
                  ))
                    const PopupMenuItem(
                      value: _LibraryTrackSort.artist,
                      child: Text('Artist · A to Z'),
                    ),
                  if (metadataTracks.any(
                    (track) => track.year.trim().isNotEmpty,
                  ))
                    const PopupMenuItem(
                      value: _LibraryTrackSort.year,
                      child: Text('Year · newest first'),
                    ),
                  if (metadataTracks.any(
                    (track) => track.genre.trim().isNotEmpty,
                  ))
                    const PopupMenuItem(
                      value: _LibraryTrackSort.genre,
                      child: Text('Genre · A to Z'),
                    ),
                  const PopupMenuItem(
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
                    color: LumaTokens.of(context).surfaceRaised,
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
                        _LibraryTrackSort.genre => 'Genre',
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
  }

  LibraryLetterIndex _letterIndexFor(List<Track> tracks) {
    if (identical(_cachedLetterIndexSource, tracks)) {
      return _cachedLetterIndex;
    }
    return LibraryLetterIndex.empty;
  }

  Widget _trackTile(
    Track track,
    List<Track> tracks, {
    bool compactTrailing = false,
    int? libraryIndex,
  }) => TrackRowTile(
    key: ValueKey('row-${track.id}'),
    track: track,
    queue: tracks,
    isLiked: _isLiked(track),
    isDownloaded: _offline.any((item) => item.id == track.id),
    isCurrent: _current?.id == track.id,
    isPlaying: _current?.id == track.id && _playback.isPlaying,
    isPreparing: _preparingTrackId == track.id,
    selectionMode: _selectedLibraryTrackIds.isNotEmpty,
    isSelected: _selectedLibraryTrackIds.contains(track.id),
    compactTrailing: compactTrailing,
    offlineUnavailable: _hasNetworkConnectivity == false,
    onPlay: (queue) => _play(track, queue),
    onLike: () => _toggleLike(track),
    onToggleDownload: () => _toggleOffline(track),
    onAddToPlaylist: () => _showPlaylistPicker(track),
    onMore: () => _showTrackActions(track),
    onPlayNext: () => _enqueueTrack(track),
    onToggleSelection: () => _toggleLibraryTrackSelection(track),
    onBeginSelection: () =>
        _beginLibraryTrackSelection(track, tracks: tracks, index: libraryIndex),
    onSelectionDragUpdate: libraryIndex == null
        ? null
        : (details) =>
              _updateLibraryDragSelection(tracks, details.globalPosition),
    onSelectionDragEnd: libraryIndex == null ? null : _endLibraryDragSelection,
  );

  Iterable<Widget> _animatedTrackTiles(List<Track> tracks) sync* {
    for (var index = 0; index < tracks.length; index++) {
      yield _trackTile(tracks[index], tracks);
    }
  }

  Widget _deviceTrackTile(
    Track track,
    List<Track> tracks,
    int index, {
    bool compactTrailing = false,
  }) => Container(
    key: ValueKey('device-track-${track.id}'),
    child: Row(
      children: [
        Expanded(
          child: _trackTile(track, tracks, compactTrailing: compactTrailing),
        ),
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

  void _selectLibraryFilter(int value, {bool recordHistory = true}) {
    if (recordHistory && _navIndex == _navLibrary && _libraryIndex != value) {
      _libraryFilterHistory.add(_libraryIndex);
      if (_libraryFilterHistory.length > 12) {
        _libraryFilterHistory.removeAt(0);
      }
    }
    setState(() {
      _selectedLibraryTrackIds.clear();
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

  Widget _libraryFilters(Color accent) {
    final entries = <(int, String, IconData)>[
      (4, 'Playlists', Icons.queue_music_rounded),
      (0, 'Liked · ${_liked.length}', Icons.favorite_border_rounded),
      (2, 'Downloads · ${_offline.length}', Icons.download_outlined),
      (1, 'Recent', Icons.history_rounded),
      (3, 'On device', Icons.phone_android_rounded),
    ];
    // Every collection stays visible at once; a clipped horizontal strip
    // hid Downloads and On device behind a swipe nobody discovered.
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final entry in entries)
          _tonalPill(
            label: entry.$2,
            icon: entry.$3,
            selected: _libraryIndex == entry.$1,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6.5),
            onTap: () => _selectLibraryFilter(entry.$1),
          ),
      ],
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
                        padding: EdgeInsets.fromLTRB(18, 4, 18, 0),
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
                                IconButton.filledTonal(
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
                                      padding: EdgeInsets.only(
                                        bottom:
                                            MediaQuery.viewPaddingOf(
                                              sheetContext,
                                            ).bottom +
                                            16,
                                      ),
                                      itemCount: filtered.length,
                                      separatorBuilder: (_, _) =>
                                          const SizedBox(height: 8),
                                      itemBuilder: (context, index) {
                                        final playlist = filtered[index];
                                        final cover =
                                            playlist.coverUrl.isNotEmpty
                                            ? playlist.coverUrl
                                            : playlist
                                                  .tracks
                                                  .firstOrNull
                                                  ?.cover;
                                        return Material(
                                          color: LumaTokens.of(context)
                                              .surfaceRaised,
                                          borderRadius: BorderRadius.circular(
                                            LumaRadii.playlistRow,
                                          ),
                                          clipBehavior: Clip.antiAlias,
                                          child: InkWell(
                                            borderRadius: BorderRadius.circular(
                                              LumaRadii.playlistRow,
                                            ),
                                            onTap: () => Navigator.pop(
                                              sheetContext,
                                              playlist.id,
                                            ),
                                            child: Padding(
                                              padding: const EdgeInsets.all(10),
                                              child: Row(
                                                children: [
                                                  _playlistArtwork(
                                                    cover,
                                                    size: 48,
                                                    placeholderColor:
                                                        _playlistAccentColor(
                                                          playlist
                                                              .accentColorIndex,
                                                        ),
                                                  ),
                                                  const SizedBox(width: 12),
                                                  Expanded(
                                                    child: Column(
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .start,
                                                      children: [
                                                        Text(
                                                          playlist.name,
                                                          maxLines: 2,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style:
                                                              Theme.of(context)
                                                                  .textTheme
                                                                  .titleSmall,
                                                        ),
                                                        const SizedBox(
                                                          height: 4,
                                                        ),
                                                        Text(
                                                          '${playlist.tracks.length} ${playlist.tracks.length == 1 ? 'song' : 'songs'} · ${playlist.published ? 'Public' : 'Private'}',
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style: Theme.of(
                                                            context,
                                                          ).textTheme.bodySmall,
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                  const SizedBox(width: 6),
                                                  const Icon(
                                                    Icons.chevron_right_rounded,
                                                    color: LumaColors.muted,
                                                  ),
                                                ],
                                              ),
                                            ),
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
      _selectedLibraryTrackIds.clear();
      _resetLibraryScrubberState();
      _selectedPlaylistId = selectedId;
      _libraryIndex = 4;
      _clearLibraryTrackSearch();
      _message = '';
    });
    _changeNav(_navLibrary);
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
            ],
          );
        },
      ),
      const SizedBox(height: 8),
      if (_playlists.isNotEmpty) ...[
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final filter in _PlaylistVisibilityFilter.values) ...[
                if (filter != _PlaylistVisibilityFilter.all)
                  const SizedBox(width: 8),
                _tonalPill(
                  label: switch (filter) {
                    _PlaylistVisibilityFilter.all => 'All',
                    _PlaylistVisibilityFilter.publicOnly => 'Public',
                    _PlaylistVisibilityFilter.privateOnly => 'Private',
                  },
                  selected: _playlistVisibilityFilter == filter,
                  onTap: () =>
                      setState(() => _playlistVisibilityFilter = filter),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
      ],
      if (_playlists.isEmpty)
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: LumaTokens.of(context).surfaceRaised,
            borderRadius: BorderRadius.circular(12),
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
              _tonalPill(
                label: 'Create',
                selected: true,
                onTap: _createPlaylist,
              ),
            ],
          ),
        )
      else
        LayoutBuilder(
          builder: (context, constraints) {
            final filteredPlaylists = _playlists
                .where(
                  (p) => switch (_playlistVisibilityFilter) {
                    _PlaylistVisibilityFilter.all => true,
                    _PlaylistVisibilityFilter.publicOnly => p.published,
                    _PlaylistVisibilityFilter.privateOnly => !p.published,
                  },
                )
                .toList(growable: false);
            if (filteredPlaylists.isEmpty) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'No playlists match this filter yet.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              );
            }
            if (windowSizeClassFor(constraints.maxWidth).isCompact) {
              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: filteredPlaylists.length,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: constraints.maxWidth < 360 ? 1 : 2,
                  mainAxisExtent: 80,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                ),
                itemBuilder: (context, index) =>
                    _playlistShelfCard(filteredPlaylists[index]),
              );
            }
            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: filteredPlaylists.length,
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 280,
                mainAxisExtent: 80,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
              ),
              itemBuilder: (context, index) =>
                  _playlistShelfCard(filteredPlaylists[index]),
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
                      fontWeight: FontWeight.w700,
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
    return Material(
      color: selected
          ? LumaColors.ink.withValues(alpha: .16)
          : LumaTokens.of(context).surfaceRaised,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: InkWell(
        onTap: () {
          setState(() {
            _selectedLibraryTrackIds.clear();
            _resetLibraryScrubberState();
            _libraryIndex = 4;
            _selectedPlaylistId = playlist.id;
            _librarySearchWithin = _LibrarySearchWithin.all;
            _clearLibraryTrackSearch();
          });
          _scheduleLibraryScrubberVisibilityCheck();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: [
              Stack(
                children: [
                  _playlistMosaic(playlist, size: 54),
                  if (playlist.tracks.isNotEmpty)
                    Positioned(
                      right: 2,
                      bottom: 2,
                      child: GestureDetector(
                        onTap: () => unawaited(
                          _play(
                            playlist.tracks.first,
                            playlist.tracks,
                            useProvidedQueue: true,
                          ),
                        ),
                        child: Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: .72),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.play_arrow_rounded,
                            size: 14,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 10),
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
                    const SizedBox(height: 2),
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
            fontWeight: FontWeight.w700,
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
        color: LumaTokens.of(context).surfaceRaised,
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
    color: LumaTokens.of(context).surfaceRaised,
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

  Widget _bottomArea() {
    const destinations = <({int index, String label, IconData icon, IconData activeIcon})>[
      (
        index: 0,
        label: 'Browse',
        icon: Icons.home_outlined,
        activeIcon: Icons.home_rounded,
      ),
      (
        index: 1,
        label: 'Search',
        icon: Icons.search_rounded,
        activeIcon: Icons.search_rounded,
      ),
      (
        index: 2,
        label: 'Studio',
        icon: Icons.tune_rounded,
        activeIcon: Icons.tune_rounded,
      ),
      (
        index: 3,
        label: 'Library',
        icon: Icons.library_music_outlined,
        activeIcon: Icons.library_music_rounded,
      ),
      (
        index: 4,
        label: 'More',
        icon: Icons.more_horiz_rounded,
        activeIcon: Icons.more_horiz_rounded,
      ),
    ];
    final selected = _primaryNavigationIndex;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_current != null) _miniPlayer(),
        DecoratedBox(
          decoration: BoxDecoration(
            color: LumaTokens.of(context).canvas,
            border: Border(
              top: BorderSide(
                color: LumaColors.border.withValues(alpha: .42),
                width: 0.5,
              ),
            ),
          ),
          child: SafeArea(
            top: false,
            child: SizedBox(
              height: 60,
              child: Row(
                children: [
                  for (final item in destinations)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: selected == item.index,
                        label: item.label,
                        child: InkWell(
                          onTap: () => _changeNav(item.index),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 180),
                                width: 50,
                                height: 28,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: selected == item.index
                                      ? Colors.white.withValues(alpha: .12)
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Icon(
                                  selected == item.index
                                      ? item.activeIcon
                                      : item.icon,
                                  size: 22,
                                  color: selected == item.index
                                      ? LumaColors.ink
                                      : LumaColors.muted,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                item.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: selected == item.index
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: selected == item.index
                                      ? LumaColors.ink
                                      : LumaColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _miniPlayer() {
    final track = _current!;
    return MiniPlayerBar(
      track: track,
      isLiked: _isLiked(track),
      isPlaying: _player.playing,
      positionStream: _playback.positionStream,
      duration: () => _playback.activeDuration,
      artworkAccent: widget.artworkAccent,
      onOpen: () => unawaited(_openPlayer()),
      onToggleLike: () => _toggleLike(track),
      onTogglePlayback: _togglePlayback,
      onNext: () => _step(1),
      onPrevious: () => _step(-1),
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
                    lyricsPositionStream: _playback.lyricsPositionStream,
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
                      _notifyPlayerUiChanged();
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
                    offline: () => _hasNetworkConnectivity == false,
                    seekBarStyle: () => _seekBarStyle,
                    uiStateChanges: _playerUiChanges,
                    initialLyrics: lyrics,
                    queueSnapshot: _queueSnapshot,
                    onPlayQueuedTrack: (queued) {
                      _invalidateQueueRefills();
                      unawaited(_play(queued, _queue, continueQueue: true));
                    },
                    onReorderQueue: _reorderQueue,
                    onRemoveQueuedTrack: _removeQueuedTrack,
                    onClearQueue: _clearUpcoming,
                    onShuffleQueue: _shuffleUpcomingQueue,
                    onLoadMoreQueue: _loadMoreQueueTracks,
                    autoPlay: () => _autoPlayEnabled,
                    onToggleAutoPlay: _toggleAutoPlay,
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

class _QuickPicksPager extends StatefulWidget {
  const _QuickPicksPager({
    required this.pageCount,
    required this.pageBuilder,
  });

  final int pageCount;
  final IndexedWidgetBuilder pageBuilder;

  @override
  State<_QuickPicksPager> createState() => _QuickPicksPagerState();
}

class _QuickPicksPagerState extends State<_QuickPicksPager> {
  final PageController _controller = PageController();
  int _page = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: PageView.builder(
          controller: _controller,
          itemCount: widget.pageCount,
          onPageChanged: (value) => setState(() => _page = value),
          itemBuilder: (context, index) => widget.pageBuilder(context, index),
        ),
      ),
      const SizedBox(height: 6),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < widget.pageCount; i++)
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              margin: const EdgeInsets.symmetric(horizontal: 3),
              width: i == _page ? 14 : 5,
              height: 5,
              decoration: BoxDecoration(
                color: i == _page ? LumaColors.ink : LumaColors.border,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
        ],
      ),
    ],
  );
}
