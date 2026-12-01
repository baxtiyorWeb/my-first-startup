package uz.kelishamizgroup.geters

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Intent
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import androidx.core.view.WindowCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    companion object {
        private const val MAX_THUMB_FILES = 60
        private const val MAX_THUMB_BYTES = 15L * 1024L * 1024L
    }

    private val thumbnailChannelName = "com.geters.mobile/video_thumbnail"
    private val shareChannelName = "com.geters.mobile/share"
    private var thumbnailExecutorInitialized = false
    private val thumbnailExecutor: ExecutorService by lazy {
        thumbnailExecutorInitialized = true
        Executors.newFixedThreadPool(2)
    }
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onCreate(savedInstanceState: Bundle?) {
        WindowCompat.setDecorFitsSystemWindows(window, false)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            window.isNavigationBarContrastEnforced = false
        }
        super.onCreate(savedInstanceState)
        createNotificationChannel()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                "geters_general",
                "Geters bildirishnomalari",
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = "Yangi izohlar, reaksiyalar va xabarlar uchun push bildirishnomalar"
            }
            val manager = getSystemService(NotificationManager::class.java)
            manager?.createNotificationChannel(channel)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, thumbnailChannelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "getThumbnail") {
                    val url = call.argument<String>("url")?.trim()
                    val maxWidth = call.argument<Int>("maxWidth") ?: 720
                    if (url.isNullOrEmpty()) {
                        result.success(null)
                        return@setMethodCallHandler
                    }
                    thumbnailExecutor.execute {
                        val bytes = loadOrExtractThumbnail(url, maxWidth.coerceIn(120, 1440))
                        mainHandler.post {
                            if (!isDestroyed && !isFinishing) {
                                result.success(bytes)
                            }
                        }
                    }
                } else {
                    result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, shareChannelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "shareText") {
                    val text = call.argument<String>("text")?.trim()
                    val subject = call.argument<String>("subject")?.trim()
                    if (text.isNullOrEmpty()) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    try {
                        val sendIntent = Intent(Intent.ACTION_SEND).apply {
                            type = "text/plain"
                            putExtra(Intent.EXTRA_TEXT, text)
                            if (!subject.isNullOrEmpty()) {
                                putExtra(Intent.EXTRA_SUBJECT, subject)
                            }
                        }
                        val chooser = Intent.createChooser(sendIntent, "Ulashish")
                        startActivity(chooser)
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                } else {
                    result.notImplemented()
                }
            }
    }

    private fun loadOrExtractThumbnail(url: String, maxWidth: Int): ByteArray? {
        val cacheDir = File(applicationContext.cacheDir, "video_thumbs")
        if (!cacheDir.exists()) {
            cacheDir.mkdirs()
        }
        val cacheKey = sha256Hex("${url}_$maxWidth")
        val cacheFile = File(cacheDir, "$cacheKey.jpg")
        if (cacheFile.exists() && cacheFile.length() > 0L) {
            return try {
                cacheFile.setLastModified(System.currentTimeMillis())
                cacheFile.readBytes()
            } catch (_: Exception) {
                null
            }
        }

        val retriever = MediaMetadataRetriever()
        var bitmap: Bitmap? = null
        var scaledBitmap: Bitmap? = null
        return try {
            retriever.setDataSource(url, HashMap<String, String>())
            bitmap = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                retriever.getScaledFrameAtTime(
                    0L,
                    MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
                    maxWidth,
                    maxWidth,
                ) ?: retriever.getFrameAtTime(0L, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
            } else {
                retriever.getFrameAtTime(0L, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
            }

            if (bitmap == null) {
                bitmap = retriever.getFrameAtTime(-1L)
            }
            val source = bitmap ?: return null

            val outBitmap = if (source.width > maxWidth || source.height > maxWidth) {
                val ratio = minOf(
                    maxWidth.toFloat() / source.width.toFloat(),
                    maxWidth.toFloat() / source.height.toFloat(),
                )
                val targetW = (source.width * ratio).toInt().coerceAtLeast(1)
                val targetH = (source.height * ratio).toInt().coerceAtLeast(1)
                val created = Bitmap.createScaledBitmap(source, targetW, targetH, true)
                scaledBitmap = created
                created
            } else {
                source
            }

            val stream = ByteArrayOutputStream()
            outBitmap.compress(Bitmap.CompressFormat.JPEG, 82, stream)
            val bytes = stream.toByteArray()
            if (bytes.isEmpty()) return null

            val tmpFile = File(cacheDir, "$cacheKey.tmp")
            tmpFile.writeBytes(bytes)
            if (!tmpFile.renameTo(cacheFile)) {
                cacheFile.writeBytes(bytes)
                tmpFile.delete()
            }
            pruneThumbCache(cacheDir)
            bytes
        } catch (_: Exception) {
            null
        } finally {
            if (scaledBitmap != null && scaledBitmap !== bitmap) {
                scaledBitmap.recycle()
            }
            bitmap?.recycle()
            try {
                retriever.release()
            } catch (_: Exception) {
                // Ignore release errors
            }
        }
    }

    private fun pruneThumbCache(cacheDir: File) {
        try {
            val files = cacheDir.listFiles { file ->
                file.isFile && file.name.endsWith(".jpg")
            } ?: return
            var totalBytes = files.sumOf { it.length() }
            if (files.size <= MAX_THUMB_FILES && totalBytes <= MAX_THUMB_BYTES) return
            val sorted = files.sortedBy { it.lastModified() }
            var remainingCount = files.size
            for (file in sorted) {
                if (remainingCount <= MAX_THUMB_FILES && totalBytes <= MAX_THUMB_BYTES) break
                val len = file.length()
                if (file.delete()) {
                    remainingCount--
                    totalBytes -= len
                }
            }
        } catch (_: Exception) {
            // Ignore cleanup errors
        }
    }

    private fun sha256Hex(input: String): String {
        val digest = MessageDigest.getInstance("SHA-256").digest(input.toByteArray(Charsets.UTF_8))
        return digest.joinToString("") { "%02x".format(it) }
    }

    override fun onDestroy() {
        mainHandler.removeCallbacksAndMessages(null)
        if (thumbnailExecutorInitialized) {
            thumbnailExecutor.shutdownNow()
        }
        super.onDestroy()
    }
}
