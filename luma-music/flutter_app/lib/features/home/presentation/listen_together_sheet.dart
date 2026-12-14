import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:luma_music_mobile/core/models/track.dart';
import 'package:luma_music_mobile/core/theme/luma_theme.dart';
import 'package:luma_music_mobile/features/library/presentation/track_cover.dart';
import 'package:luma_music_mobile/features/player/domain/listening_room.dart';

class ListenTogetherViewState {
  const ListenTogetherViewState({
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

class ListenTogetherSheet extends StatefulWidget {
  const ListenTogetherSheet({
    super.key,
    required this.track,
    required this.canCreateRoom,
    required this.roomState,
    required this.onJoinRoom,
    required this.onCreateRoom,
    required this.onShareRoom,
    required this.onLeaveRoom,
    required this.onSearchRequestTracks,
    required this.onRequestTrack,
    required this.onResolveTrackRequest,
    required this.canQueueRequest,
    required this.onShareTrack,
  });

  final Track? track;
  final bool canCreateRoom;
  final ValueListenable<ListenTogetherViewState> roomState;
  final Future<void> Function(String code) onJoinRoom;
  final Future<void> Function(int durationMinutes) onCreateRoom;
  final Future<void> Function() onShareRoom;
  final Future<void> Function() onLeaveRoom;
  final Future<List<Track>> Function(String query) onSearchRequestTracks;
  final Future<void> Function(Track track) onRequestTrack;
  final Future<void> Function(
    ListeningRoomTrackRequest request,
    ListeningRoomRequestAction action,
  )
  onResolveTrackRequest;
  final bool Function(Track track) canQueueRequest;
  final VoidCallback? onShareTrack;

  @override
  State<ListenTogetherSheet> createState() => ListenTogetherSheetState();
}

class ListenTogetherSheetState extends State<ListenTogetherSheet> {
  int _selectedDurationMinutes = 30;
  Timer? _countdownTicker;
  final TextEditingController _inviteController = TextEditingController();
  final TextEditingController _requestSearchController =
      TextEditingController();
  List<Track> _requestSearchResults = const [];
  bool _searchingRequestTracks = false;
  final Set<String> _sendingRequestIds = {};
  final Set<String> _handlingRequestIds = {};
  String? _requestSearchError;
  String? _joinInputError;

  Track? get track => widget.track;
  ValueListenable<ListenTogetherViewState> get roomState => widget.roomState;
  Future<void> Function(String code) get onJoinRoom => widget.onJoinRoom;
  Future<void> Function(int durationMinutes) get onCreateRoom =>
      widget.onCreateRoom;
  Future<void> Function() get onShareRoom => widget.onShareRoom;
  Future<void> Function() get onLeaveRoom => widget.onLeaveRoom;
  Future<List<Track>> Function(String query) get onSearchRequestTracks =>
      widget.onSearchRequestTracks;
  Future<void> Function(Track track) get onRequestTrack =>
      widget.onRequestTrack;
  Future<void> Function(
    ListeningRoomTrackRequest request,
    ListeningRoomRequestAction action,
  )
  get onResolveTrackRequest => widget.onResolveTrackRequest;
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
    _requestSearchController.dispose();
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

  Future<void> _searchRequestTracks() async {
    final query = _requestSearchController.text.trim();
    if (query.length < 2) {
      setState(() => _requestSearchError = 'Type at least 2 characters.');
      return;
    }
    setState(() {
      _searchingRequestTracks = true;
      _requestSearchError = null;
      _requestSearchResults = const [];
    });
    try {
      final results = await onSearchRequestTracks(query);
      if (!mounted) return;
      setState(() {
        _requestSearchResults = results;
        if (results.isEmpty) {
          _requestSearchError = 'No playable Luma songs matched that search.';
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _requestSearchError = '$error');
    } finally {
      if (mounted) setState(() => _searchingRequestTracks = false);
    }
  }

  Future<void> _sendTrackRequest(Track track) async {
    if (!_sendingRequestIds.add(track.id)) return;
    setState(() {});
    try {
      await onRequestTrack(track);
      if (mounted) {
        setState(
          () => _requestSearchResults = _requestSearchResults
              .where((result) => result.id != track.id)
              .toList(growable: false),
        );
      }
    } finally {
      _sendingRequestIds.remove(track.id);
      if (mounted) setState(() {});
    }
  }

  Future<void> _handleTrackRequest(
    ListeningRoomTrackRequest request,
    ListeningRoomRequestAction action,
  ) async {
    if (!_handlingRequestIds.add(request.id)) return;
    setState(() {});
    try {
      await onResolveTrackRequest(request, action);
    } finally {
      _handlingRequestIds.remove(request.id);
      if (mounted) setState(() {});
    }
  }

  Widget _roomRequestsSection(
    BuildContext context,
    ListenTogetherViewState state,
  ) {
    final requests =
        state.snapshot?.requests ?? const <ListeningRoomTrackRequest>[];
    final pendingIds = requests
        .where((request) => request.isPending)
        .map((request) => request.track.id)
        .toSet();
    final accent = LumaTokens.of(context).playbackAccent;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Song requests',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            if (state.isHost && requests.any((request) => request.isPending))
              Text(
                '${requests.where((request) => request.isPending).length} pending',
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: accent, fontWeight: FontWeight.w700),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (!state.isHost) ...[
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _requestSearchController,
                  enabled: !_searchingRequestTracks,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => unawaited(_searchRequestTracks()),
                  decoration: InputDecoration(
                    hintText: 'Search songs to request',
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    isDense: true,
                    filled: true,
                    fillColor: LumaColors.surfaceRaised,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide.none,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: 'Search songs',
                onPressed: _searchingRequestTracks
                    ? null
                    : () => unawaited(_searchRequestTracks()),
                icon: _searchingRequestTracks
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.search_rounded),
              ),
            ],
          ),
          if (_requestSearchError != null) ...[
            const SizedBox(height: 6),
            Text(
              _requestSearchError!,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: LumaColors.muted),
            ),
          ],
          if (_requestSearchResults.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final result in _requestSearchResults)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: LumaColors.surfaceRaised,
                    borderRadius: BorderRadius.circular(LumaRadii.control),
                  ),
                  child: Row(
                    children: [
                      TrackCover(track: result, size: 42, radius: 8),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              result.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.labelLarge,
                            ),
                            Text(
                              result.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton.filledTonal(
                        tooltip: pendingIds.contains(result.id)
                            ? 'Already requested'
                            : 'Request song',
                        onPressed:
                            pendingIds.contains(result.id) ||
                                _sendingRequestIds.contains(result.id)
                            ? null
                            : () => unawaited(_sendTrackRequest(result)),
                        icon: _sendingRequestIds.contains(result.id)
                            ? const SizedBox.square(
                                dimension: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.add_rounded),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ],
        if (requests.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              state.isHost
                  ? 'No requests yet. Your friends can search Luma and request a song.'
                  : 'Search Luma and send a song request to the host.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          )
        else
          for (final request in requests.take(12))
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: LumaColors.surfaceRaised,
                  borderRadius: BorderRadius.circular(LumaRadii.control),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        TrackCover(track: request.track, size: 42, radius: 8),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                request.track.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.labelLarge,
                              ),
                              Text(
                                '${request.track.artist} · ${request.requesterName}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        if (!request.isPending)
                          Text(switch (request.status) {
                            ListeningRoomRequestStatus.queued => 'Queued',
                            ListeningRoomRequestStatus.played => 'Played',
                            ListeningRoomRequestStatus.rejected => 'Passed',
                            ListeningRoomRequestStatus.pending => 'Pending',
                          }, style: Theme.of(context).textTheme.labelSmall),
                      ],
                    ),
                    if (state.isHost && request.isPending) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed:
                                  _handlingRequestIds.contains(request.id) ||
                                      !widget.canQueueRequest(request.track)
                                  ? null
                                  : () => unawaited(
                                      _handleTrackRequest(
                                        request,
                                        ListeningRoomRequestAction.playNext,
                                      ),
                                    ),
                              icon: const Icon(
                                Icons.playlist_add_rounded,
                                size: 17,
                              ),
                              label: const Text('Play next'),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: FilledButton.icon(
                              onPressed:
                                  _handlingRequestIds.contains(request.id)
                                  ? null
                                  : () => unawaited(
                                      _handleTrackRequest(
                                        request,
                                        ListeningRoomRequestAction.playNow,
                                      ),
                                    ),
                              icon: const Icon(
                                Icons.play_arrow_rounded,
                                size: 17,
                              ),
                              label: const Text('Play now'),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Dismiss request',
                            onPressed: _handlingRequestIds.contains(request.id)
                                ? null
                                : () => unawaited(
                                    _handleTrackRequest(
                                      request,
                                      ListeningRoomRequestAction.reject,
                                    ),
                                  ),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    bottom: false,
    child: ValueListenableBuilder<ListenTogetherViewState>(
      valueListenable: roomState,
      builder: (context, state, _) {
        final activeTrack = state.snapshot?.track ?? track;
        final participants = state.snapshot?.participants ?? const [];
        final canCreate = widget.canCreateRoom;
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
                    'Share a room link or code to listen in sync with friends. Guests follow the host’s song, playback state, and position.',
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
                        'Start a track from Luma to create a listening room.',
                        style: TextStyle(color: LumaColors.muted),
                      ),
                    ),
                  if (state.roomCode != null) ...[
                    const SizedBox(height: 14),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: LumaColors.surfaceRaised,
                        borderRadius: BorderRadius.circular(LumaRadii.card),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  state.isHost ? 'YOUR ROOM CODE' : 'JOINED ROOM',
                                  style: const TextStyle(
                                    color: LumaColors.muted,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 1.0,
                                  ),
                                ),
                              ),
                              InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  Clipboard.setData(
                                    ClipboardData(text: state.roomCode!),
                                  );
                                  ScaffoldMessenger.of(context)
                                    ..hideCurrentSnackBar()
                                    ..showSnackBar(
                                      const SnackBar(
                                        content: Text('Room code copied'),
                                      ),
                                    );
                                },
                                child: const Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.copy_rounded,
                                        size: 14,
                                        color: LumaColors.ink,
                                      ),
                                      SizedBox(width: 4),
                                      Text(
                                        'Copy',
                                        style: TextStyle(
                                          color: LumaColors.ink,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          SelectableText(
                            state.roomCode!,
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(
                                  letterSpacing: 1.2,
                                  fontWeight: FontWeight.w800,
                                ),
                          ),
                          if (remainingSeconds != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              remainingSeconds == 0
                                  ? 'Invite expires now'
                                  : 'Expires in ${countdownLabel(remainingSeconds)}',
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
                  if (state.roomCode != null) ...[
                    const SizedBox(height: 16),
                    _roomRequestsSection(context, state),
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
                                borderRadius: BorderRadius.circular(10),
                                borderSide: BorderSide.none,
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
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
                    Row(
                      children: [
                        for (final option in const <(int, String)>[
                          (15, '15 min'),
                          (30, '30 min'),
                          (60, '1 hour'),
                        ]) ...[
                          if (option.$1 != 15) const SizedBox(width: 8),
                          Expanded(
                            child: Material(
                              color: _selectedDurationMinutes == option.$1
                                  ? LumaColors.ink
                                  : LumaColors.surfaceRaised,
                              borderRadius: BorderRadius.circular(10),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: state.isBusy
                                    ? null
                                    : () {
                                        HapticFeedback.selectionClick();
                                        setState(
                                          () => _selectedDurationMinutes =
                                              option.$1,
                                        );
                                      },
                                child: SizedBox(
                                  height: 40,
                                  child: Center(
                                    child: Text(
                                      option.$2,
                                      style: TextStyle(
                                        color:
                                            _selectedDurationMinutes ==
                                                option.$1
                                            ? LumaColors.background
                                            : LumaColors.ink,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 12),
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
                  if (track?.isOffline == true &&
                      canCreate &&
                      state.roomCode == null) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Your Luma download keeps playing here; guests will stream its online version.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                  if (track?.isLocal == true &&
                      !canCreate &&
                      state.roomCode == null) ...[
                    const SizedBox(height: 4),
                    Text(
                      'This device-only track has no matching online Luma version to share.',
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
