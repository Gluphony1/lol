package com.lumamusic.app

import android.Manifest
import android.content.ContentUris
import android.content.pm.PackageManager
import android.content.Intent
import android.database.Cursor
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.provider.Settings
import androidx.core.content.FileProvider
import com.chaquo.python.Python
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.ByteArrayOutputStream
import java.security.MessageDigest
import java.util.Locale
import java.util.concurrent.Executors

class MainActivity : AudioServiceActivity() {
    private val executor = Executors.newSingleThreadExecutor()
    private var libraryResult: MethodChannel.Result? = null
    private var pickerResult: MethodChannel.Result? = null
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
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "luma/native")
        activeChannel = channel
        channel.setMethodCallHandler { call, result -> handleMethod(call, result) }
    }

    private fun handleMethod(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getServerPort" -> result.success(serverPort)
            "loadLibrary" -> loadLibrary(result)
            "pickAudioFiles" -> pickAudioFiles(result)
            "getAudioArtwork" -> getAudioArtwork(call, result)
            "readAudioId3Tag" -> readAudioId3Tag(call, result)
            "compressScreenshotJpeg" -> compressScreenshotJpeg(call, result)
            "startDownloadNotification", "updateDownloadNotification" -> {
                updateDownloadNotification(call)
                result.success(null)
            }
            "stopDownloadNotification" -> {
                stopDownloadNotification()
                result.success(null)
            }
            "getAppBuildInfo" -> getAppBuildInfo(result)
            "canRequestPackageInstalls" -> {
                val allowed = Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
                    packageManager.canRequestPackageInstalls()
                result.success(allowed)
            }
            "openUnknownSourcesSettings" -> {
                openUnknownSourcesSettings()
                result.success(null)
            }
            "installDownloadedApk" -> installDownloadedApk(call, result)
            else -> result.notImplemented()
        }
    }

    private fun updateDownloadNotification(call: MethodCall) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(
                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                NOTIFICATION_PERMISSION_REQUEST,
            )
            return
        }
        val intent = Intent(this, LumaDownloadForegroundService::class.java).apply {
            action = LumaDownloadForegroundService.ACTION_START_OR_UPDATE
            putExtra(LumaDownloadForegroundService.EXTRA_LABEL, call.argument<String>("label") ?: "Offline library")
            putExtra(LumaDownloadForegroundService.EXTRA_COMPLETED, call.argument<Int>("completed") ?: 0)
            putExtra(LumaDownloadForegroundService.EXTRA_TOTAL, call.argument<Int>("total") ?: 0)
            putExtra(LumaDownloadForegroundService.EXTRA_TITLE, call.argument<String>("title") ?: "")
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            startForegroundService(intent)
        } else {
            startService(intent)
        }
    }

    private fun stopDownloadNotification() {
        val intent = Intent(this, LumaDownloadForegroundService::class.java).apply {
            action = LumaDownloadForegroundService.ACTION_STOP
        }
        startService(intent)
    }

    private fun getAppBuildInfo(result: MethodChannel.Result) {
        try {
            val info = packageManager.getPackageInfo(packageName, 0)
            val versionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                info.longVersionCode
            } else {
                @Suppress("DEPRECATION")
                info.versionCode.toLong()
            }
            result.success(
                mapOf(
                    "packageName" to packageName,
                    "versionName" to (info.versionName ?: ""),
                    "versionCode" to versionCode.toInt(),
                ),
            )
        } catch (error: Exception) {
            result.error("build_info", error.message ?: "Could not read build info.", null)
        }
    }

    private fun openUnknownSourcesSettings() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val intent = Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:$packageName"),
            ).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
        }
    }

    private fun installDownloadedApk(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path")?.trim().orEmpty()
        if (path.isEmpty()) {
            result.error("invalid_apk", "APK path is missing.", null)
            return
        }
        try {
            val updatesDir = File(cacheDir, "apk-updates").canonicalFile
            val apkFile = File(path).canonicalFile
            if (!apkFile.path.startsWith(updatesDir.path + File.separator) || !apkFile.exists()) {
                result.error("invalid_apk", "APK file is outside the update cache or missing.", null)
                return
            }
            val archiveInfo = packageManager.getPackageArchiveInfo(apkFile.absolutePath, 0)
            if (archiveInfo == null || archiveInfo.packageName != packageName) {
                result.error("invalid_apk", "Downloaded APK does not match Luma Music.", null)
                return
            }
            val contentUri = FileProvider.getUriForFile(this, "$packageName.fileprovider", apkFile)
            val installIntent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(contentUri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(installIntent)
            result.success(true)
        } catch (error: Exception) {
            result.error("install_failed", error.message ?: "Could not launch Android installer.", null)
        }
    }

    private fun compressScreenshotJpeg(call: MethodCall, result: MethodChannel.Result) {
        val source = call.argument<ByteArray>("bytes")
        if (source == null || source.isEmpty()) {
            result.error("screenshot", "The screenshot is empty.", null)
            return
        }
        executor.execute {
            var bitmap: Bitmap? = null
            try {
                val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeByteArray(source, 0, source.size, bounds)
                if (bounds.outWidth <= 0 || bounds.outHeight <= 0) {
                    throw IllegalArgumentException("This image could not be decoded.")
                }

                val maxEdge = 1280
                var sampleSize = 1
                while (bounds.outWidth / sampleSize > maxEdge ||
                    bounds.outHeight / sampleSize > maxEdge
                ) {
                    sampleSize *= 2
                }
                val options = BitmapFactory.Options().apply {
                    inSampleSize = sampleSize
                    inPreferredConfig = Bitmap.Config.ARGB_8888
                }
                bitmap = BitmapFactory.decodeByteArray(source, 0, source.size, options)
                    ?: throw IllegalArgumentException("This image could not be decoded.")

                val current = bitmap ?: throw IllegalArgumentException("This image could not be decoded.")
                val scale = minOf(1f, maxEdge.toFloat() / maxOf(current.width, current.height))
                if (scale < 1f) {
                    val resized = Bitmap.createScaledBitmap(
                        current,
                        (current.width * scale).toInt().coerceAtLeast(1),
                        (current.height * scale).toInt().coerceAtLeast(1),
                        true,
                    )
                    current.recycle()
                    bitmap = resized
                }
                val outputBitmap = bitmap
                    ?: throw IllegalArgumentException("This image could not be decoded.")

                var jpeg: ByteArray? = null
                for (quality in intArrayOf(72, 60, 48, 36, 26, 18)) {
                    val output = ByteArrayOutputStream()
                    outputBitmap.compress(Bitmap.CompressFormat.JPEG, quality, output)
                    val candidate = output.toByteArray()
                    if (candidate.size <= 280 * 1024) {
                        jpeg = candidate
                        break
                    }
                }
                if (jpeg == null) {
                    throw IllegalArgumentException("The screenshot is still larger than 280 KB.")
                }
                runOnUiThread { result.success(jpeg) }
            } catch (error: Exception) {
                runOnUiThread {
                    result.error("screenshot", error.message ?: "Could not compress the image.", null)
                }
            } finally {
                bitmap?.recycle()
            }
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

    private fun pickAudioFiles(result: MethodChannel.Result) {
        if (pickerResult != null) {
            result.error("picker_busy", "The file picker is already open.", null)
            return
        }
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            // Some providers label valid music (notably WAV) as a generic file.
            // Let the user reach it, then validate MIME/extension before import.
            type = "*/*"
            putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
        }
        try {
            pickerResult = result
            startActivityForResult(intent, AUDIO_PICKER_REQUEST)
        } catch (error: Exception) {
            pickerResult = null
            result.error("picker", error.message ?: "Could not open the audio picker.", null)
        }
    }

    @Deprecated("Deprecated in Android, retained for the native document picker callback")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != AUDIO_PICKER_REQUEST) return
        val result = pickerResult ?: return
        pickerResult = null
        if (resultCode != RESULT_OK || data == null) {
            result.success(emptyList<Map<String, Any?>>())
            return
        }

        val uris = mutableListOf<Uri>()
        data.clipData?.let { clip ->
            for (index in 0 until clip.itemCount) uris += clip.getItemAt(index).uri
        }
        if (uris.isEmpty()) data.data?.let(uris::add)
        val uniqueUris = uris.distinctBy(Uri::toString)
        val readFlag = data.flags and Intent.FLAG_GRANT_READ_URI_PERMISSION
        val temporaryAccessUris = mutableListOf<Uri>()
        uniqueUris.forEach { uri ->
            var persisted = false
            if (readFlag != 0) {
                try {
                    contentResolver.takePersistableUriPermission(uri, readFlag)
                    persisted = contentResolver.persistedUriPermissions.any {
                        it.uri == uri && it.isReadPermission
                    }
                } catch (_: SecurityException) {
                    // Do not save a URI that will stop working after this app
                    // process or temporary provider grant disappears.
                } catch (_: IllegalArgumentException) {
                    // The provider did not grant persistable document access.
                }
            }
            if (!persisted) temporaryAccessUris += uri
        }
        if (temporaryAccessUris.isNotEmpty()) {
            result.error(
                "temporary_audio_access",
                "Some selected files only allow temporary access. Choose audio stored on this device so Luma can keep using it offline.",
                mapOf("unavailableCount" to temporaryAccessUris.size),
            )
            return
        }

        executor.execute {
            try {
                val tracks = uniqueUris.mapNotNull(::documentTrack)
                runOnUiThread {
                    if (tracks.isEmpty() && uniqueUris.isNotEmpty()) {
                        result.error(
                            "unsupported_audio",
                            "No supported audio files were selected.",
                            null,
                        )
                    } else {
                        result.success(tracks)
                    }
                }
            } catch (error: Exception) {
                runOnUiThread {
                    result.error("picker", error.message ?: "Could not read selected audio.", null)
                }
            }
        }
    }

    private fun documentTrack(uri: Uri): Map<String, Any?>? {
        if (uri.scheme != "content") return null
        var name = "Audio file"
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
            if (cursor.moveToFirst()) {
                val column = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (column >= 0) name = cursor.getString(column)?.takeIf(String::isNotBlank) ?: name
            }
        }

        val mimeType = contentResolver.getType(uri)?.lowercase(Locale.ROOT).orEmpty()
        val extension = name.substringAfterLast('.', "").lowercase(Locale.ROOT)
        val knownAudioExtensions = setOf(
            "mp3", "m4a", "mp4", "aac", "wav", "wave", "flac", "ogg", "oga",
            "opus", "wma", "aif", "aiff", "aifc", "3gp", "amr", "mid", "midi",
        )
        if (!mimeType.startsWith("audio/") && extension !in knownAudioExtensions) {
            return null
        }

        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(this, uri)
            val id = stableDocumentId(uri)
            val embeddedTitle = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_TITLE)
            val title = embeddedTitle?.takeIf(String::isNotBlank) ?: name.substringBeforeLast('.', name)
            val artist = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ARTIST)
                ?.takeIf(String::isNotBlank) ?: "Unknown artist"
            val album = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ALBUM).orEmpty()
            val year = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_YEAR).orEmpty()
            val genre = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_GENRE).orEmpty()
            val duration = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
            val artworkPath = saveArtwork(id, retriever.embeddedPicture)
            return mapOf(
                "id" to id,
                "videoId" to id,
                "source" to "device",
                "uri" to uri.toString(),
                "title" to title,
                "artist" to artist,
                "album" to album,
                "year" to year,
                "genre" to genre,
                "cover" to artworkPath.orEmpty(),
                "durationSeconds" to duration / 1000,
            )
        } catch (_: Exception) {
            return null
        } finally {
            retriever.release()
        }
    }

    private fun getAudioArtwork(call: MethodCall, result: MethodChannel.Result) {
        val rawUri = call.argument<String>("uri")?.trim().orEmpty()
        val id = call.argument<String>("id")?.trim().orEmpty()
        val uri = Uri.parse(rawUri)
        val isContentUri = uri.scheme == "content"
        val audioFile = when (uri.scheme) {
            "file" -> File(uri.path.orEmpty())
            null -> File(rawUri)
            else -> null
        }
        if (id.isBlank() ||
            (!isContentUri && (audioFile == null || !audioFile.isFile))
        ) {
            result.success(null)
            return
        }
        executor.execute {
            val retriever = MediaMetadataRetriever()
            try {
                if (isContentUri) {
                    retriever.setDataSource(this, uri)
                } else {
                    retriever.setDataSource(audioFile!!.absolutePath)
                }
                val path = saveArtwork(id, retriever.embeddedPicture)
                runOnUiThread { result.success(path) }
            } catch (_: Exception) {
                runOnUiThread { result.success(null) }
            } finally {
                retriever.release()
            }
        }
    }

    private fun readAudioId3Tag(call: MethodCall, result: MethodChannel.Result) {
        val rawUri = call.argument<String>("uri")?.trim().orEmpty()
        val uri = Uri.parse(rawUri)
        if (uri.scheme != "content") {
            result.success(null)
            return
        }
        executor.execute {
            try {
                val tag = contentResolver.openInputStream(uri)?.use { input ->
                    val header = ByteArray(10)
                    var offset = 0
                    while (offset < header.size) {
                        val count = input.read(header, offset, header.size - offset)
                        if (count < 0) break
                        offset += count
                    }
                    if (offset != header.size ||
                        header[0] != 'I'.code.toByte() ||
                        header[1] != 'D'.code.toByte() ||
                        header[2] != '3'.code.toByte()
                    ) {
                        null
                    } else {
                        val size = ((header[6].toInt() and 0x7f) shl 21) or
                            ((header[7].toInt() and 0x7f) shl 14) or
                            ((header[8].toInt() and 0x7f) shl 7) or
                            (header[9].toInt() and 0x7f)
                        if (size <= 0 || size > 2 * 1024 * 1024) {
                            null
                        } else {
                            val bytes = ByteArray(10 + size)
                            System.arraycopy(header, 0, bytes, 0, header.size)
                            var read = 0
                            while (read < size) {
                                val count = input.read(bytes, 10 + read, size - read)
                                if (count < 0) break
                                read += count
                            }
                            bytes.takeIf { read == size }
                        }
                    }
                }
                runOnUiThread { result.success(tag) }
            } catch (_: Exception) {
                runOnUiThread { result.success(null) }
            }
        }
    }

    private fun stableDocumentId(uri: Uri): String = "local:file:${sha256(uri.toString())}"

    private fun sha256(value: String): String = MessageDigest.getInstance("SHA-256")
        .digest(value.toByteArray(Charsets.UTF_8))
        .joinToString("") { "%02x".format(Locale.ROOT, it) }

    private fun saveArtwork(id: String, bytes: ByteArray?): String? {
        if (bytes == null || bytes.isEmpty()) return null
        // MediaStore may expose a widescreen video thumbnail with a square
        // album cover centered inside it. Crop those panoramic frames to the
        // centered cover; keep portrait art intact so we do not cut off text
        // or subjects near its top and bottom edges.
        val artworkDirectory = File(cacheDir, "audio-artwork-square-v3").apply { mkdirs() }
        val key = sha256(id)
        val file = File(artworkDirectory, "$key.jpg")
        if (file.exists() && file.length() > 0) return file.absolutePath

        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
        var sample = 1
        while (bounds.outWidth / sample > 640 || bounds.outHeight / sample > 640) sample *= 2
        val bitmap = BitmapFactory.decodeByteArray(
            bytes,
            0,
            bytes.size,
            BitmapFactory.Options().apply { inSampleSize = sample },
        ) ?: return null
        return try {
            val cropPanoramicFrame = bitmap.width > bitmap.height * 1.2f
            val side = minOf(bitmap.width, bitmap.height)
            val left = (bitmap.width - side) / 2
            val top = (bitmap.height - side) / 2
            val artwork = if (cropPanoramicFrame) {
                Bitmap.createBitmap(bitmap, left, top, side, side)
            } else {
                bitmap
            }
            try {
                file.outputStream().use {
                    artwork.compress(Bitmap.CompressFormat.JPEG, 86, it)
                }
            } finally {
                if (artwork !== bitmap) artwork.recycle()
            }
            file.absolutePath.takeIf { file.length() > 0 }
        } finally {
            bitmap.recycle()
        }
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
                val columns = mutableListOf(
                    MediaStore.Audio.Media._ID,
                    MediaStore.Audio.Media.TITLE,
                    MediaStore.Audio.Media.ARTIST,
                    MediaStore.Audio.Media.ALBUM,
                    MediaStore.Audio.Media.YEAR,
                    MediaStore.Audio.Media.DURATION,
                    MediaStore.Audio.Media.IS_MUSIC,
                    MediaStore.Audio.Media.MIME_TYPE,
                    MediaStore.Audio.Media.DISPLAY_NAME,
                    MediaStore.MediaColumns.DATE_MODIFIED,
                )
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    columns += MediaStore.MediaColumns.RELATIVE_PATH
                }
                contentResolver.query(
                    MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                    columns.toTypedArray(),
                    "${MediaStore.Audio.Media.DURATION} > 0 AND ${MediaStore.Audio.Media.MIME_TYPE} LIKE ?",
                    arrayOf("audio/%"),
                    "${MediaStore.Audio.Media.TITLE} COLLATE NOCASE ASC",
                )?.use { cursor ->
                    val idColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media._ID)
                    val titleColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.TITLE)
                    val artistColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ARTIST)
                    val albumColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM)
                    val yearColumn = cursor.getColumnIndex(MediaStore.Audio.Media.YEAR)
                    val durationColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DURATION)
                    val musicColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.IS_MUSIC)
                    val mimeColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.MIME_TYPE)
                    val displayNameColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DISPLAY_NAME)
                    val modifiedColumn = cursor.getColumnIndex(MediaStore.MediaColumns.DATE_MODIFIED)
                    val pathColumn = cursor.getColumnIndex(MediaStore.MediaColumns.RELATIVE_PATH)
                    while (cursor.moveToNext() && tracks.size < 2000) {
                        val id = cursor.getLong(idColumn)
                        val title = cursor.getString(titleColumn).orEmpty().trim()
                        val artist = cursor.getString(artistColumn).orEmpty().trim()
                        val album = cursor.getString(albumColumn).orEmpty().trim()
                        val displayName = cursor.getString(displayNameColumn).orEmpty()
                        val path = if (pathColumn >= 0) cursor.getString(pathColumn).orEmpty() else ""
                        val duration = cursor.getLong(durationColumn)
                        val mime = cursor.getString(mimeColumn).orEmpty().lowercase(Locale.ROOT)
                        if (!shouldIncludeLibraryAudio(
                                isMusic = cursor.getInt(musicColumn) != 0,
                                path = path,
                                name = displayName,
                                mime = mime,
                                durationMs = duration,
                                title = title,
                                artist = artist,
                            )
                        ) continue
                        val uri = ContentUris.withAppendedId(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, id)
                        val stableId = "local:$id"
                        tracks += mapOf(
                            "id" to stableId,
                            "videoId" to stableId,
                            "source" to "device",
                            "uri" to uri.toString(),
                            "title" to title.ifBlank { displayName.substringBeforeLast('.', displayName) },
                            "artist" to artist.ifBlank { "Unknown artist" },
                            "album" to album,
                            "year" to if (yearColumn >= 0) cursor.getString(yearColumn).orEmpty() else "",
                            "durationSeconds" to duration / 1000,
                            "modifiedAtSeconds" to if (modifiedColumn >= 0) {
                                cursor.getLong(modifiedColumn)
                            } else {
                                0L
                            },
                        )
                    }
                }
                runOnUiThread { result.success(tracks) }
            } catch (error: Exception) {
                runOnUiThread { result.error("library", error.message, null) }
            }
        }
    }

    private fun shouldIncludeLibraryAudio(
        isMusic: Boolean,
        path: String,
        name: String,
        mime: String,
        durationMs: Long,
        title: String,
        artist: String,
    ): Boolean {
        if (!mime.startsWith("audio/")) return false
        val normalizedPath = path.replace('\\', '/').lowercase(Locale.ROOT)
        val normalizedName = name.lowercase(Locale.ROOT)
        val excludedMarkers = listOf(
            "whatsapp", "voice note", "voicenote", "voice_message", "voice message",
            "recording", "recordings", "call_record", "call record", "ringtones",
            "ringtone", "notifications", "notification", "alarms", "alarm",
            "telegram audio", "telegram/", "sound recorder", "recorder/", "podcasts",
        )
        if ((normalizedPath + "/" + normalizedName).let { value -> excludedMarkers.any(value::contains) }) {
            return false
        }
        if (isMusic) return true
        val inMusicDirectory = normalizedPath.startsWith("music/") || normalizedPath.contains("/music/")
        if (inMusicDirectory) return true
        val inDownloads = normalizedPath.startsWith("download/") || normalizedPath.startsWith("downloads/") ||
            normalizedPath.contains("/download/") || normalizedPath.contains("/downloads/")
        // Include likely full-length downloaded songs; ask the user to import anything ambiguous.
        return inDownloads && durationMs >= 60_000 && title.isNotBlank() && artist.isNotBlank()
    }

    override fun onDestroy() {
        activeChannel = null
        executor.shutdownNow()
        super.onDestroy()
    }

    companion object {
        private const val AUDIO_PERMISSION_REQUEST = 2001
        private const val AUDIO_PICKER_REQUEST = 2002
        private const val NOTIFICATION_PERMISSION_REQUEST = 2003
        @Volatile private var activeChannel: MethodChannel? = null

        fun notifyCancelDownload() {
            val channel = activeChannel ?: return
            android.os.Handler(android.os.Looper.getMainLooper()).post {
                channel.invokeMethod("cancelCollectionDownload", null)
            }
        }
    }
}
