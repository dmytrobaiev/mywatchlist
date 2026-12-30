package com.teen.mywatchlist

import android.content.ContentValues
import android.content.Intent
import android.media.MediaScannerConnection
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.MediaStore
import android.provider.Settings
import android.webkit.CookieManager
import com.ryanheise.audioservice.AudioServiceActivity
import com.teen.mywatchlist.widgets.HomeWidgetsChannel
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException

/** AudioServiceActivity (a FlutterActivity) lets the music of the openings and endings play in
 * the background with a media notification (just_audio_background). */
class MainActivity : AudioServiceActivity() {
    /** Home screen widgets (#501): their taps open the app on an anime or the calendar. */
    private var homeWidgets: HomeWidgetsChannel? = null
    private val ioExecutor: ExecutorService = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onDestroy() {
        homeWidgets?.detach()
        ioExecutor.shutdownNow()
        super.onDestroy()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        homeWidgets?.handle(intent, running = true)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        homeWidgets = HomeWidgetsChannel(this, messenger).also {
            it.handle(intent, running = false)
        }

        MethodChannel(messenger, COOKIE_CHANNEL)
            .setMethodCallHandler { call, result ->
                val url = call.argument<String>("url")
                if (url.isNullOrEmpty()) {
                    result.error("bad_args", "url is required", null)
                    return@setMethodCallHandler
                }
                val cookies = CookieManager.getInstance()
                when (call.method) {
                    // The WebView's own jar, HttpOnly cookies included (document.cookie cannot see them).
                    "getCookies" -> {
                        cookies.flush()
                        result.success(cookies.getCookie(url))
                    }
                    "clearCookies" -> {
                        clearCookies(cookies, url)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(messenger, APP_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "restart" -> {
                        try {
                            RestartActivity.triggerRestart(this)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("restart_failed", e.message, null)
                        }
                    }
                    "isIgnoringBatteryOptimizations" -> {
                        val ignoring = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            val pm = getSystemService(POWER_SERVICE) as? PowerManager
                            pm?.isIgnoringBatteryOptimizations(packageName) ?: true
                        } else {
                            true
                        }
                        result.success(ignoring)
                    }
                    "openBatteryOptimizationSettings" -> {
                        try {
                            val intent = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("battery_settings_failed", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(messenger, GALLERY_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "saveImage" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        val name = call.argument<String>("name")
                        val album = call.argument<String>("album") ?: "MyWatchList"
                        val mimeType = call.argument<String>("mimeType")
                        if (bytes == null || name.isNullOrEmpty()) {
                            result.error("bad_args", "bytes and name are required", null)
                            return@setMethodCallHandler
                        }
                        runIo(result) {
                            saveImage(bytes, name, album, mimeType)
                            true
                        }
                    }
                    "saveFile" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        val name = call.argument<String>("name")
                        val mimeType = call.argument<String>("mimeType")
                        val subfolder = call.argument<String>("subfolder")
                        if (bytes == null || name.isNullOrEmpty()) {
                            result.error("bad_args", "bytes and name are required", null)
                            return@setMethodCallHandler
                        }
                        runIo(result) {
                            saveFile(bytes, name, mimeType, subfolder)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun runIo(result: MethodChannel.Result, work: () -> Any?) {
        try {
            ioExecutor.execute {
                try {
                    val value = work()
                    postResult { result.success(value) }
                } catch (e: Exception) {
                    postResult { result.error("save_failed", e.message, null) }
                }
            }
        } catch (e: RejectedExecutionException) {
            postResult { result.error("save_failed", e.message, null) }
        }
    }

    private inline fun postResult(crossinline block: () -> Unit) {
        mainHandler.post {
            if (!isDestroyed) {
                block()
            }
        }
    }

    /**
     * Writes an image (PNG/JPEG/WebP/GIF) to Pictures/[album] so the gallery shows it.
     * Android 10 and later go through MediaStore (no permission); older versions write
     * the file and ask the media scanner.
     */
    private fun saveImage(bytes: ByteArray, name: String, album: String?, mimeType: String?) {
        val resolved = MediaStoreHelpers.resolveImageFile(name, mimeType)
        val cleanAlbum = MediaStoreHelpers.sanitizeSubfolder(album)
        if (MediaStoreHelpers.selectStorageTarget(Build.VERSION.SDK_INT) == StorageTarget.MEDIA_STORE &&
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q
        ) {
            val resolver = contentResolver
            val values = ContentValues().apply {
                put(MediaStore.Images.Media.DISPLAY_NAME, resolved.fileName)
                put(MediaStore.Images.Media.MIME_TYPE, resolved.mimeType)
                put(
                    MediaStore.Images.Media.RELATIVE_PATH,
                    MediaStoreHelpers.buildRelativePath(Environment.DIRECTORY_PICTURES, cleanAlbum),
                )
                put(MediaStore.Images.Media.IS_PENDING, 1)
            }
            val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("MediaStore refused the image")
            try {
                resolver.openOutputStream(uri)?.use { it.write(bytes) }
                    ?: throw IllegalStateException("No output stream")
                values.clear()
                values.put(MediaStore.Images.Media.IS_PENDING, 0)
                resolver.update(uri, values, null, null)
            } catch (e: Exception) {
                resolver.delete(uri, null, null)
                throw e
            }
        } else {
            @Suppress("DEPRECATION")
            val baseDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES)
            val dir = if (cleanAlbum != null) File(baseDir, cleanAlbum) else baseDir
            if (!dir.exists() && !dir.mkdirs()) throw IllegalStateException("No folder")
            val file = File(dir, resolved.fileName)
            file.writeBytes(bytes)
            MediaScannerConnection.scanFile(
                this,
                arrayOf(file.path),
                arrayOf(resolved.mimeType),
                null,
            )
        }
    }

    /**
     * Writes a user-visible file (JSON backup, .ics calendar, etc.) to Downloads/[subfolder].
     * Android 10 and later use MediaStore.Downloads (no runtime storage permission, no picker);
     * Android 9 and older write to public DIRECTORY_DOWNLOADS.
     */
    private fun saveFile(
        bytes: ByteArray,
        name: String,
        mimeType: String?,
        subfolder: String?,
    ): String {
        val resolved = MediaStoreHelpers.resolveDownloadFile(name, mimeType)
        val cleanSubfolder = MediaStoreHelpers.sanitizeSubfolder(subfolder)
        if (MediaStoreHelpers.selectStorageTarget(Build.VERSION.SDK_INT) == StorageTarget.MEDIA_STORE &&
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q
        ) {
            val resolver = contentResolver
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, resolved.fileName)
                put(MediaStore.Downloads.MIME_TYPE, resolved.mimeType)
                put(
                    MediaStore.Downloads.RELATIVE_PATH,
                    MediaStoreHelpers.buildRelativePath(
                        Environment.DIRECTORY_DOWNLOADS,
                        cleanSubfolder,
                    ),
                )
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("MediaStore refused the file")
            try {
                resolver.openOutputStream(uri)?.use { it.write(bytes) }
                    ?: throw IllegalStateException("No output stream")
                values.clear()
                values.put(MediaStore.Downloads.IS_PENDING, 0)
                resolver.update(uri, values, null, null)
                return uri.toString()
            } catch (e: Exception) {
                resolver.delete(uri, null, null)
                throw e
            }
        } else {
            @Suppress("DEPRECATION")
            val baseDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
            val dir = if (cleanSubfolder != null) File(baseDir, cleanSubfolder) else baseDir
            if (!dir.exists() && !dir.mkdirs()) throw IllegalStateException("No folder")
            val file = File(dir, resolved.fileName)
            file.writeBytes(bytes)
            MediaScannerConnection.scanFile(
                this,
                arrayOf(file.path),
                arrayOf(resolved.mimeType),
                null,
            )
            return file.absolutePath
        }
    }

    /** Expires every cookie the jar sends to [url], for the host and its parent domain. */
    private fun clearCookies(cookies: CookieManager, url: String) {
        val host = android.net.Uri.parse(url).host ?: return
        val names = cookies.getCookie(url)
            ?.split(';')
            ?.mapNotNull { it.substringBefore('=').trim().takeIf(String::isNotEmpty) }
            ?: emptyList()
        val expired = "=; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT; Path=/"
        for (name in names) {
            cookies.setCookie(url, "$name$expired")
            cookies.setCookie(url, "$name$expired; Domain=$host")
            cookies.setCookie(url, "$name$expired; Domain=.$host")
        }
        cookies.flush()
    }

    private companion object {
        const val APP_CHANNEL = "com.teen.mywatchlist/app"
        const val COOKIE_CHANNEL = "com.teen.mywatchlist/webview_cookies"
        const val GALLERY_CHANNEL = "com.teen.mywatchlist/gallery"
    }
}
