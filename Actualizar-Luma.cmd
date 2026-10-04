@echo off
setlocal

set "ROOT=%~dp0luma-music"
set "FLUTTER=C:\src\flutter\bin\flutter.bat"
set "ADB=%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe"
set "APK=%ROOT%\flutter_app\build\app\outputs\flutter-apk\app-debug.apk"

cd /d "%ROOT%"
echo [1/6] Compilando la web...
call npm run build || goto :error

echo [2/6] Actualizando dependencias de Flutter...
cd /d "%ROOT%\flutter_app"
call "%FLUTTER%" pub get || goto :error

echo [3/6] Revisando Flutter...
call "%FLUTTER%" analyze || goto :error

echo [4/6] Compilando la APK...
call "%FLUTTER%" build apk --debug --no-pub || goto :error

echo [5/6] Instalando en el emulador y ajustando el volumen...
"%ADB%" install -r "%APK%" || goto :error
"%ADB%" shell dumpsys package com.lumamusic.app | findstr /C:"versionName=0.4.1" >nul || goto :error
"%ADB%" shell media volume --stream 3 --set 8 >nul 2>&1
"%ADB%" shell am force-stop com.lumamusic.app >nul 2>&1
"%ADB%" shell am start -n com.lumamusic.app/.MainActivity || goto :error
copy /Y "%APK%" "%~dp0Luma-Flutter-0.4.1-debug.apk" >nul

echo [6/6] Iniciando Luma web y el servicio de audio...
cd /d "%ROOT%"
start "Luma local" /min cmd /k npm run local -- --open-browser
powershell -NoProfile -Command "$ErrorActionPreference='Stop'; for($i=0;$i -lt 30;$i++){ try { $web=Invoke-WebRequest 'http://127.0.0.1:8787/' -UseBasicParsing -TimeoutSec 2; $audio=Invoke-RestMethod 'http://127.0.0.1:8765/health' -TimeoutSec 2; if($web.StatusCode -eq 200 -and $web.Content.Contains('04 OCT') -and $audio.service -eq 'luma-yt-dlp'){ exit 0 } } catch {} Start-Sleep -Seconds 1 }; exit 1" || goto :error

echo.
echo Luma 0.4.1 esta instalada y la web y el servicio local responden.
echo Para escuchar musica online tambien se necesita acceso a YouTube y YouTube Music.
exit /b 0

:error
echo.
echo No se pudo completar la actualizacion. Revisa el error mostrado arriba.
pause
exit /b 1
