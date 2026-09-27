# Luma Music

Reproductor de música con búsqueda en línea, favoritos, historial, listas y letras. La búsqueda y la reproducción en línea usan [yt-dlp](https://github.com/yt-dlp/yt-dlp). La versión de escritorio es una web local; la versión Android incluye el mismo servicio Python dentro de la aplicación y funciona sin mantener la PC encendida. Android también reproduce archivos de audio guardados en el teléfono.

## Ejecutar en Windows

Requisitos: Node.js 22.13 o posterior y Python 3.11.

1. En la carpeta del proyecto, ejecuta `npm ci`.
2. Ejecuta `python -m venv .venv`.
3. Ejecuta `.venv\Scripts\python.exe -m pip install -r local-backend\requirements.txt`.
4. Abre **Iniciar Luma.cmd**. El navegador se abrirá automáticamente cuando Luma esté lista. Deja la terminal abierta mientras uses Luma.

También puedes ejecutar `npm run local` y abrir `http://127.0.0.1:8787` manualmente.

El servicio de audio solo escucha en `127.0.0.1:8765`. Los favoritos y las listas se guardan en el navegador local. La web requiere Internet para buscar y reproducir música en línea.

## Android con Flutter

La aplicación Android principal está en [flutter_app](flutter_app/). Es una interfaz Flutter nativa y usa Chaquopy para mantener Python y `yt-dlp` dentro del APK. No necesita que la computadora esté encendida.

La versión 0.4.0 combina la estructura de una aplicación de streaming moderna con la identidad visual de la web de Luma: fondo negro, verde lima, cian y detalles violetas. Incluye **Inicio**, **Explorar** y **Biblioteca**, búsqueda en línea, favoritos, recientes, música guardada en el teléfono, mini reproductor, reproductor completo, letras, avance, retroceso, posición, aleatorio y repetición.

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
