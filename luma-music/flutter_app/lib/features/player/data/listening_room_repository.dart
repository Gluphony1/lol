import 'dart:convert';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../core/models/track.dart';
import '../../account/data/account_repository.dart';
import '../domain/listening_room.dart';

typedef ListeningRoomInvite = ({
  String code,
  String link,
  int expiresAtMs,
  ListeningRoomSnapshot snapshot,
});

class ListeningRoomRepository {
  ListeningRoomRepository(this._account);

  static const _hostSecretPrefix = 'luma-listen-room-host-';
  static const _participantIdKey = 'luma-listen-room-participant-id';
  static const _secureStorage = FlutterSecureStorage();

  final AccountRepository _account;

  Future<ListeningRoomInvite> create({
    required Track track,
    required int positionMs,
    required bool isPlaying,
    required int durationMinutes,
    required String displayName,
  }) async {
    if (track.isLocal) {
      throw ArgumentError('Listening rooms can only share online Luma tracks.');
    }
    final response = await _account.listeningRoomRequest(
      method: 'POST',
      path: '/listen-together/sessions',
      body: {
        'track': _shareableTrack(track),
        'positionMs': positionMs,
        'isPlaying': isPlaying,
        'durationMinutes': _validDuration(durationMinutes),
        'participantId': await _participantId(),
        'displayName': _cleanDisplayName(displayName),
      },
    );
    final code = '${response['code'] ?? ''}';
    final hostToken = '${response['hostToken'] ?? ''}';
    if (!RegExp(r'^[A-Za-z0-9_-]{16,64}$').hasMatch(code) ||
        hostToken.length < 40) {
      throw const FormatException(
        'The listening room service returned an invalid invite.',
      );
    }
    await _secureStorage.write(
      key: '$_hostSecretPrefix$code',
      value: hostToken,
    );
    final snapshot = ListeningRoomSnapshot.fromJson(response);
    return (
      code: code,
      link: inviteLink(code),
      expiresAtMs: snapshot.expiresAtMs,
      snapshot: snapshot,
    );
  }

  Future<ListeningRoomSnapshot> read(String code) async {
    final response = await _account.listeningRoomRequest(
      method: 'GET',
      path: '/listen-together/sessions/$code',
    );
    return ListeningRoomSnapshot.fromJson(response);
  }

  Future<ListeningRoomSnapshot> join({
    required String code,
    required String displayName,
  }) async =>
      _updateParticipant(code: code, displayName: displayName, leave: false);

  Future<ListeningRoomSnapshot> touch({
    required String code,
    required String displayName,
  }) async =>
      _updateParticipant(code: code, displayName: displayName, leave: false);

  Future<void> leave({required String code}) async {
    await _updateParticipant(code: code, displayName: 'Listener', leave: true);
  }

  Future<ListeningRoomSnapshot> _updateParticipant({
    required String code,
    required String displayName,
    required bool leave,
  }) async {
    final response = await _account.listeningRoomRequest(
      method: 'POST',
      path: '/listen-together/sessions/$code/participants',
      body: {
        'participantId': await _participantId(),
        'displayName': _cleanDisplayName(displayName),
        'leave': leave,
      },
    );
    return ListeningRoomSnapshot.fromJson(response);
  }

  Future<ListeningRoomSnapshot> syncHost({
    required String code,
    required Track track,
    required int positionMs,
    required bool isPlaying,
  }) async {
    final hostToken = await _secureStorage.read(key: '$_hostSecretPrefix$code');
    if (hostToken == null || hostToken.isEmpty) {
      throw StateError('This device no longer has the host key for this room.');
    }
    final response = await _account.listeningRoomRequest(
      method: 'POST',
      path: '/listen-together/sessions/$code/state',
      headers: {'X-Luma-Room-Host': hostToken},
      body: {
        'track': _shareableTrack(track),
        'positionMs': positionMs,
        'isPlaying': isPlaying,
      },
    );
    return ListeningRoomSnapshot.fromJson(response);
  }

  Future<void> close(String code) async {
    final hostToken = await _secureStorage.read(key: '$_hostSecretPrefix$code');
    if (hostToken == null || hostToken.isEmpty) return;
    try {
      await _account.listeningRoomRequest(
        method: 'DELETE',
        path: '/listen-together/sessions/$code',
        headers: {'X-Luma-Room-Host': hostToken},
      );
    } finally {
      await _secureStorage.delete(key: '$_hostSecretPrefix$code');
    }
  }

  Future<void> forgetHostCapability(String code) =>
      _secureStorage.delete(key: '$_hostSecretPrefix$code');

  Future<String> _participantId() async {
    final saved = await _secureStorage.read(key: _participantIdKey);
    if (saved != null && RegExp(r'^[A-Za-z0-9_-]{16,64}$').hasMatch(saved)) {
      return saved;
    }
    final bytes = List<int>.generate(24, (_) => Random.secure().nextInt(256));
    final created = base64Url.encode(bytes).replaceAll('=', '');
    await _secureStorage.write(key: _participantIdKey, value: created);
    return created;
  }

  int _validDuration(int minutes) =>
      {15, 30, 60}.contains(minutes) ? minutes : 30;

  String _cleanDisplayName(String name) {
    final clean = name.replaceAll(RegExp(r'[\r\n\t]'), ' ').trim();
    return clean.isEmpty
        ? 'Luma listener'
        : clean.substring(0, min(40, clean.length));
  }

  static String inviteLink(String code) =>
      Uri(scheme: 'luma', host: 'listen', pathSegments: [code]).toString();

  Map<String, dynamic> _shareableTrack(Track track) => {
    'id': track.id,
    'title': track.title,
    'artist': track.artist,
    'album': track.album,
    'albumId': track.albumId,
    'cover': track.cover,
    'source': track.source,
    'durationSeconds': track.durationSeconds,
    'year': track.year,
    'genre': track.genre,
  };
}
