import 'dart:convert';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class AccountRepository {
  AccountRepository(this._client);

  static const _serverOrigin = String.fromEnvironment(
    'LUMA_SERVER_ORIGIN',
    defaultValue: 'https://luma.tail7625a9.ts.net',
  );
  static const _googleWebClientId = String.fromEnvironment(
    'LUMA_GOOGLE_WEB_CLIENT_ID',
    defaultValue: '267419278555-2pvjs9droi1fr67ffmltkhdu4jdt8964.apps.googleusercontent.com',
  );
  static const _deviceKey = 'luma-device-id';
  static const _sessionKey = 'luma-google-session';
  static const _profileKey = 'luma-active-cloud-profile';
  static const _profileOwnerPrefix = 'luma-profile-owner-';
  static const _emailKey = 'luma-google-email';
  static const _nameKey = 'luma-google-name';
  static const _avatarKey = 'luma-google-avatar';

  final http.Client _client;
  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage();
  final GoogleSignIn _google = GoogleSignIn.instance;
  Future<void>? _googleInitialization;
  int _appVersionCode = 145;
  void Function(Map<String, dynamic> policy)? onUpgradeRequired;

  void setAppVersionCode(int versionCode) {
    if (versionCode > 0) _appVersionCode = versionCode;
  }

  String get serverOrigin => _serverOrigin.replaceFirst(RegExp(r'/+$'), '');
  String? _activeProfileId;

  Future<String> deviceId() async {
    final preferences = await SharedPreferences.getInstance();
    final saved = preferences.getString(_deviceKey);
    if (saved != null && saved.isNotEmpty) return saved;
    final bytes = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((value) => value.toRadixString(16).padLeft(2, '0'))
        .join();
    final value =
        '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
    await preferences.setString(_deviceKey, value);
    return value;
  }

  Future<String?> activeProfileId() async {
    _activeProfileId ??= (await SharedPreferences.getInstance()).getString(
      _profileKey,
    );
    return _activeProfileId;
  }

  Future<void> setActiveProfileId(
    String profileId, {
    String? ownerEmail,
  }) async {
    _activeProfileId = profileId;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_profileKey, profileId);
    if (ownerEmail != null && ownerEmail.isNotEmpty) {
      await preferences.setString(
        '$_profileOwnerPrefix$profileId',
        ownerEmail.toLowerCase(),
      );
    }
  }

  Future<String?> profileOwnerEmail(String profileId) async {
    final value = (await SharedPreferences.getInstance()).getString(
      '$_profileOwnerPrefix$profileId',
    );
    return value?.isNotEmpty == true ? value : null;
  }

  Future<GoogleAccountSession> signIn() async {
    if (_googleWebClientId.isEmpty) {
      throw const AccountRepositoryException(
        'Google sign-in needs the Luma web OAuth client ID.',
      );
    }
    _googleInitialization ??= _google.initialize(
      serverClientId: _googleWebClientId,
    );
    await _googleInitialization;

    // Clear Credential Manager's remembered account before opening the
    // account picker. This lets a listener switch Google accounts without
    // accidentally reusing the previous Android credential.
    try {
      await _google.signOut();
    } catch (_) {
      // Continue to the picker; the user can still select the intended account.
    }

    late final GoogleSignInAccount account;
    try {
      account = await _google.authenticate();
    } on GoogleSignInException catch (error) {
      throw AccountRepositoryException(
        _googleSignInFailure(error, 'account selection'),
      );
    }

    late final GoogleSignInClientAuthorization authorization;
    try {
      authorization = await account.authorizationClient.authorizeScopes(const [
        'openid',
        'email',
        'profile',
      ]);
    } on GoogleSignInException catch (error) {
      throw AccountRepositoryException(
        _googleSignInFailure(error, 'account authorization'),
      );
    }
    final payload = await _request(
      'POST',
      '/api/auth/google',
      body: {'accessToken': authorization.accessToken},
      authEndpoint: true,
    );
    final user = Map<String, dynamic>.from(payload['user'] as Map? ?? const {});
    final profileId = '${payload['profileId'] ?? ''}'.trim();
    final session = GoogleAccountSession(
      email: '${user['email'] ?? account.email}',
      name: '${user['name'] ?? account.displayName ?? account.email}',
      avatarUrl: '${user['picture'] ?? account.photoUrl ?? ''}',
      profileId: profileId.isEmpty ? null : profileId,
      accessToken: authorization.accessToken,
    );
    await _storeGoogleIdentity(session);
    return session;
  }

  /// Requests YouTube read access only after the listener starts a likes import.
  /// The short-lived access token is returned to the caller and is never saved.
  Future<({String email, String accessToken})> authorizeYouTubeReadAccess({
    String? expectedEmail,
  }) async {
    if (_googleWebClientId.isEmpty) {
      throw const AccountRepositoryException(
        'Google sign-in needs the Luma web OAuth client ID.',
      );
    }
    _googleInitialization ??= _google.initialize(
      serverClientId: _googleWebClientId,
    );
    await _googleInitialization;

    final account = await _google.authenticate();
    final authorizedEmail = account.email.trim();
    if (expectedEmail != null &&
        expectedEmail.trim().isNotEmpty &&
        authorizedEmail.toLowerCase() != expectedEmail.trim().toLowerCase()) {
      throw const AccountRepositoryException(
        'The selected Google account is different from the Google account connected to this Luma profile.',
      );
    }

    final authorization = await account.authorizationClient.authorizeScopes(
      const ['https://www.googleapis.com/auth/youtube.readonly'],
    );
    return (email: authorizedEmail, accessToken: authorization.accessToken);
  }

  Future<GoogleAccountSession?> restoreSession() async {
    try {
      final payload = await _request('GET', '/google-session');
      if (payload['authenticated'] != true) return null;
      final email = '${payload['email'] ?? ''}'.trim();
      final profileId = '${payload['profileId'] ?? ''}'.trim();
      final saved = await _readGoogleIdentity();
      return GoogleAccountSession(
        email: email,
        name: saved.name.isNotEmpty
            ? saved.name
            : (email.isEmpty ? 'Google account' : email),
        avatarUrl: saved.avatarUrl,
        profileId: profileId.isEmpty ? null : profileId,
      );
    } catch (_) {
      return null;
    }
  }

  Future<List<ListenerProfile>> listenerProfiles() async {
    final payload = await _request('GET', '/profiles');
    return (payload['profiles'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map(
          (item) => ListenerProfile.fromJson(Map<String, dynamic>.from(item)),
        )
        .toList(growable: false);
  }

  Future<void> saveListenerProfile({
    required String id,
    required String name,
    required String avatarUrl,
    String? profileAccent,
    String? googleAccessToken,
    bool joinGoogleGroup = false,
  }) async {
    final tokenFields = googleAccessToken == null
        ? null
        : {'googleAccessToken': googleAccessToken};
    final accentFields = profileAccent == null
        ? const <String, String>{}
        : {'profileAccent': profileAccent};
    await _request(
      'POST',
      '/profiles',
      body: {
        'id': id,
        'displayName': name,
        'avatarId': avatarUrl,
        ...accentFields,
        ...?tokenFields,
        if (joinGoogleGroup) 'joinGoogleGroup': true,
      },
    );
  }

  Future<Map<String, dynamic>> loadProfileData(String profileId) async {
    final payload = await _request(
      'GET',
      '/profile',
      query: {'profile': profileId},
    );
    return Map<String, dynamic>.from(payload['profile'] as Map? ?? const {});
  }

  Future<void> saveProfileData(
    String profileId,
    Map<String, dynamic> profile,
  ) async {
    await _request(
      'POST',
      '/profile',
      query: {'profile': profileId},
      body: profile,
    );
  }

  Future<List<Map<String, dynamic>>> publicPlaylists() async {
    final payload = await _request('GET', '/public-playlists');
    return (payload['playlists'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList(growable: false);
  }

  Future<Map<String, dynamic>> systemStatus() async {
    final payload = await _request('GET', '/system/status');
    return Map<String, dynamic>.from(
      payload['maintenance'] as Map? ?? const {},
    );
  }

  Future<Map<String, dynamic>> publicPlaylist(String playlistId) async {
    final payload = await _request(
      'GET',
      '/public-playlists',
      query: {'id': playlistId},
    );
    return Map<String, dynamic>.from(payload['playlist'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> publicListenerProfile(String profileId) async {
    final payload = await _request(
      'GET',
      '/public-profiles',
      query: {'id': profileId},
    );
    return Map<String, dynamic>.from(payload['profile'] as Map? ?? const {});
  }

  Future<void> publishPlaylist({
    required String profileId,
    required Map<String, dynamic> playlist,
    bool publish = true,
  }) async {
    await _request(
      'POST',
      '/public-playlists',
      query: {'profile': profileId},
      body: {
        'action': publish ? 'publish' : 'unpublish',
        'playlist': playlist,
        'playlistId': playlist['id'],
      },
    );
  }

  Future<void> submitReport({
    required String profileId,
    required String category,
    required String title,
    required String description,
    String pagePath = '/',
    String screenshot = '',
  }) async {
    await _request(
      'POST',
      '/reports',
      body: {
        'profileId': profileId,
        'category': category,
        'title': title,
        'description': description,
        'pagePath': pagePath,
        if (screenshot.isNotEmpty) 'screenshot': screenshot,
      },
    );
  }

  Future<void> signOut() async {
    try {
      await _request('DELETE', '/api/auth/google', authEndpoint: true);
    } catch (_) {
      // Clear local credentials even if the server is unreachable.
    }
    if (_googleInitialization != null) {
      await _googleInitialization;
      try {
        await _google.signOut();
      } catch (_) {}
    }
    await _secureStorage.delete(key: _sessionKey);
    await _secureStorage.delete(key: _emailKey);
    await _secureStorage.delete(key: _nameKey);
    await _secureStorage.delete(key: _avatarKey);
    _activeProfileId = null;
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove(_profileKey);
  }

  Future<Map<String, dynamic>> listeningRoomRequest({
    required String method,
    required String path,
    Map<String, dynamic>? body,
    Map<String, String> headers = const {},
  }) {
    final isCreate = path == '/listen-together/sessions' && method == 'POST';
    final isRoom = RegExp(r'^/listen-together/sessions/[A-Za-z0-9_-]{16,64}$')
        .hasMatch(path);
    final isState = RegExp(
      r'^/listen-together/sessions/[A-Za-z0-9_-]{16,64}/state$',
    ).hasMatch(path);
    final isParticipants = RegExp(
      r'^/listen-together/sessions/[A-Za-z0-9_-]{16,64}/participants$',
    ).hasMatch(path);
    final isTrackRequests = RegExp(
      r'^/listen-together/sessions/[A-Za-z0-9_-]{16,64}/requests$',
    ).hasMatch(path);
    final isTrackRequestAction = RegExp(
      r'^/listen-together/sessions/[A-Za-z0-9_-]{16,64}/requests/[0-9a-fA-F-]{36}$',
    ).hasMatch(path);
    final allowed =
        isCreate ||
        isRoom && (method == 'GET' || method == 'DELETE') ||
        isState && method == 'POST' ||
        isParticipants && method == 'POST' ||
        isTrackRequests && method == 'POST' ||
        isTrackRequestAction && method == 'POST';
    if (!allowed) {
      throw ArgumentError.value(
        path,
        'path',
        'Invalid listening room endpoint.',
      );
    }
    return _request(method, path, body: body, extraHeaders: headers);
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, String> query = const {},
    Map<String, dynamic>? body,
    bool authEndpoint = false,
    Map<String, String> extraHeaders = const {},
  }) async {
    final base = authEndpoint
        ? '$serverOrigin/api/auth/google'
        : '$serverOrigin/api/luma$path';
    final uri = Uri.parse(base)
        .replace(queryParameters: query.isEmpty ? null : query);
    final headers = <String, String>{
      'Accept': 'application/json',
      'X-Luma-Device-ID': await deviceId(),
      'X-Luma-Platform': 'android',
      'X-Luma-App-Version-Code': '$_appVersionCode',
      if (body != null) 'Content-Type': 'application/json',
      ...extraHeaders,
    };
    final session = await _secureStorage.read(key: _sessionKey);
    if (session != null && session.isNotEmpty) {
      headers['Cookie'] = 'luma-session=$session';
    }

    late final http.Response response;
    switch (method) {
      case 'GET':
        response = await _client
            .get(uri, headers: headers)
            .timeout(const Duration(seconds: 12));
      case 'POST':
        response = await _client
            .post(
              uri,
              headers: headers,
              body: body == null ? null : jsonEncode(body),
            )
            .timeout(const Duration(seconds: 12));
      case 'DELETE':
        response = await _client
            .delete(uri, headers: headers)
            .timeout(const Duration(seconds: 12));
      default:
        throw ArgumentError.value(method, 'method', 'Unsupported HTTP method');
    }
    await _storeSessionCookie(response.headers['set-cookie']);
    Map<String, dynamic> payload;
    try {
      payload = Map<String, dynamic>.from(
        jsonDecode(utf8.decode(response.bodyBytes)) as Map,
      );
    } catch (_) {
      payload = const {};
    }
    if (response.statusCode == 426 || payload['code'] == 'upgrade_required') {
      onUpgradeRequired?.call(payload);
      throw AccountRepositoryException(
        '${payload['error'] ?? 'Update required to use online features.'}',
        statusCode: 426,
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AccountRepositoryException(
        '${payload['error'] ?? 'Luma could not sync this account.'}',
        statusCode: response.statusCode,
      );
    }
    return payload;
  }

  Future<void> _storeSessionCookie(String? value) async {
    if (value == null) return;
    final match = RegExp(r'(?:^|[,;\s])luma-session=([A-Za-z0-9_-]{40,64})')
        .firstMatch(value);
    if (match != null) {
      await _secureStorage.write(key: _sessionKey, value: match.group(1));
    }
  }

  Future<void> _storeGoogleIdentity(GoogleAccountSession session) async {
    await _secureStorage.write(key: _emailKey, value: session.email);
    await _secureStorage.write(key: _nameKey, value: session.name);
    await _secureStorage.write(key: _avatarKey, value: session.avatarUrl);
  }

  Future<GoogleAccountSession> _readGoogleIdentity() async =>
      GoogleAccountSession(
        email: await _secureStorage.read(key: _emailKey) ?? '',
        name: await _secureStorage.read(key: _nameKey) ?? '',
        avatarUrl: await _secureStorage.read(key: _avatarKey) ?? '',
      );

  String _googleSignInFailure(GoogleSignInException error, String step) {
    return switch (error.code) {
      GoogleSignInExceptionCode.canceled =>
        'Google canceled $step or Android rejected the credential. Check the Android OAuth client package name and signing SHA-1 in Google Cloud, then try again.',
      GoogleSignInExceptionCode.clientConfigurationError => 'Google sign-in is misconfigured for Android. Check the OAuth client, package name, and signing SHA-1 in Google Cloud.',
      GoogleSignInExceptionCode.providerConfigurationError =>
        'Google Play services could not complete $step. Update Google Play services and try again.',
      GoogleSignInExceptionCode.userMismatch =>
        'Android returned a different Google account during $step. Choose the same account throughout the sign-in flow.',
      GoogleSignInExceptionCode.uiUnavailable => 'Android could not open the Google account picker. Close other sign-in windows and try again.',
      GoogleSignInExceptionCode.interrupted =>
        'Google sign-in was interrupted during $step. Try again.',
      GoogleSignInExceptionCode.unknownError =>
        'Google sign-in failed during $step (unknown Google credential error).',
    };
  }
}

class GoogleAccountSession {
  const GoogleAccountSession({
    required this.email,
    required this.name,
    required this.avatarUrl,
    this.profileId,
    this.accessToken = '',
  });

  final String email;
  final String name;
  final String avatarUrl;
  final String? profileId;
  final String accessToken;
}

class ListenerProfile {
  const ListenerProfile({
    required this.id,
    required this.name,
    required this.avatarUrl,
    required this.createdAt,
    this.familySynced = false,
    this.profileAccent = '#606B78',
  });

  final String id;
  final String name;
  final String avatarUrl;
  final int createdAt;
  final bool familySynced;
  final String profileAccent;

  factory ListenerProfile.fromJson(Map<String, dynamic> json) =>
      ListenerProfile(
        id: '${json['id'] ?? ''}',
        name: '${json['name'] ?? 'Luma listener'}',
        avatarUrl: '${json['avatarDataUrl'] ?? ''}',
        createdAt: (json['createdAt'] as num?)?.toInt() ?? 0,
        familySynced: json['familySynced'] == true,
        profileAccent: '${json['profileAccent'] ?? '#606B78'}',
      );
}

class AccountRepositoryException implements Exception {
  const AccountRepositoryException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}
