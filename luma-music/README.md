# Luma Music

Reproductor de música con búsqueda en línea, favoritos, historial, listas y letras. La búsqueda y la reproducción en línea usan [yt-dlp](https://github.com/yt-dlp/yt-dlp). La versión de escritorio es una web local; la versión Android incluye el mismo servicio Python dentro de la aplicación y funciona sin mantener la PC encendida. Android también reproduce archivos de audio guardados en el teléfono.

## Ejecutar en Windows

Requisitos: Node.js 22.13 o posterior y Python 3.11.

1. En la carpeta del proyecto, ejecuta `npm ci`.
2. Ejecuta `python -m venv .venv`.
3. Ejecuta `.venv\Scripts\python.exe -m pip install -r local-backend\requirements.txt`.
4. Abre **Iniciar Luma.cmd**. El navegador se abrirá automáticamente cuando Luma esté lista. Deja la terminal abierta mientras uses Luma.

También puedes ejecutar `npm run local` y abrir `http://127.0.0.1:8787` manualmente.

El servicio de audio solo escucha en `127.0.0.1:8765`. Los favoritos y las listas se guardan en el navegador local. Desde **Favoritas** puedes descargar una playlist o tus canciones guardadas: Luma conserva el audio y el índice de descargas en ese navegador para reproducirlos cuando no haya conexión. La búsqueda y la primera descarga requieren Internet.

## Perfil de escucha

El botón de perfil permite guardar un nombre, color y foto en el dispositivo. **Your sound** se forma a partir de las reproducciones reales y muestra los artistas y canciones más escuchados. Al usar Docker, esos datos también se sincronizan con el perfil de Luma en PostgreSQL.

La conexión de Google es opcional. Para habilitarla crea un cliente OAuth web de Google y define su identificador público antes de arrancar Luma:

```powershell
$env:NEXT_PUBLIC_GOOGLE_CLIENT_ID = "tu-client-id.apps.googleusercontent.com"
npm run local
```

Con Docker, copia `docker.env.example` como `.env`, reemplaza `NEXT_PUBLIC_GOOGLE_CLIENT_ID` y vuelve a construir con `docker compose up --build`. Google exige un cliente de tipo **Web application** y que la URL exacta de Luma esté registrada como origen autorizado. Para pruebas locales registra `http://localhost:8787`. No pongas un secreto de cliente en el navegador. Consulta la [guía de Google](https://developers.google.com/identity/gsi/web/guides/get-google-api-clientid) para crear el Client ID.

## Ejecutar con Docker

Docker Desktop inicia Luma como cuatro servicios separados: **web**, **backend de música**, **PostgreSQL** y **pgAdmin** para administrar la base de datos. El backend guarda el perfil de Luma en PostgreSQL; el modo normal de escritorio y Android conserva su archivo local. El navegador se comunica con el backend a través de la web, por lo que búsqueda, portadas y audio usan una sola dirección pública: el puerto `8787`. Desde la carpeta del proyecto ejecuta:

```powershell
npm run docker:up
```

Abre `http://localhost:8787`. pgAdmin queda disponible en `http://localhost:8080`. Inicia sesión con `luma@local.dev` y contraseña `luma-local-dev` (puedes sustituirlas con `LUMA_PGADMIN_EMAIL` y `LUMA_PGADMIN_PASSWORD`). El servidor **Luma PostgreSQL** ya aparece registrado; al conectarte por primera vez escribe la contraseña de la base de datos, `luma-local-dev` o el valor de `LUMA_DB_PASSWORD`. PostgreSQL conserva los datos en el volumen `luma-postgres-data`, incluso si vuelves a crear los contenedores. Para detenerlo usa `Ctrl+C`; para bajarlo desde otra terminal usa `npm run docker:down`.

El contenedor **web** sirve el build de Luma directamente en el puerto `8787`; Docker Desktop debe mostrarlo como `healthy`. Su verificación también confirma que puede alcanzar el backend de música. El backend permanece privado dentro de Docker, así no hace falta exponer ni abrir el puerto `8765` en Windows o Tailscale. Si la web queda en `starting` durante el primer arranque, espera unos segundos y ejecuta `docker compose logs web backend` para ver el motivo.

El backend crea y mantiene tablas separadas para `luma_tracks`, `luma_profile_settings`, `luma_likes`, `luma_playlists`, `luma_playlist_tracks`, `luma_listening_history`, `luma_listening_play_counts`, `luma_playback_history` y `luma_queue`. `luma_listening_history` es una ventana acotada para Recientes; `luma_listening_play_counts` conserva el acumulado por canción y dispositivo para las estadísticas de perfil. `luma_profiles` conserva una copia del perfil para mantener la compatibilidad con la app web actual.

Para abrir Luma desde otro equipo, inicia Tailscale en la computadora anfitriona y en el cliente, y ejecuta `npm run docker:up`. El comando detecta el nombre MagicDNS de esta computadora, lo asigna como origen y muestra la URL para compartir, por ejemplo `http://luma-server.mi-tailnet.ts.net:8787`. MagicDNS debe estar habilitado en el tailnet. Si Tailscale no está conectado, Luma inicia localmente y el comando avisa que no pudo detectar el nombre.

También puedes fijar un origen manual en el entorno antes de iniciar los contenedores:

```powershell
$env:LUMA_PUBLIC_ORIGIN = "http://luma-server.mi-tailnet.ts.net:8787"
npm run docker:up
```

Para que un nombre personalizado funcione en la red local, el router o un DNS local debe resolverlo a la IP de esta computadora. Desde fuera de Tailscale, los clientes deben estar en la misma LAN o tener una ruta DNS accesible.

## Android con Flutter

La aplicación Android principal está en [flutter_app](flutter_app/). Es una interfaz Flutter nativa y usa Chaquopy para mantener Python y `yt-dlp` dentro del APK. No necesita que la computadora esté encendida.

La versión 0.5.0 comparte la identidad de la web: superficies ciruela oscuras, lima eléctrico, lila suave y transiciones cortas. Incluye **Inicio**, **Explorar** y **Biblioteca**, búsqueda en línea, favoritos, recientes, playlists, música guardada en el teléfono, mini reproductor, reproductor completo, letras, avance, retroceso, posición, aleatorio y repetición. Desde Biblioteca puedes guardar favoritas o una playlist sin conexión; se almacenan dentro de la app y se priorizan automáticamente al reproducir sin Internet.

El audio en línea se reproduce con `just_audio` y ExoPlayer. El servicio prefiere AAC sin DRC y la salida de la aplicación comienza al 82 % para reducir distorsión o saturación en altavoces pequeños.

Requisitos para compilar: Flutter estable, Android SDK 35 o posterior, JDK 17 o posterior, Python 3.11 y conexión a Internet durante la primera compilación.

```powershell
cd flutter_app
flutter pub get
flutter build apk --debug
```

El APK de prueba queda en `flutter_app/build/app/outputs/flutter-apk/app-debug.apk`. Puedes instalarlo con `adb install -r flutter_app/build/app/outputs/flutter-apk/app-debug.apk`. Esta compilación es de **depuración**; para distribuirla hay que firmar una variante de lanzamiento.

Android requiere API 24 o posterior. La versión anterior basada en WebView permanece en [android](android/) como referencia. La aplicación Flutter está preparada para uso en primer plano; aún no incluye un servicio persistente de reproducción en segundo plano con controles en la pantalla de bloqueo. La búsqueda y la reproducción en línea dependen de que el sitio de origen permita el acceso desde `yt-dlp`; algunos contenidos pueden requerir autenticación o componentes adicionales. Escucha o descarga solo contenido que tengas derecho a usar y respeta las condiciones del servicio de origen.

## Desarrollo

- Web: `npm run dev` o `npm run build`.
- Servicio Python: `.venv\Scripts\python.exe local-backend\server.py`.
- Verificación rápida: `.venv\Scripts\python.exe -m py_compile local-backend\server.py`, `node --check android/app/src/main/assets/mobile/app.js`, `npm run build`.

El proyecto web procede de [Gluphony1/lol](https://github.com/Gluphony1/lol). La carpeta `local-backend` es la fuente compartida del servicio Python para escritorio y Android.
