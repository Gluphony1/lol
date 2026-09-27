package com.lumamusic.app;

import android.Manifest;
import android.app.Activity;
import android.content.ContentUris;
import android.content.pm.PackageManager;
import android.database.Cursor;
import android.graphics.Color;
import android.media.MediaPlayer;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.provider.MediaStore;
import android.view.View;
import android.webkit.JavascriptInterface;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.TextView;

import com.chaquo.python.Python;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;

public final class MainActivity extends Activity {
    private static final int AUDIO_PERMISSION_REQUEST = 2001;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private final Runnable playerTicker = new Runnable() {
        @Override
        public void run() {
            sendPlayerState();
            handler.postDelayed(this, 750);
        }
    };
    private WebView webView;
    private MediaPlayer localPlayer;
    private String localTrackId = "";
    private String appOrigin = "";

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        getWindow().setStatusBarColor(Color.rgb(17, 17, 17));
        getWindow().setNavigationBarColor(Color.rgb(17, 17, 17));
        showMessage("Abriendo Luma…");

        new Thread(() -> {
            try {
                File mobile = new File(getFilesDir(), "mobile");
                if (!mobile.exists() && !mobile.mkdirs()) {
                    throw new IllegalStateException("No se pudo crear la interfaz");
                }
                for (String name : new String[]{"index.html", "style.css", "app.js"}) {
                    try (InputStream input = getAssets().open("mobile/" + name);
                         FileOutputStream output = new FileOutputStream(new File(mobile, name))) {
                        byte[] buffer = new byte[8192];
                        int count;
                        while ((count = input.read(buffer)) != -1) output.write(buffer, 0, count);
                    }
                }
                int port = Python.getInstance().getModule("server")
                    .callAttr("start_embedded", mobile.getAbsolutePath()).toInt();
                runOnUiThread(() -> showApp("http://127.0.0.1:" + port));
            } catch (Exception error) {
                runOnUiThread(() -> showMessage("No se pudo iniciar Luma: " + error.getMessage()));
            }
        }, "luma-startup").start();
    }

    private void showMessage(String message) {
        TextView label = new TextView(this);
        label.setText(message);
        label.setTextColor(Color.WHITE);
        label.setTextSize(18);
        label.setGravity(17);
        label.setPadding(32, 32, 32, 32);
        label.setBackgroundColor(Color.rgb(17, 17, 17));
        setContentView(label);
    }

    private void showApp(String origin) {
        appOrigin = origin;
        webView = new WebView(this);
        webView.setBackgroundColor(Color.rgb(17, 17, 17));
        webView.setWebViewClient(new WebViewClient() {
            @Override
            public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                return request.isForMainFrame() && !request.getUrl().toString().startsWith(appOrigin + "/");
            }
        });
        webView.setWebChromeClient(new WebChromeClient());
        WebSettings settings = webView.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
        settings.setMediaPlaybackRequiresUserGesture(false);
        settings.setAllowFileAccess(false);
        webView.addJavascriptInterface(new LocalAudioBridge(), "LumaDevice");
        webView.setOverScrollMode(View.OVER_SCROLL_NEVER);
        setContentView(webView);
        webView.loadUrl(origin + "/");
        handler.postDelayed(playerTicker, 750);
    }

    private boolean hasAudioPermission() {
        String permission = Build.VERSION.SDK_INT >= 33
            ? Manifest.permission.READ_MEDIA_AUDIO : Manifest.permission.READ_EXTERNAL_STORAGE;
        return checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED;
    }

    private void requestAudioPermission() {
        if (hasAudioPermission()) {
            loadLocalTracks();
            return;
        }
        String permission = Build.VERSION.SDK_INT >= 33
            ? Manifest.permission.READ_MEDIA_AUDIO : Manifest.permission.READ_EXTERNAL_STORAGE;
        requestPermissions(new String[]{permission}, AUDIO_PERMISSION_REQUEST);
    }

    @Override
    public void onRequestPermissionsResult(int requestCode, String[] permissions, int[] grantResults) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults);
        if (requestCode != AUDIO_PERMISSION_REQUEST) return;
        if (grantResults.length > 0 && grantResults[0] == PackageManager.PERMISSION_GRANTED) loadLocalTracks();
        else runJavascript("window.onLumaLibraryError && window.onLumaLibraryError('Permite el acceso a la música para ver tus archivos.')");
    }

    private void loadLocalTracks() {
        new Thread(() -> {
            JSONArray tracks = new JSONArray();
            try {
                String[] columns = {
                    MediaStore.Audio.Media._ID,
                    MediaStore.Audio.Media.TITLE,
                    MediaStore.Audio.Media.ARTIST,
                    MediaStore.Audio.Media.ALBUM,
                    MediaStore.Audio.Media.DURATION
                };
                try (Cursor cursor = getContentResolver().query(
                    MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                    columns,
                    MediaStore.Audio.Media.IS_MUSIC + " != 0",
                    null,
                    MediaStore.Audio.Media.TITLE + " COLLATE NOCASE ASC"
                )) {
                    if (cursor != null) {
                        int idColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media._ID);
                        int titleColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.TITLE);
                        int artistColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ARTIST);
                        int albumColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM);
                        int durationColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DURATION);
                        while (cursor.moveToNext() && tracks.length() < 2000) {
                            long id = cursor.getLong(idColumn);
                            JSONObject track = new JSONObject();
                            track.put("id", "local:" + id);
                            track.put("videoId", "local:" + id);
                            track.put("source", "device");
                            track.put("title", cursor.getString(titleColumn));
                            track.put("artist", cursor.getString(artistColumn));
                            track.put("album", cursor.getString(albumColumn));
                            track.put("durationSeconds", Math.max(0, cursor.getLong(durationColumn) / 1000));
                            tracks.put(track);
                        }
                    }
                }
                runJavascript("window.onLumaLibrary && window.onLumaLibrary(" + tracks + ")");
            } catch (Exception error) {
                String text = JSONObject.quote("No se pudo leer la música: " + error.getMessage());
                runJavascript("window.onLumaLibraryError && window.onLumaLibraryError(" + text + ")");
            }
        }, "luma-media-scan").start();
    }

    private void runJavascript(String script) {
        runOnUiThread(() -> {
            if (webView != null) webView.evaluateJavascript(script, null);
        });
    }

    private void releaseLocalPlayer() {
        if (localPlayer != null) {
            localPlayer.reset();
            localPlayer.release();
            localPlayer = null;
        }
    }

    private void playLocal(String trackId) {
        try {
            if (!hasAudioPermission() || !trackId.startsWith("local:")) {
                throw new IllegalArgumentException("No hay permiso para reproducir este archivo");
            }
            long id = Long.parseLong(trackId.substring(6));
            releaseLocalPlayer();
            localTrackId = trackId;
            Uri uri = ContentUris.withAppendedId(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, id);
            localPlayer = new MediaPlayer();
            localPlayer.setVolume(0.82f, 0.82f);
            localPlayer.setDataSource(this, uri);
            localPlayer.setOnPreparedListener(player -> {
                player.start();
                sendPlayerState();
            });
            localPlayer.setOnCompletionListener(player -> {
                sendPlayerState();
                runJavascript("window.onLumaLocalEnded && window.onLumaLocalEnded()");
            });
            localPlayer.setOnErrorListener((player, what, extra) -> {
                runJavascript("window.onLumaPlayerError && window.onLumaPlayerError('No se pudo reproducir este archivo.')");
                return false;
            });
            localPlayer.prepareAsync();
        } catch (Exception error) {
            runJavascript("window.onLumaPlayerError && window.onLumaPlayerError(" + JSONObject.quote(error.getMessage()) + ")");
        }
    }

    private void sendPlayerState() {
        if (webView == null) return;
        try {
            JSONObject state = new JSONObject();
            state.put("id", localTrackId);
            state.put("playing", localPlayer != null && localPlayer.isPlaying());
            state.put("position", localPlayer != null ? localPlayer.getCurrentPosition() / 1000.0 : 0);
            state.put("duration", localPlayer != null ? localPlayer.getDuration() / 1000.0 : 0);
            runJavascript("window.onLumaLocalState && window.onLumaLocalState(" + state + ")");
        } catch (Exception ignored) {
            // MediaPlayer can be temporarily unavailable while it prepares.
        }
    }

    public final class LocalAudioBridge {
        @JavascriptInterface
        public void loadLibrary() {
            runOnUiThread(MainActivity.this::requestAudioPermission);
        }

        @JavascriptInterface
        public void play(String id) {
            runOnUiThread(() -> playLocal(id));
        }

        @JavascriptInterface
        public void pause() {
            runOnUiThread(() -> {
                if (localPlayer != null && localPlayer.isPlaying()) localPlayer.pause();
                sendPlayerState();
            });
        }

        @JavascriptInterface
        public void resume() {
            runOnUiThread(() -> {
                if (localPlayer != null) localPlayer.start();
                sendPlayerState();
            });
        }

        @JavascriptInterface
        public void seek(int seconds) {
            runOnUiThread(() -> {
                if (localPlayer != null) localPlayer.seekTo(Math.max(0, seconds) * 1000);
            });
        }

        @JavascriptInterface
        public void stop() {
            runOnUiThread(() -> {
                releaseLocalPlayer();
                localTrackId = "";
                sendPlayerState();
            });
        }
    }

    @Override
    protected void onDestroy() {
        handler.removeCallbacksAndMessages(null);
        releaseLocalPlayer();
        if (webView != null) webView.destroy();
        super.onDestroy();
    }
}
