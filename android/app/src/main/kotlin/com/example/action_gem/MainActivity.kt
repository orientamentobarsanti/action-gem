package com.orientabarsanti.action_gem

import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

class MainActivity : FlutterActivity() {
    private val fileDownloaderChannel = "com.orientabarsanti.action_gem/file_downloader"
    private val externalUrlChannel = "com.orientabarsanti.action_gem/external_url"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, externalUrlChannel)
            .setMethodCallHandler { call, result ->
                if (call.method == "openUrl") {
                    val rawUrl = call.argument<String>("url")?.trim() ?: ""
                    val uri = Uri.parse(rawUrl)
                    if (uri.scheme != "https" && uri.scheme != "http") {
                        result.error("INVALID_URL", "Schema URL non supportato.", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val intent = Intent(Intent.ACTION_VIEW, uri).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error(
                            "URL_OPEN_FAILED",
                            e.localizedMessage ?: "Impossibile aprire il link nel browser.",
                            null
                        )
                    }
                } else {
                    result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, fileDownloaderChannel)
            .setMethodCallHandler { call, result ->
                if (call.method == "saveToDownloads") {
                    val rawName = call.argument<String>("fileName") ?: "file.txt"
                    val content = call.argument<String>("content") ?: ""
                    val mimeType = call.argument<String>("mimeType") ?: "text/plain"
                    val fileName = rawName.substringAfterLast('/').substringAfterLast('\\')
                        .ifBlank { "file.txt" }

                    try {
                        val savedLocation = saveTextToDownloads(fileName, content, mimeType)
                        result.success(savedLocation)
                    } catch (e: Exception) {
                        result.error(
                            "DOWNLOAD_SAVE_FAILED",
                            e.localizedMessage ?: "Impossibile salvare in Download.",
                            null
                        )
                    }
                } else {
                    result.notImplemented()
                }
            }
    }

    private fun saveTextToDownloads(
        fileName: String,
        content: String,
        mimeType: String
    ): String {
        val bytes = content.toByteArray(Charsets.UTF_8)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = applicationContext.contentResolver
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, fileName)
                put(MediaStore.Downloads.MIME_TYPE, mimeType)
                put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                put(MediaStore.Downloads.IS_PENDING, 1)
            }

            val collection = MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
            val uri = resolver.insert(collection, values)
                ?: throw IllegalStateException("MediaStore non ha restituito un URI valido.")

            try {
                resolver.openOutputStream(uri)?.use { out ->
                    out.write(bytes)
                    out.flush()
                } ?: throw IllegalStateException("Impossibile aprire lo stream di scrittura.")

                val doneValues = ContentValues().apply {
                    put(MediaStore.Downloads.IS_PENDING, 0)
                }
                resolver.update(uri, doneValues, null, null)
            } catch (e: Exception) {
                resolver.delete(uri, null, null)
                throw e
            }

            return "Download/$fileName"
        }

        @Suppress("DEPRECATION")
        val downloadsDir = Environment.getExternalStoragePublicDirectory(
            Environment.DIRECTORY_DOWNLOADS
        )
        if (!downloadsDir.exists() && !downloadsDir.mkdirs()) {
            throw IllegalStateException("Impossibile accedere alla cartella Download.")
        }

        val targetFile = resolveUniqueFile(downloadsDir, fileName)
        FileOutputStream(targetFile).use { out ->
            out.write(bytes)
            out.flush()
        }
        return targetFile.absolutePath
    }

    private fun resolveUniqueFile(dir: File, fileName: String): File {
        val candidate = File(dir, fileName)
        if (!candidate.exists()) return candidate

        val dot = fileName.lastIndexOf('.')
        val base = if (dot > 0) fileName.substring(0, dot) else fileName
        val ext = if (dot > 0) fileName.substring(dot) else ""

        var index = 1
        while (index < 1000) {
            val next = File(dir, "$base ($index)$ext")
            if (!next.exists()) return next
            index++
        }
        return candidate
    }
}
