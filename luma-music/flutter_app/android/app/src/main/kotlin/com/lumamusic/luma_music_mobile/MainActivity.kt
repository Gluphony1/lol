package com.lumamusic.app

import android.Manifest
import android.content.ContentUris
import android.content.pm.PackageManager
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.provider.MediaStore
import com.chaquo.python.Python
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val executor = Executors.newSingleThreadExecutor()
    private var libraryResult: MethodChannel.Result? = null
    @Volatile private var serverPort = 0

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.statusBarColor = Color.rgb(8, 9, 10)
        window.navigationBarColor = Color.rgb(8, 9, 10)
        executor.execute {
            try {
                val staticDir = File(filesDir, "flutter-static").apply { mkdirs() }
                serverPort = Python.getInstance().getModule("server")
                    .callAttr("start_embedded", staticDir.absolutePath).toInt()
            } catch (error: Exception) {
                error.printStackTrace()
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "luma/native")
            .setMethodCallHandler { call, result -> handleMethod(call, result) }
    }

    private fun handleMethod(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getServerPort" -> result.success(serverPort)
            "loadLibrary" -> loadLibrary(result)
            else -> result.notImplemented()
        }
    }

    private fun audioPermission(): String = if (Build.VERSION.SDK_INT >= 33) {
        Manifest.permission.READ_MEDIA_AUDIO
    } else {
        Manifest.permission.READ_EXTERNAL_STORAGE
    }

    private fun loadLibrary(result: MethodChannel.Result) {
        if (checkSelfPermission(audioPermission()) != PackageManager.PERMISSION_GRANTED) {
            libraryResult = result
            requestPermissions(arrayOf(audioPermission()), AUDIO_PERMISSION_REQUEST)
            return
        }
        queryLibrary(result)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != AUDIO_PERMISSION_REQUEST) return
        val result = libraryResult ?: return
        libraryResult = null
        if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) {
            queryLibrary(result)
        } else {
            result.error("permission", "Permite el acceso a la música para ver tus archivos.", null)
        }
    }

    private fun queryLibrary(result: MethodChannel.Result) {
        executor.execute {
            try {
                val tracks = mutableListOf<Map<String, Any?>>()
                val columns = arrayOf(
                    MediaStore.Audio.Media._ID,
                    MediaStore.Audio.Media.TITLE,
                    MediaStore.Audio.Media.ARTIST,
                    MediaStore.Audio.Media.ALBUM,
                    MediaStore.Audio.Media.DURATION,
                )
                contentResolver.query(
                    MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                    columns,
                    "${MediaStore.Audio.Media.IS_MUSIC} != 0",
                    null,
                    "${MediaStore.Audio.Media.TITLE} COLLATE NOCASE ASC",
                )?.use { cursor ->
                    val idColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media._ID)
                    val titleColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.TITLE)
                    val artistColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ARTIST)
                    val albumColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM)
                    val durationColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DURATION)
                    while (cursor.moveToNext() && tracks.size < 2000) {
                        val id = cursor.getLong(idColumn)
                        tracks += mapOf(
                            "id" to "local:$id",
                            "videoId" to "local:$id",
                            "source" to "device",
                            "uri" to ContentUris.withAppendedId(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, id).toString(),
                            "title" to cursor.getString(titleColumn),
                            "artist" to cursor.getString(artistColumn),
                            "album" to cursor.getString(albumColumn),
                            "durationSeconds" to cursor.getLong(durationColumn) / 1000,
                        )
                    }
                }
                runOnUiThread { result.success(tracks) }
            } catch (error: Exception) {
                runOnUiThread { result.error("library", error.message, null) }
            }
        }
    }

    override fun onDestroy() {
        executor.shutdownNow()
        super.onDestroy()
    }

    companion object {
        private const val AUDIO_PERMISSION_REQUEST = 2001
    }
}
