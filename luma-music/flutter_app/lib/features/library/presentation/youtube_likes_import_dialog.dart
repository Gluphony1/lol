import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../../../core/models/track.dart';
import '../../account/data/account_repository.dart';
import '../data/youtube_likes_import_repository.dart';

class YouTubeLikesImportDialog extends StatefulWidget {
  const YouTubeLikesImportDialog({
    super.key,
    required this.accountRepository,
    required this.client,
    required this.linkedGoogleEmail,
    required this.alreadyLikedIds,
    required this.knownTracks,
    required this.onImport,
  });

  final AccountRepository accountRepository;
  final http.Client client;
  final String? linkedGoogleEmail;
  final Set<String> alreadyLikedIds;
  final List<Track> knownTracks;
  final Future<void> Function(List<Track> tracks) onImport;

  @override
  State<YouTubeLikesImportDialog> createState() =>
      _YouTubeLikesImportDialogState();
}

class _YouTubeLikesImportDialogState extends State<YouTubeLikesImportDialog> {
  YoutubeLikesImportPreview? _preview;
  Completer<void>? _abortCompleter;
  String? _error;
  String _authorizedEmail = '';
  int _readCount = 0;
  int? _totalCount;
  bool _loading = true;
  bool _saving = false;
  bool _cancelled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadPreview());
  }

  @override
  void dispose() {
    _cancelled = true;
    final abort = _abortCompleter;
    if (abort != null && !abort.isCompleted) abort.complete();
    super.dispose();
  }

  Future<void> _loadPreview() async {
    _abortCompleter = Completer<void>();
    setState(() {
      _loading = true;
      _saving = false;
      _error = null;
      _preview = null;
      _readCount = 0;
      _totalCount = null;
      _cancelled = false;
    });
    try {
      final authorization = await widget.accountRepository
          .authorizeYouTubeReadAccess(expectedEmail: widget.linkedGoogleEmail);
      if (!mounted || _cancelled) return;
      _authorizedEmail = authorization.email;

      final preview = await YoutubeLikesImportRepository(widget.client).preview(
        accessToken: authorization.accessToken,
        alreadyLikedIds: widget.alreadyLikedIds,
        knownTracks: widget.knownTracks,
        abortTrigger: _abortCompleter!.future,
        isCancelled: () => _cancelled,
        onProgress: (readCount, totalCount) {
          if (!mounted || _cancelled) return;
          setState(() {
            _readCount = readCount;
            _totalCount = totalCount;
          });
        },
      );
      if (!mounted || _cancelled) return;
      setState(() {
        _preview = preview;
        _readCount = preview.readCount;
        _totalCount = preview.totalCount;
        _loading = false;
      });
    } catch (cause) {
      if (!mounted || _cancelled) return;
      setState(() {
        _loading = false;
        _error = _errorText(cause);
      });
    }
  }

  String _errorText(Object cause) {
    if (cause is YoutubeLikesImportException) return cause.message;
    if (cause is YoutubeLikesImportCancelled) return 'Import canceled.';
    final text = cause.toString();
    if (text.toLowerCase().contains('cancel')) {
      return 'Google authorization was canceled. Retry when you are ready.';
    }
    return 'YouTube likes could not be loaded. Check Google access and your connection, then retry.';
  }

  Future<void> _importNewTracks() async {
    final tracks = _preview?.newTracks ?? const <Track>[];
    if (tracks.isEmpty || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onImport(tracks);
      if (!mounted) return;
      unawaited(HapticFeedback.selectionClick());
      Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'The new favorites could not be saved on this device. Retry.';
      });
    }
  }

  void _cancel() {
    _cancelled = true;
    final abort = _abortCompleter;
    if (abort != null && !abort.isCompleted) abort.complete();
    Navigator.of(context).pop(false);
  }

  Widget _countLine(String label, int count) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        Text('$count', style: const TextStyle(fontWeight: FontWeight.w800)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    final progressText = _totalCount == null
        ? '$_readCount liked videos read'
        : '$_readCount of $_totalCount liked videos read';
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: const Text('Import YouTube Music likes'),
        content: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 480,
            maxHeight: MediaQuery.sizeOf(context).height * .62,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Luma will read the liked videos from the Google account you choose, match music tracks, and add only new songs to Favorites. Your existing likes stay in place.',
                ),
                if (_authorizedEmail.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Google account: $_authorizedEmail',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
                const SizedBox(height: 16),
                if (_loading) ...[
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(8),
                      child: CircularProgressIndicator(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Center(child: Text(progressText)),
                  const SizedBox(height: 4),
                  const Center(
                    child: Text(
                      'You approve read access before Luma scans anything.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
                if (preview != null) ...[
                  _countLine('Liked videos read', preview.readCount),
                  _countLine(
                    'Music tracks recognized',
                    preview.recognizedCount,
                  ),
                  _countLine('New favorites to add', preview.newTracks.length),
                  _countLine(
                    'Already liked or repeated',
                    preview.duplicateCount,
                  ),
                  _countLine('Non-music videos skipped', preview.skippedCount),
                  _countLine(
                    'Unavailable items reported by YouTube',
                    preview.unavailableCount,
                  ),
                  if (preview.unprocessedCount > 0) ...[
                    const SizedBox(height: 10),
                    Text(
                      'YouTube reported ${preview.totalCount} liked videos, but Luma could read only ${preview.readCount}. The remaining ${preview.unprocessedCount} may be unavailable or hidden. This import is partial.',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  if (preview.unavailableCount > 0) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Unavailable or removed likes may not be included in YouTube’s API response.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ],
                if (_error case final error?) ...[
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
            onPressed: _saving ? null : _cancel,
            child: Text(_loading ? 'Cancel' : 'Close'),
          ),
          if (_error != null && !_loading)
            TextButton(onPressed: _loadPreview, child: const Text('Retry')),
          if (preview != null && preview.newTracks.isNotEmpty)
            FilledButton.icon(
              onPressed: _saving ? null : _importNewTracks,
              icon: _saving
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.favorite_rounded),
              label: Text(
                _saving
                    ? 'Saving…'
                    : 'Add ${preview.newTracks.length} to Favorites',
              ),
            ),
        ],
      ),
    );
  }
}
