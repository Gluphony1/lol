import 'package:flutter/foundation.dart';

import '../../../core/models/track.dart';

@immutable
class ListeningRoomParticipant {
  const ListeningRoomParticipant({
    required this.id,
    required this.name,
    required this.isHost,
    required this.lastSeenMs,
  });

  final String id;
  final String name;
  final bool isHost;
  final int lastSeenMs;

  factory ListeningRoomParticipant.fromJson(Map<String, dynamic> json) =>
      ListeningRoomParticipant(
        id: '${json['id'] ?? ''}',
        name: '${json['name'] ?? 'Listener'}',
        isHost: json['isHost'] == true,
        lastSeenMs: json['lastSeen'] is num
            ? (json['lastSeen'] as num).toInt()
            : int.tryParse('${json['lastSeen']}') ?? 0,
      );
}

enum ListeningRoomRequestStatus { pending, queued, played, rejected }

enum ListeningRoomRequestAction {
  playNow('play_now'),
  playNext('play_next'),
  reject('reject');

  const ListeningRoomRequestAction(this.wireValue);

  final String wireValue;
}

@immutable
class ListeningRoomTrackRequest {
  const ListeningRoomTrackRequest({
    required this.id,
    required this.track,
    required this.requesterId,
    required this.requesterName,
    required this.status,
    required this.createdAtMs,
  });

  final String id;
  final Track track;
  final String requesterId;
  final String requesterName;
  final ListeningRoomRequestStatus status;
  final int createdAtMs;

  bool get isPending => status == ListeningRoomRequestStatus.pending;

  factory ListeningRoomTrackRequest.fromJson(Map<String, dynamic> json) {
    final rawStatus = '${json['status'] ?? 'pending'}';
    return ListeningRoomTrackRequest(
      id: '${json['id'] ?? ''}',
      track: Track.fromJson(Map<String, dynamic>.from(json['track'] as Map)),
      requesterId: '${json['requesterId'] ?? ''}',
      requesterName: '${json['requesterName'] ?? 'Listener'}',
      status: ListeningRoomRequestStatus.values.firstWhere(
        (value) => value.name == rawStatus,
        orElse: () => ListeningRoomRequestStatus.pending,
      ),
      createdAtMs: json['createdAt'] is num
          ? (json['createdAt'] as num).toInt()
          : int.tryParse('${json['createdAt']}') ?? 0,
    );
  }
}

@immutable
class ListeningRoomSnapshot {
  const ListeningRoomSnapshot({
    required this.code,
    required this.track,
    required this.trackId,
    required this.positionMs,
    required this.isPlaying,
    required this.updatedAtMs,
    required this.expiresAtMs,
    this.participants = const [],
    this.requests = const [],
  });

  final String code;
  final Track track;
  final String trackId;
  final int positionMs;
  final bool isPlaying;
  final int updatedAtMs;
  final int expiresAtMs;
  final List<ListeningRoomParticipant> participants;
  final List<ListeningRoomTrackRequest> requests;

  factory ListeningRoomSnapshot.fromJson(Map<String, dynamic> json) {
    final track = Track.fromJson(
      Map<String, dynamic>.from(json['track'] as Map),
    );
    final trackId = '${json['trackId'] ?? track.id}';
    if (track.id != trackId || track.isLocal) {
      throw const FormatException('This room contains an unsupported track.');
    }
    return ListeningRoomSnapshot(
      code: '${json['code'] ?? ''}',
      track: track,
      trackId: trackId,
      positionMs: _integer(json['positionMs']),
      isPlaying: json['isPlaying'] == true,
      updatedAtMs: _integer(json['updatedAt']),
      expiresAtMs: _integer(json['expiresAt']),
      participants: json['participants'] is List
          ? (json['participants'] as List)
                .whereType<Map>()
                .map(
                  (participant) => ListeningRoomParticipant.fromJson(
                    Map<String, dynamic>.from(participant),
                  ),
                )
                .toList(growable: false)
          : const [],
      requests: json['requests'] is List
          ? (json['requests'] as List)
                .whereType<Map>()
                .map(
                  (request) => ListeningRoomTrackRequest.fromJson(
                    Map<String, dynamic>.from(request),
                  ),
                )
                .toList(growable: false)
          : const [],
    );
  }

  static int _integer(Object? value) =>
      value is num ? value.toInt() : int.tryParse('$value') ?? 0;
}
