import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/models/track.dart';
import '../../../core/theme/luma_theme.dart';
import '../../library/presentation/track_cover.dart';

@immutable
class QueueSnapshot {
  const QueueSnapshot({
    required this.current,
    required this.queue,
    required this.currentIndex,
    required this.recent,
    this.recommendationContext = 'Picked from your listening',
  });

  final Track? current;
  final List<Track> queue;
  final int currentIndex;
  final List<Track> recent;
  final String recommendationContext;
}

class QueueSheet extends StatefulWidget {
  const QueueSheet({
    super.key,
    required this.snapshot,
    required this.onPlay,
    required this.onReorder,
    required this.onRemove,
    required this.onClear,
    required this.onShuffle,
    required this.onLoadMore,
    required this.onSaveAsPlaylist,
  });

  final ValueListenable<QueueSnapshot> snapshot;
  final ValueChanged<Track> onPlay;
  final void Function(int oldIndex, int newIndex) onReorder;
  final ValueChanged<int> onRemove;
  final VoidCallback onClear;
  final VoidCallback onShuffle;
  final Future<List<Track>> Function() onLoadMore;
  final ValueChanged<List<Track>> onSaveAsPlaylist;

  @override
  State<QueueSheet> createState() => _QueueSheetState();
}

class _QueueSheetState extends State<QueueSheet> {
  late List<Track> _queue;
  Track? _current;
  late int _currentIndex;
  bool _loadingMore = false;
  String? _loadMoreMessage;
  late QueueSnapshot _snapshot;

  @override
  void initState() {
    super.initState();
    _snapshot = widget.snapshot.value;
    _queue = List.of(_snapshot.queue);
    _current = _snapshot.current;
    _currentIndex = _snapshot.currentIndex;
    widget.snapshot.addListener(_syncSnapshot);
  }

