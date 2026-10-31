# Flutter app structure

The Flutter app is being migrated feature by feature so playback, offline files,
and the existing queue keep working while the UI is split into native screens.

```text
lib/
  main.dart                         Flutter bootstrap and global system UI
  app.dart                           Material app configuration
  core/
    di/providers.dart                Riverpod composition and resource lifetimes
    models/                          Shared immutable music models
    theme/                           Luma colors, typography, and motion tokens
  features/
    home/presentation/               Current adaptive app shell (migration in progress)
    catalog/data/                    API access for search, recommendations, lyrics
    library/data/                    Listener library persistence
    library/presentation/            Reusable track rows and sized artwork
    offline/application/             Offline library state and actions
    offline/data/                    Download index and file storage
    player/data/                     Native audio session and source selection
    player/presentation/             Player screen and playback controls
```

## Boundaries

- Presentation owns layout and sends user actions to feature logic.
- Catalog, library, and offline data access go through their feature data modules.
- Reusable track rows and album artwork live in the library presentation feature.
- Album art is decoded at its rendered size instead of full source dimensions.
- `AudioPlaybackService` is the only owner of `just_audio` and Android audio focus.
- Queue policy remains separate from source selection; the player service does not
  decide what plays next.
- Riverpod providers own app-scoped clients and services, so widgets do not create
  duplicate audio players or HTTP clients.

## Offline audio

Downloads are streamed to a temporary file and only indexed after the stream has
finished and the file is non-empty. Playback selects `AudioSource.file` for saved
filesystem paths and `AudioSource.uri` for Android MediaStore `content://` URIs.
This keeps downloaded audio independent of the local server and avoids treating a
plain path as a malformed network URI.

## Migration status

The home screen still contains the existing queue, library, and view orchestration.
New logic should be extracted into a feature Notifier/repository before the screen
is rewritten. The next UI pass can then replace the current Flutter layout in
responsive slices without changing the website or its backend contracts.
