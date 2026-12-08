package com.yjlee.well_spent_log

import android.content.ActivityNotFoundException
import android.content.ContentUris
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.provider.MediaStore.MediaColumns
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File

class MainActivity : FlutterFragmentActivity() {
    private val backupFolder = "${Environment.DIRECTORY_DOWNLOADS}/잘쓸결심"
    private val autoName = Regex("""자동백업_\d{4}(0[1-9]|1[0-2])(?: \(\d+\))?\.json""")
    private val safetyName = Regex("""복원전_백업_\d{8}_\d{6}(?: \(\d+\))?\.json""")
    private val backupMime = "application/json"

    override fun onCreate(savedInstanceState: Bundle?) {
        // Keep financial amounts and memos out of screenshots and Recents previews.
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(
            messenger,
            "well_spent_log/backup_files",
            StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue()
        ).setMethodCallHandler { call, result ->
            try {
                val modern = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q
                when (call.method) {
                    "location" -> result.success(backupLocation())
                    "save" -> {
                        val name = requireNotNull(call.argument<String>("name"))
                        val bytes = requireNotNull(call.argument<ByteArray>("bytes"))
                        require(autoName.matches(name) || safetyName.matches(name))
                        result.success(
                            if (modern) saveDownload(name, bytes) else saveLegacy(name, bytes)
                        )
                    }
                    "list", "listSafety" -> {
                        val pattern = if (call.method == "listSafety") safetyName else autoName
                        result.success(if (modern) backupDownloads(pattern) else legacyFiles(pattern))
                    }
                    "delete", "deleteSafety" -> {
                        val pattern = if (call.method == "deleteSafety") safetyName else autoName
                        val id = requireNotNull(call.argument<String>("id"))
                        if (modern) {
                            val row = backupDownloads(pattern).firstOrNull { it["id"] == id }
                            if (row != null) {
                                check(contentResolver.delete(downloadUri(id.toLong()), null, null) == 1)
                            }
                        } else if (legacyFiles(pattern).any { it["id"] == id }) {
                            check(File(legacyDirectory(), id).delete())
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (_: Exception) {
                result.error("backup_storage_failed", "Backup storage operation failed.", null)
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "well_spent_log/notification_settings"
        ).setMethodCallHandler { call, result ->
            if (call.method != "open") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
            } else {
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                    .setData(Uri.fromParts("package", packageName, null))
            }
            try {
                startActivity(intent)
                result.success(null)
            } catch (error: ActivityNotFoundException) {
                result.error("settings_unavailable", error.message, null)
            }
        }
    }

    private fun backupLocation(): String =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) "$backupFolder 폴더"
        else "앱 전용 저장 공간 (Android/data/$packageName/files/잘쓸결심, 앱 삭제 시 함께 삭제돼요)"

    @android.annotation.TargetApi(Build.VERSION_CODES.Q)
    private fun downloads() = MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)

    private fun downloadUri(id: Long): Uri = ContentUris.withAppendedId(downloads(), id)

    @android.annotation.TargetApi(Build.VERSION_CODES.Q)
    private fun saveDownload(name: String, bytes: ByteArray): String {
        val values = ContentValues().apply {
            put(MediaColumns.DISPLAY_NAME, name)
            put(MediaColumns.RELATIVE_PATH, "$backupFolder/")
            put(MediaColumns.MIME_TYPE, backupMime)
            put(MediaColumns.IS_PENDING, 1)
        }
        val uri = checkNotNull(contentResolver.insert(downloads(), values))
        try {
            checkNotNull(contentResolver.openOutputStream(uri)).use { it.write(bytes) }
            val published = ContentValues().apply { put(MediaColumns.IS_PENDING, 0) }
            check(contentResolver.update(uri, published, null, null) == 1)
            val actualName = checkNotNull(
                contentResolver.query(uri, arrayOf(MediaColumns.DISPLAY_NAME), null, null, null)
                    ?.use { if (it.moveToFirst()) it.getString(0) else null }
            )
            return "$backupFolder/$actualName"
        } catch (error: Exception) {
            runCatching { contentResolver.delete(uri, null, null) }
            throw error
        }
    }

    @android.annotation.TargetApi(Build.VERSION_CODES.Q)
    private fun backupDownloads(pattern: Regex): List<Map<String, String>> {
        val projection = arrayOf(MediaColumns._ID, MediaColumns.DISPLAY_NAME, MediaColumns.OWNER_PACKAGE_NAME)
        return checkNotNull(contentResolver.query(
            downloads(), projection,
            "${MediaColumns.RELATIVE_PATH} = ? AND ${MediaColumns.MIME_TYPE} = ? AND ${MediaColumns.IS_PENDING} = 0",
            arrayOf("$backupFolder/", backupMime),
            "${MediaColumns._ID} DESC"
        )).use { cursor ->
            buildList {
                while (cursor.moveToNext()) {
                    val name = cursor.getString(1)
                    if (cursor.getString(2) == packageName && pattern.matches(name)) {
                        add(mapOf("id" to cursor.getLong(0).toString(), "name" to name))
                    }
                }
            }
        }
    }

    // Android 7–9 uses app-specific external storage without a storage
    // permission. Android removes this directory when the app is uninstalled.
    private fun legacyDirectory(): File =
        File(checkNotNull(getExternalFilesDir(null)), "잘쓸결심")

    private fun saveLegacy(name: String, bytes: ByteArray): String {
        val directory = legacyDirectory()
        check(directory.isDirectory || directory.mkdirs())
        var file = File(directory, name)
        var suffix = 0
        while (!file.createNewFile()) {
            suffix++
            file = File(directory, "${name.removeSuffix(".json")} ($suffix).json")
        }
        try {
            file.outputStream().use {
                it.write(bytes)
                it.fd.sync()
            }
        } catch (error: Exception) {
            file.delete()
            throw error
        }
        return "Android/data/$packageName/files/잘쓸결심/${file.name}"
    }

    private fun legacyFiles(pattern: Regex): List<Map<String, String>> {
        val directory = legacyDirectory()
        if (!directory.exists()) return emptyList()
        return checkNotNull(directory.listFiles())
            .filter { it.isFile && pattern.matches(it.name) }
            .sortedByDescending { it.lastModified() }
            .map { mapOf("id" to it.name, "name" to it.name) }
    }
}
