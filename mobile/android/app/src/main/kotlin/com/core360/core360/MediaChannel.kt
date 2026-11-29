package com.core360.core360

import android.app.Activity
import android.app.RecoverableSecurityException
import android.content.ContentUris
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import android.media.AudioManager
import android.media.ExifInterface
import android.graphics.Matrix
import android.net.Uri
import android.os.CancellationSignal
import android.os.Bundle
import android.os.Build
import android.provider.MediaStore
import android.util.Size
import android.view.WindowManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors
import java.util.concurrent.ConcurrentHashMap

/** Reads MediaStore in place. No paths, copies, persistent thumbnails or network access. */
class MediaChannel(private val activity: Activity, messenger: BinaryMessenger) {
    private val workers = Executors.newFixedThreadPool(Runtime.getRuntime().availableProcessors().coerceIn(2, 4))
    private val cancellations = ConcurrentHashMap<Int, CancellationSignal>()
    private var pendingDelete: MethodChannel.Result? = null
    private var pendingUri: Uri? = null
    private var retryDelete = false
    @Volatile private var thumbnailCodec: Bitmap.CompressFormat? = null
    private val codecLock = Any()
    private val resolver get() = activity.contentResolver

    init {
        MethodChannel(messenger, "core360/media").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "sdk" -> result.success(Build.VERSION.SDK_INT)
                    "mobileData" -> {
                        val manager = activity.getSystemService(android.content.Context.CONNECTIVITY_SERVICE) as android.net.ConnectivityManager
                        val caps = manager.getNetworkCapabilities(manager.activeNetwork)
                        result.success(caps?.hasTransport(android.net.NetworkCapabilities.TRANSPORT_CELLULAR) == true)
                    }
                    "openOnline" -> {
                        val uri = Uri.parse(call.argument<String>("url")!!)
                        require(uri.scheme == "https" && !uri.host.isNullOrBlank() && uri.userInfo == null)
                        activity.startActivity(Intent(Intent.ACTION_VIEW, uri))
                        result.success(null)
                    }
                    "query" -> work(result) { query(call.argument<String>("kind")!!,
                        (call.argument<Int>("offset") ?: 0).coerceAtLeast(0),
                        (call.argument<Int>("limit") ?: 120).coerceIn(1, 500)) }
                    "signature" -> work(result) { signature(call.argument<String>("kind")!!) }
                    "image" -> {
                        val id = call.argument<Int>("requestId")
                        val signal = CancellationSignal()
                        if (id != null) cancellations[id] = signal
                        work(result) {
                            try {
                                signal.throwIfCanceled()
                                image(mediaUri(call.argument<String>("uri")!!), call.argument<Boolean>("full") == true,
                                    (call.argument<Int>("size") ?: 320).coerceIn(64, 1024), signal)
                            } finally { if (id != null) cancellations.remove(id) }
                        }
                    }
                    "cancel" -> {
                        call.argument<Int>("requestId")?.let { cancellations[it]?.cancel() }
                        result.success(null)
                    }
                    "delete" -> delete(mediaUri(call.argument<String>("uri")!!), result)
                    "share" -> {
                        val uri = mediaUri(call.argument<String>("uri")!!)
                        val intent = Intent(Intent.ACTION_SEND).apply {
                            type = resolver.getType(uri) ?: "image/*"
                            putExtra(Intent.EXTRA_STREAM, uri)
                            clipData = android.content.ClipData.newRawUri("Photo", uri)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        activity.startActivity(Intent.createChooser(intent, "Share photo"))
                        result.success(null)
                    }
                    "screen" -> {
                        if (call.argument<Boolean>("on") == true) activity.window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        else activity.window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        result.success(null)
                    }
                    "levels" -> {
                        val audio = activity.getSystemService(Activity.AUDIO_SERVICE) as AudioManager
                        result.success(mapOf("volume" to audio.getStreamVolume(AudioManager.STREAM_MUSIC).toDouble() / audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC),
                            "brightness" to activity.window.attributes.screenBrightness.takeIf { it >= 0 }?.toDouble().let { it ?: 0.5 }))
                    }
                    "adjust" -> {
                        call.argument<Double>("brightness")?.let { value ->
                            activity.window.attributes = activity.window.attributes.apply { screenBrightness = value.toFloat().coerceIn(0.01f, 1f) }
                        }
                        call.argument<Double>("volume")?.let { value ->
                            val audio = activity.getSystemService(Activity.AUDIO_SERVICE) as AudioManager
                            audio.setStreamVolume(AudioManager.STREAM_MUSIC, (value.coerceIn(0.0, 1.0) * audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)).toInt(), 0)
                        }
                        result.success(null)
                    }
                    "reset" -> {
                        activity.window.attributes = activity.window.attributes.apply { screenBrightness = -1f }
                        activity.window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (_: Exception) { result.error("media", "Media access failed. Check permissions or refresh the library.", null) }
        }
    }

    private fun mediaUri(raw: String): Uri = Uri.parse(raw).also {
        require(it.scheme == "content" && it.authority == "media")
    }

    private fun work(result: MethodChannel.Result, block: () -> Any?) {
        workers.execute {
            try {
                val value = block()
                activity.runOnUiThread { result.success(value) }
            } catch (_: Exception) {
                activity.runOnUiThread { result.error("media", "Media unavailable. Check permissions or refresh the library.", null) }
            }
        }
    }

    private fun base(kind: String): Uri = when (kind) {
            "photos" -> MediaStore.Images.Media.EXTERNAL_CONTENT_URI
            "videos" -> MediaStore.Video.Media.EXTERNAL_CONTENT_URI
            "music" -> MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
            else -> error("Unknown kind")
        }

    private fun signature(kind: String): String {
        val base = base(kind)
        if (Build.VERSION.SDK_INT >= 30) {
            val generation = MediaStore.getExternalVolumeNames(activity).sorted().joinToString(";") { volume ->
                "$volume:${MediaStore.getVersion(activity, volume)}:${MediaStore.getGeneration(activity, volume)}"
            }
            // Selected-photo grants can change without a MediaStore generation change.
            val permission = if (kind == "photos") android.Manifest.permission.READ_MEDIA_IMAGES else android.Manifest.permission.READ_MEDIA_VIDEO
            if (Build.VERSION.SDK_INT >= 34 && kind != "music" && activity.checkSelfPermission(permission) != android.content.pm.PackageManager.PERMISSION_GRANTED) {
                val visible = resolver.query(base, arrayOf("_id"), null, null, "_id ASC")?.use { c ->
                    var hash = 1L
                    while (c.moveToNext()) hash = 31 * hash + c.getLong(0)
                    "${c.count}:$hash"
                } ?: "0:0"
                return "$generation:$visible"
            }
            return generation
        }
        return resolver.query(base, arrayOf("date_added"), null, null, "date_added DESC")?.use {
            if (it.moveToFirst()) "${it.count}:${it.getLong(0)}" else "0:0"
        } ?: "0:0"
    }

    private fun query(kind: String, offset: Int, limit: Int): List<Map<String, Any?>> {
        val base = base(kind)
        val columns = mutableListOf("_id", "_display_name", "date_added", "_size")
        if (kind != "photos") columns.add("duration")
        if (kind == "music") columns.addAll(listOf("title", "artist", "album", "album_id",
            if (Build.VERSION.SDK_INT >= 29) "relative_path" else "_data"))
        else columns.addAll(listOf("bucket_id", "bucket_display_name"))
        val rows = mutableListOf<Map<String, Any?>>()
        var cursor = if (Build.VERSION.SDK_INT >= 26) {
            val args = Bundle().apply {
                putString(android.content.ContentResolver.QUERY_ARG_SQL_SORT_ORDER, "date_added DESC, _id DESC")
                putInt(android.content.ContentResolver.QUERY_ARG_LIMIT, limit)
                putInt(android.content.ContentResolver.QUERY_ARG_OFFSET, offset)
            }
            resolver.query(base, columns.toTypedArray(), args, null)
        } else resolver.query(base, columns.toTypedArray(), null, null, "date_added DESC, _id DESC")
        // Providers must explicitly declare offset support. Fall back to an
        // unbounded cursor (not an unbounded platform message) if they do not.
        val honored = if (Build.VERSION.SDK_INT >= 26)
            cursor?.extras?.getStringArray(android.content.ContentResolver.EXTRA_HONORED_ARGS)?.contains(android.content.ContentResolver.QUERY_ARG_OFFSET) == true
            else false
        if (!honored && Build.VERSION.SDK_INT >= 26) {
            cursor?.close()
            cursor = resolver.query(base, columns.toTypedArray(), null, null, "date_added DESC, _id DESC")
        }
        cursor?.use { c ->
            if (!honored) c.moveToPosition(offset - 1)
            fun str(name: String) = c.getString(c.getColumnIndexOrThrow(name)) ?: ""
            fun num(name: String) = c.getLong(c.getColumnIndexOrThrow(name))
            while (rows.size < limit && c.moveToNext()) {
                val uri = ContentUris.withAppendedId(base, num("_id")).toString()
                val folder = if (kind == "music") musicFolder(Build.VERSION.SDK_INT,
                    if (Build.VERSION.SDK_INT >= 29) str("relative_path") else null,
                    if (Build.VERSION.SDK_INT < 29) str("_data") else null) else "" to ""
                rows.add(mapOf("id" to uri, "kind" to kind, "name" to str("_display_name"),
                    "added" to num("date_added"), "size" to num("_size"), "duration" to if (kind == "photos") 0L else num("duration"),
                    "title" to if (kind == "music") str("title") else str("_display_name"),
                    "artist" to if (kind == "music") str("artist") else "",
                    "folderId" to folder.first, "folderName" to folder.second,
                    "album" to if (kind == "music") str("album") else str("bucket_display_name"),
                    "albumId" to if (kind == "music") str("album_id") else str("bucket_id"),
                    "art" to if (kind == "music") "content://media/external/audio/albumart/${num("album_id")}" else uri))
            }
        }
        return rows
    }

    @Suppress("DEPRECATION")
    private fun image(uri: Uri, full: Boolean, size: Int, signal: CancellationSignal): ByteArray? {
        val bitmap: Bitmap = if (Build.VERSION.SDK_INT >= 29 && !full && !uri.toString().contains("/albumart/")) {
            resolver.loadThumbnail(uri, Size(size, size), signal)
        } else if (Build.VERSION.SDK_INT >= 28 && !uri.toString().contains("/video/")) {
            ImageDecoder.decodeBitmap(ImageDecoder.createSource(resolver, uri)) { decoder, info, _ ->
                val limit = if (full) 4096 else size
                decoder.setTargetSampleSize(mediaSampleSize(info.size.width, info.size.height, limit))
            }
        } else if (uri.toString().contains("/video/")) {
            MediaStore.Video.Thumbnails.getThumbnail(resolver, ContentUris.parseId(uri), MediaStore.Video.Thumbnails.MINI_KIND, null) ?: return null
        } else {
            resolver.openFileDescriptor(uri, "r")?.use { fd ->
                val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeFileDescriptor(fd.fileDescriptor, null, bounds)
                val options = BitmapFactory.Options().apply { inSampleSize = mediaSampleSize(bounds.outWidth, bounds.outHeight, if (full) 4096 else size) }
                val decoded = BitmapFactory.decodeFileDescriptor(fd.fileDescriptor, null, options) ?: return null
                val rotation = try { ExifInterface(fd.fileDescriptor).getAttributeInt(ExifInterface.TAG_ORIENTATION, 1) } catch (_: Exception) { 1 }
                val matrix = Matrix().apply {
                    when (rotation) {
                        2 -> setScale(-1f, 1f)
                        3 -> setRotate(180f)
                        4 -> setScale(1f, -1f)
                        5 -> { setRotate(90f); postScale(-1f, 1f) }
                        6 -> setRotate(90f)
                        7 -> { setRotate(270f); postScale(-1f, 1f) }
                        8 -> setRotate(270f)
                    }
                }
                Bitmap.createBitmap(decoded, 0, 0, decoded.width, decoded.height, matrix, true).also { if (it !== decoded) decoded.recycle() }
            } ?: return null
        }
        if (signal.isCanceled) { bitmap.recycle(); return null }
        try {
            fun encode(format: Bitmap.CompressFormat, quality: Int): ByteArray = ByteArrayOutputStream().use { out ->
                bitmap.compress(format, quality, out)
                out.toByteArray()
            }
            if (full) return encode(Bitmap.CompressFormat.JPEG, 92)
            // Benchmark on the actual device once per process, with the same bitmap.
            // No names, ids, paths or bytes are logged or persisted.
            if (thumbnailCodec == null) synchronized(codecLock) {
                if (thumbnailCodec == null) {
                    val start = System.nanoTime()
                    val jpeg = encode(Bitmap.CompressFormat.JPEG, 80)
                    val jpegNs = System.nanoTime() - start
                    val webpStart = System.nanoTime()
                    val webp = encode(Bitmap.CompressFormat.WEBP, 75)
                    val webpNs = System.nanoTime() - webpStart
                    thumbnailCodec = if (webpNs < jpegNs) Bitmap.CompressFormat.WEBP else Bitmap.CompressFormat.JPEG
                    if (BuildConfig.DEBUG) android.util.Log.d("Core360Media", "Thumbnail codec benchmark: JPEG80 ${jpegNs / 1000}us; WebP75 ${webpNs / 1000}us")
                    return if (webpNs < jpegNs) webp else jpeg
                }
            }
            val format = thumbnailCodec!!
            return encode(format, if (format == Bitmap.CompressFormat.JPEG) 80 else 75)
        } finally { bitmap.recycle() }
    }

    @Suppress("DEPRECATION")
    private fun delete(uri: Uri, result: MethodChannel.Result) {
        if (pendingDelete != null) { result.error("busy", "A deletion is already awaiting confirmation.", null); return }
        try {
            if (Build.VERSION.SDK_INT >= 30) {
                pendingDelete = result
                pendingUri = uri
                retryDelete = false
                activity.startIntentSenderForResult(MediaStore.createDeleteRequest(resolver, listOf(uri)).intentSender, 7410, null, 0, 0, 0)
            } else result.success(resolver.delete(uri, null, null) > 0)
        } catch (e: Exception) {
            if (Build.VERSION.SDK_INT == 29 && e is RecoverableSecurityException) {
                pendingDelete = result
                pendingUri = uri
                retryDelete = true
                activity.startIntentSenderForResult(e.userAction.actionIntent.intentSender, 7410, null, 0, 0, 0)
            } else {
                pendingDelete = null
                pendingUri = null
                result.error("delete", "Photo could not be deleted. Check storage permission.", null)
            }
        }
    }

    fun onActivityResult(request: Int, result: Int) {
        if (request != 7410) return
        val callback = pendingDelete ?: return
        try { callback.success(result == Activity.RESULT_OK && (!retryDelete || resolver.delete(pendingUri!!, null, null) > 0)) }
        catch (_: Exception) { callback.error("delete", "Photo could not be deleted.", null) }
        pendingDelete = null
        pendingUri = null
    }

    fun dispose() {
        cancellations.values.forEach { it.cancel() }
        cancellations.clear()
        workers.shutdown()
        pendingDelete?.success(false)
        pendingDelete = null
    }
}
