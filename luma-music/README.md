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

## Android

El código Android está en [android](android/). Usa Chaquopy para incluir Python y `yt-dlp` en el APK. La interfaz móvil se sirve desde el mismo servidor local de la app, por lo que las solicitudes no salen hacia una PC ni un servidor propio.

La versión 0.3.1 comparte la identidad visual oscura del diseño del repositorio: acentos violeta, rosa y cian, portada del tema actual, estadísticas de escucha, cuadrícula de álbumes, reproductor inferior y vista completa con letra. La app tiene tres secciones: **Inicio** para buscar canciones en línea, **En el teléfono** para reproducir archivos locales y **Tu biblioteca** para favoritas y recientes. Al abrir **En el teléfono**, concede permiso para leer audio. Luma detecta los archivos indexados por Android y los reproduce con el reproductor nativo. Puedes buscar dentro de la biblioteca local, avanzar, retroceder y mover la posición de reproducción. Si copias nuevos archivos al teléfono, toca el botón de actualizar. Los archivos locales no necesitan Internet; la música en línea sí.

Requisitos para compilar: Android Studio con SDK 36, JDK 17 o posterior, Python 3.11 y conexión a Internet para descargar las dependencias de Gradle. En Windows, el entorno `.venv` creado arriba se detecta automáticamente. Configura `ANDROID_HOME` o crea `android/local.properties` con `sdk.dir=RUTA/AL/SDK`.

```powershell
cd android
.\gradlew.bat :app:assembleDebug
```

El APK de prueba queda en `android/app/build/outputs/apk/debug/app-debug.apk`. Puedes instalarlo con Android Studio o con `adb install -r android/app/build/outputs/apk/debug/app-debug.apk` desde la raíz del proyecto. Esta compilación es de **depuración**; para distribuirla hay que firmar una variante de lanzamiento.

Android requiere API 24 o posterior. La reproducción en línea usa el WebView y la reproducción de archivos del teléfono usa `MediaPlayer`. Esta versión está preparada para uso en primer plano; aún no incluye un servicio de reproducción en segundo plano con controles en la pantalla de bloqueo. La búsqueda y la reproducción en línea dependen de que el sitio de origen permita el acceso desde `yt-dlp`; algunos contenidos pueden requerir autenticación o componentes adicionales. Escucha o descarga solo contenido que tengas derecho a usar y respeta las condiciones del servicio de origen.

## Desarrollo

- Web: `npm run dev` o `npm run build`.
- Servicio Python: `.venv\Scripts\python.exe local-backend\server.py`.
- Verificación rápida: `.venv\Scripts\python.exe -m py_compile local-backend\server.py`, `node --check android/app/src/main/assets/mobile/app.js`, `npm run build`.

El proyecto web procede de [Gluphony1/lol](https://github.com/Gluphony1/lol). La carpeta `local-backend` es la fuente compartida del servicio Python para escritorio y Android.
