# luma_music_mobile

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

## Spotify playlist import

Set the Luma Spotify app's public Client ID at build time so testers only need
to authorize their own Spotify account:

```powershell
flutter build apk --release --dart-define=SPOTIFY_CLIENT_ID=your_client_id
```

Do not put a Spotify Client Secret in the APK. Register this loopback redirect
URI in the Spotify Developer Dashboard: `http://127.0.0.1/callback`. In Spotify
Development Mode, the app owner needs Premium and each tester must be on the
app's allowed-user list. Spotify limits playlist-item access to playlists the
authorized account owns or collaborates on.
