# Arquitectura de Luma

## Decisión

Luma usará una arquitectura **modular por funcionalidad, con capas ligeras**.

No se adopta una arquitectura Cebolla completa todavía. El producto tiene una web, una app Flutter y un backend local que aún están evolucionando; introducir interfaces para cada clase ocultaría la lógica sin resolver un problema real. Las capas se crearán cuando protejan una frontera concreta: reproducción, almacenamiento, catálogo, perfil u offline.

## Regla de dependencias

```text
Vista / componentes
        ↓
Controlador, hook o estado de funcionalidad
        ↓
Repositorio / cliente de datos
        ↓
API local, almacenamiento del dispositivo o Cache API
```

Una vista no consulta `fetch`, `SharedPreferences`, Cache Storage, archivos ni yt-dlp directamente. Los modelos no dependen de widgets ni de React.

## Web

```text
app/
  page.tsx                         composición de la pantalla
features/music/
  domain/                          Track, Playlist, Profile y contratos
  data/                            clientes HTTP, perfiles y catálogo inicial
  offline/                         descargas, índice y reproducción cacheada
  lib/                             formato y utilidades puras
  components/                      piezas de interfaz reutilizables
  hooks/                           estado de perfil, player y descubrimiento
```

La web conserva un perfil sincronizado con el backend cuando existe conexión. También guarda un perfil local y un índice de descargas. Las respuestas de audio descargadas se guardan en Cache Storage; el índice solo conserva metadatos y estado de cada descarga.

Las identidades se administran en PostgreSQL con `listening_profiles` y se consultan mediante `features/music/data/listener-profiles.ts`. Cada instalación del navegador conserva un UUID local que delimita su selector y su biblioteca; `registration_ip` se guarda solo como metadato de origen y no se usa para compartir perfiles entre equipos. `luma_profiles` conserva la biblioteca de cada identidad por UUID, y las rutas verifican que el UUID pertenezca a la instalación antes de leerlo o modificarlo. El límite es de siete perfiles por instalación, con excepción para una cuenta de Google verificada.

## Flutter

```text
lib/
  core/
    theme/                         tokens, tema y motion
    models/                        Track y Playlist
  features/
    catalog/                       búsqueda y descubrimiento
    player/                        sesión de audio y cola
    library/                       favoritos, recientes y playlists
    offline/                       archivos descargados e índice local
  main.dart                        arranque y composición temporal
```

Los archivos de audio offline se almacenan en el directorio privado de la aplicación. La biblioteca guarda sus metadatos de forma local para seguir disponible sin red.

## Flujo offline

```text
Lista o favorito → solicitud de descarga → archivo/respuesta de audio
                                      ↓
                     índice local (Track + estado + fecha)
                                      ↓
      reproductor: archivo local/cache si no hay red; stream si la hay
```

El estado offline debe ser explícito: conectado, sin conexión con descargas disponibles, o sin conexión sin ese contenido. Nunca se presentará una canción como descargada hasta que el audio y el índice se hayan guardado.

## Diseño compartido

Ambas superficies usan la misma intención: base oscura cálida, acento lima eléctrico, tipografía compacta, carátulas grandes, controles claros, biblioteca como destino permanente y una barra de reproducción siempre visible. Las animaciones aclaran cambios de estado; no bloquean ni sustituyen controles.

## Límites de esta primera migración

- No se rompe la API actual (`/search`, `/recommend`, `/stream`, `/profile`).
- No se eliminan los datos existentes de perfiles ni playlists.
- Una descarga requiere conexión la primera vez y espacio en el dispositivo.
- El navegador puede eliminar Cache Storage si el sistema necesita espacio; Luma mostrará el estado real de la caché en vez de prometer persistencia absoluta.
