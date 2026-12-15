package com.hofang42.ourney

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.Process
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/** Main-thread offer state. One temporary URI grant belongs to one explicit editor flow. */
internal class DevImageShare(private val context: Context) {
    private data class Offer(val id: Long, val uri: Uri, val received: Long)
    private var nextId = 0L
    private var current: Offer? = null
    private var reading = false
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    var channel: MethodChannel? = null

    // FlutterActivity treats any data URI as a navigation request. In SEND it
    // may only be carrying the temporary image grant, including on redelivery.
    fun forFlutter(intent: Intent, restored: Boolean = false): Intent {
        if (intent.action != Intent.ACTION_SEND ||
            intent.component?.className != "com.hofang42.ourney.DevShareImage"
        ) return intent
        if (!restored) receive(intent)
        return Intent(Intent.ACTION_MAIN).setComponent(intent.component)
    }

    @Suppress("DEPRECATION")
    private fun receive(intent: Intent) {
        if (intent.type?.startsWith("image/") != true ||
            intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0 ||
            intent.flags and Intent.FLAG_GRANT_READ_URI_PERMISSION == 0 ||
            current != null
        ) return
        val uri = try {
            val extra = intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM) ?: return
            val clip = intent.clipData
            if (clip != null && (clip.itemCount != 1 || clip.getItemAt(0).uri != extra)) return
            extra
        } catch (_: RuntimeException) {
            return
        }
        if (uri.scheme != "content" || uri.authority.isNullOrEmpty() ||
            context.checkUriPermission(uri, Process.myPid(), Process.myUid(),
                Intent.FLAG_GRANT_READ_URI_PERMISSION) != PackageManager.PERMISSION_GRANTED
        ) return
        current = Offer(++nextId, uri, System.currentTimeMillis())
        channel?.invokeMethod("available", null)
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        val offer = current
        when (call.method) {
            "peek" -> result.success(offer?.let { mapOf("id" to it.id, "received" to it.received) })
            "release" -> {
                if ((call.arguments as? Number)?.toLong() == offer?.id) current = null
                result.success(null)
            }
            "read" -> {
                if (offer == null || reading || (call.arguments as? Number)?.toLong() != offer.id) {
                    result.success(null)
                    return
                }
                reading = true
                worker.execute {
                    val file = copyImage(offer.uri)
                    main.post {
                        reading = false
                        if (current != offer || channel == null) {
                            file?.delete()
                            result.success(null)
                        } else {
                            result.success(file?.absolutePath)
                        }
                    }
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun copyImage(uri: Uri): File? {
        var created: File? = null
        var valid = false
        try {
            val source = context.contentResolver.openInputStream(uri) ?: return null
            source.use { input ->
                val target = File.createTempFile("dev-share-", ".image", context.cacheDir)
                created = target
                target.outputStream().use { output ->
                    val block = ByteArray(64 * 1024)
                    var total = 0L
                    while (true) {
                        val count = input.read(block)
                        if (count < 0) break
                        total += count
                        if (total > 32L * 1024 * 1024) return null
                        output.write(block, 0, count)
                    }
                }
                val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeFile(target.path, bounds)
                if (bounds.outWidth <= 0 || bounds.outHeight <= 0 ||
                    bounds.outWidth.toLong() * bounds.outHeight > 64_000_000L) return null
                val sample = BitmapFactory.Options().apply {
                    while (maxOf(bounds.outWidth, bounds.outHeight) / inSampleSize.coerceAtLeast(1) > 1024) {
                        inSampleSize = inSampleSize.coerceAtLeast(1) * 2
                    }
                }
                val decoded = BitmapFactory.decodeFile(target.path, sample) ?: return null
                decoded.recycle()
                valid = true
                return target
            }
        } catch (_: Exception) {
            return null
        } finally {
            if (!valid) created?.delete()
        }
    }

    fun close() {
        current = null
        channel?.setMethodCallHandler(null)
        channel = null
        worker.shutdown()
    }
}