  @override
  void didUpdateWidget(covariant QueueSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.snapshot != widget.snapshot) {
      oldWidget.snapshot.removeListener(_syncSnapshot);
      widget.snapshot.addListener(_syncSnapshot);
      _syncSnapshot();
    }
  }

  void _syncSnapshot() {
    if (!mounted) return;
    final snapshot = widget.snapshot.value;
    setState(() {
      _snapshot = snapshot;
      _queue = List.of(snapshot.queue);
      _current = snapshot.current;
      _currentIndex = snapshot.currentIndex;
    });
  }

  @override
  void dispose() {
    widget.snapshot.removeListener(_syncSnapshot);
    super.dispose();
  }

  void _play(Track track) {
    widget.onPlay(track);
    setState(() {
      _current = track;
      final index = _queue.indexWhere((item) => item.id == track.id);
      if (index >= 0) {
        _currentIndex = index;
      } else {
        _queue.add(track);
        _currentIndex = _queue.length - 1;
      }
    });
  }

  void _reorder(int oldIndex, int newIndex) {
    final upcomingStart = (_currentIndex + 1).clamp(0, _queue.length);
    final absoluteOld = oldIndex + upcomingStart;
    final absoluteNew = newIndex + upcomingStart;
    if (absoluteOld <= _currentIndex || absoluteNew <= _currentIndex) return;
    setState(() {
      final track = _queue.removeAt(absoluteOld);
      _queue.insert(absoluteNew, track);
      _currentIndex = _queue.indexWhere((item) => item.id == _current?.id);
    });
    widget.onReorder(absoluteOld, absoluteNew);
  }

  void _remove(int absoluteIndex) {
    if (absoluteIndex <= _currentIndex || absoluteIndex >= _queue.length) {
      return;
    }
    setState(() => _queue.removeAt(absoluteIndex));
    widget.onRemove(absoluteIndex);
    setState(() => _loadMoreMessage = 'Removed from the sequence.');
  }

  void _clear() {
    final keepThrough = _currentIndex + 1;
    setState(() {
      _queue = keepThrough <= 0 ? <Track>[] : _queue.take(keepThrough).toList();
      _loadMoreMessage = _current?.isLocal == true
          ? 'Sequence cleared. Add music from this device when you’re ready.'
          : 'Sequence cleared. Removed tracks are snoozed for 24 hours.';
    });
    widget.onClear();
  }

  List<Track> _tracksToSave() {
    if (_current == null) {
      final start = _currentIndex >= 0 && _currentIndex < _queue.length
          ? _currentIndex
          : 0;
      return _queue.skip(start).toList(growable: false);
    }

    final currentKey = _trackKey(_current!);
    final currentIndex = _queue.indexWhere(
      (track) => _trackKey(track) == currentKey,
    );
    if (currentIndex >= 0) {
      return _queue.skip(currentIndex).toList(growable: false);
    }
    return <Track>[_current!, ..._queue];
  }

  String _trackKey(Track track) =>
      '${track.source}\u001f${track.id}\u001f${track.isLocal ? track.uri : ''}';

  Future<void> _loadMore() async {
    if (_loadingMore) return;
    setState(() {
      _loadingMore = true;
      _loadMoreMessage = null;
    });
    try {
      final added = await widget.onLoadMore();
      if (!mounted) return;
      final known = _queue.map((track) => track.id).toSet();
      setState(() {
        _queue = [..._queue, ...added.where((track) => known.add(track.id))];
        _currentIndex = _queue.indexWhere((item) => item.id == _current?.id);
        if (added.isEmpty) {
          _loadMoreMessage = 'No new recommendations right now.';
        } else {
          _loadMoreMessage =
              'Added ${added.length} songs · ${_snapshot.recommendationContext}';
        }
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _loadMoreMessage = 'Could not load more songs. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final upcomingStart = (_currentIndex + 1).clamp(0, _queue.length);
    final upcoming = _queue.skip(upcomingStart).toList(growable: false);
    final tracksToSave = _tracksToSave();
    final earlier = _snapshot.recent
        .where((track) => track.id != _current?.id)
        .take(8)
        .toList(growable: false);
    final mediaSize = MediaQuery.sizeOf(context);
    final height = mediaSize.height;
    final horizontalInset = min(18.0, max(12.0, mediaSize.width * .045));
    final bottomInset = max(
      MediaQuery.paddingOf(context).bottom,
      MediaQuery.viewPaddingOf(context).bottom,
    );
    return SizedBox(
      height: min(height * .94, 900),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              horizontalInset,
              8,
              horizontalInset,
              max(LumaLayout.sheetBottomMin + 8, bottomInset + 24),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Queue',
                            style: Theme.of(context).textTheme.headlineSmall,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Your current song and what plays next.',
                            style: const TextStyle(
                              color: LumaColors.muted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close queue',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (_current case final track?) ...[
                  const _QueueSectionLabel(label: 'PLAYING NOW'),
                  const SizedBox(height: 7),
                  _CurrentTrackTile(track: track),
                ],
                const SizedBox(height: 18),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final compact = constraints.maxWidth < 390;
                    return Row(
                      children: [
                        Expanded(
                          child: _QueueSectionLabel(
                            label: 'UP NEXT',
                            detail:
                                '${upcoming.length} ${upcoming.length == 1 ? 'song' : 'songs'}',
                          ),
                        ),
                        IconButton(
                          tooltip: 'Shuffle songs coming up',
                          visualDensity: VisualDensity.compact,
                          onPressed: upcoming.length < 2
                              ? null
                              : () {
                                  HapticFeedback.selectionClick();
                                  widget.onShuffle();
                                },
                          icon: const Icon(Icons.shuffle_rounded, size: 19),
                        ),
                        TextButton.icon(
                          onPressed: _loadingMore ? null : _loadMore,
                          icon: _loadingMore
                              ? const SizedBox.square(
                                  dimension: 15,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    valueColor: AlwaysStoppedAnimation(
                                      LumaColors.muted,
                                    ),
                                  ),
                                )
                              : const Icon(Icons.add_rounded, size: 17),
                          label: Text(
                            _loadingMore
                                ? 'Finding…'
                                : compact
                                ? 'Add songs'
                                : 'Add 7 songs',
                          ),
                          style: TextButton.styleFrom(
                            foregroundColor: LumaColors.ink,
                          ),
                        ),
                        if (upcoming.isNotEmpty)
                          TextButton.icon(
                            onPressed: _clear,
                            icon: const Icon(Icons.clear_all_rounded, size: 16),
                            label: const Text('Clear'),
                            style: TextButton.styleFrom(
                              foregroundColor: LumaColors.muted,
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                      ],
                    );
                  },
                ),
                if (tracksToSave.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () =>
                          widget.onSaveAsPlaylist(List.of(tracksToSave)),
                      icon: const Icon(Icons.playlist_add_rounded),
                      label: const Text('Save queue as playlist'),
                    ),
                  ),
                ],
                if (_loadMoreMessage != null)
                  AnimatedSwitcher(
                    duration: LumaMotion.duration(context, LumaMotion.ui),
                    switchInCurve: LumaMotion.enterCurve,
                    switchOutCurve: LumaMotion.exitCurve,
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: animation.drive(
                          Tween<Offset>(
                            begin: const Offset(0, .12),
                            end: Offset.zero,
                          ),
                        ),
                        child: child,
                      ),
                    ),
                    child: Padding(
                      key: ValueKey(_loadMoreMessage),
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        _loadMoreMessage!,
                        style: const TextStyle(
                          color: LumaColors.muted,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ),
                AnimatedSwitcher(
                  duration: LumaMotion.duration(context, LumaMotion.ui),
                  switchInCurve: LumaMotion.enterCurve,
                  switchOutCurve: LumaMotion.exitCurve,
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: SlideTransition(
                      position: animation.drive(
                        Tween<Offset>(
                          begin: const Offset(0, .08),
                          end: Offset.zero,
                        ),
                      ),
                      child: child,
                    ),
                  ),
                  child: Padding(
                    key: ValueKey(_snapshot.recommendationContext),
                    padding: const EdgeInsets.only(bottom: 5),
                    child: Text(
                      _snapshot.recommendationContext,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: LumaColors.muted,
                        fontSize: 11,
                      ),
                    ),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.only(bottom: 5),
                  child: Text(
                    'Drag to reorder · tap a song to play it now',
                    style: TextStyle(color: LumaColors.muted, fontSize: 11),
                  ),
                ),
                const SizedBox(height: 6),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: LumaMotion.duration(context, LumaMotion.ui),
                    switchInCurve: LumaMotion.enterCurve,
                    switchOutCurve: LumaMotion.exitCurve,
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: animation.drive(
                          Tween<Offset>(
                            begin: const Offset(0, .025),
                            end: Offset.zero,
                          ),
                        ),
                        child: child,
                      ),
                    ),
                    child: upcoming.isEmpty
                        ? Center(
                            key: const ValueKey('queue-empty'),
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.queue_music_rounded,
                                    size: 34,
                                    color: LumaColors.muted,
                                  ),
                                  const SizedBox(height: 10),
                                  const Text('Nothing is queued yet.'),
                                  const SizedBox(height: 4),
                                  Text(
                                    _current?.isLocal == true
                                        ? 'Add music from this device to keep offline playback going.'
                                        : 'Add songs here, or Luma will find a related track when this one ends.',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: LumaColors.muted,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : ReorderableListView.builder(
                            key: const ValueKey('queue-list'),
                            itemCount: upcoming.length,
                            onReorderItem: (oldIndex, newIndex) {
                              _reorder(oldIndex, newIndex);
                            },
                            itemBuilder: (context, index) {
                              final track = upcoming[index];
                              final queueIndex = upcomingStart + index;
                              return _UpcomingTrackTile(
                                key: ValueKey('queue-${track.id}'),
                                track: track,
                                position: index + 1,
                                onPlay: () => _play(track),
                                onRemove: () => _remove(queueIndex),
                                dragHandle: ReorderableDragStartListener(
                                  index: index,
                                  child: const Icon(
                                    Icons.drag_indicator_rounded,
                                    color: LumaColors.muted,
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ),
                if (earlier.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const _QueueSectionLabel(label: 'PLAYED EARLIER'),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 68,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: earlier.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 10),
                      itemBuilder: (context, index) {
                        final track = earlier[index];
                        return SizedBox(
                          width: 190,
                          child: InkWell(
                            onTap: () => _play(track),
                            borderRadius: BorderRadius.circular(6),
                            child: Row(
                              children: [
                                TrackCover(track: track, size: 42, radius: 4),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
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
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _QueueSectionLabel extends StatelessWidget {
  const _QueueSectionLabel({required this.label, this.detail});

  final String label;
  final String? detail;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Text(
        label,
        style: const TextStyle(
          color: LumaColors.muted,
          fontSize: 10,
          fontWeight: FontWeight.w800,
          letterSpacing: 1,
        ),
      ),
      if (detail != null) ...[
        const SizedBox(width: 8),
        Text(
          detail!,
          style: const TextStyle(color: LumaColors.muted, fontSize: 11),
        ),
      ],
    ],
  );
}

class _CurrentTrackTile extends StatelessWidget {
  const _CurrentTrackTile({required this.track});

  final Track track;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: LumaColors.surfaceRaised,
      border: Border.all(
        color: LumaTokens.of(context).playbackAccent.withValues(alpha: .28),
      ),
      borderRadius: BorderRadius.circular(LumaRadii.card),
    ),
    child: Row(
      children: [
        TrackCover(track: track, size: 50, radius: LumaRadii.control),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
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
        Icon(
          Icons.graphic_eq_rounded,
          color: LumaTokens.of(context).playbackAccent,
          semanticLabel: 'Playing now',
        ),
      ],
    ),
  );
}

class _UpcomingTrackTile extends StatelessWidget {
  const _UpcomingTrackTile({
    super.key,
    required this.track,
    required this.position,
    required this.onPlay,
    required this.onRemove,
    required this.dragHandle,
  });

  final Track track;
  final int position;
  final VoidCallback onPlay;
  final VoidCallback onRemove;
  final Widget dragHandle;

  @override
  Widget build(BuildContext context) => Material(
    color: LumaColors.surfaceRaised,
    borderRadius: BorderRadius.circular(LumaRadii.card),
    child: InkWell(
      onTap: onPlay,
      borderRadius: BorderRadius.circular(LumaRadii.card),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 8),
        child: SizedBox(
          height: 56,
          child: Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: const BoxDecoration(
                  color: LumaColors.surface,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(
                  '$position',
                  style: Theme.of(context).textTheme.labelSmall
                      ?.copyWith(fontFeatures: LumaTypography.tabularFigures),
                ),
              ),
              const SizedBox(width: 9),
              TrackCover(track: track, size: 46, radius: LumaRadii.control),
              const SizedBox(width: 10),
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
              IconButton(
                tooltip: 'Remove from upcoming',
                onPressed: onRemove,
                icon: const Icon(Icons.close_rounded, size: 18),
                color: LumaColors.muted,
              ),
              dragHandle,
            ],
          ),
        ),
      ),
    ),
  );
}
