package com.teen.mywatchlist

/**
 * Storage target selected by Android API level:
 * - API 29+ (Android 10+): Scoped Storage via MediaStore (no runtime storage permission).
 * - API <= 28 (Android 9 and older): legacy public Downloads / Pictures directories.
 */
enum class StorageTarget {
    MEDIA_STORE,
    LEGACY_PUBLIC_DIR,
}

data class ResolvedMediaFile(
    val fileName: String,
    val mimeType: String,
)

/**
 * Pure Kotlin helpers for MediaStore / public directory file saving (filename sanitization,
 * MIME inference, extension normalization, and API-level storage branching).
 *
 * Kept free of Android framework imports so it is directly testable with plain JVM JUnit 4.
 */
object MediaStoreHelpers {
    const val SCOPED_STORAGE_SDK_INT = 29
    const val MAX_FILE_NAME_LENGTH = 200

    private val ILLEGAL_CHARS = Regex("""[<>:"/\\|?*\u0000-\u001F\u007F]""")
    private val IMAGE_EXTENSIONS = setOf("png", "jpg", "jpeg", "webp", "gif")

    fun selectStorageTarget(sdkInt: Int): StorageTarget =
        if (sdkInt >= SCOPED_STORAGE_SDK_INT) {
            StorageTarget.MEDIA_STORE
        } else {
            StorageTarget.LEGACY_PUBLIC_DIR
        }

    /**
     * Strips path segments, control/illegal filesystem characters, and leading dots so
     * caller-supplied names cannot traverse directories or fail MediaStore validation.
     */
    fun sanitizeFileName(rawName: String, defaultBase: String = "file"): String {
        val baseSegment = rawName.trim().replace('\\', '/').substringAfterLast('/')
        val replaced = ILLEGAL_CHARS.replace(baseSegment, "_")
        val stripped = replaced.trimStart('.').trim()
        if (stripped.isEmpty()) return defaultBase
        if (stripped.length <= MAX_FILE_NAME_LENGTH) return stripped

        val dotIndex = stripped.lastIndexOf('.')
        if (dotIndex > 0 && stripped.length - dotIndex <= 11) {
            val ext = stripped.substring(dotIndex)
            val stemLimit = (MAX_FILE_NAME_LENGTH - ext.length).coerceAtLeast(1)
            return stripped.substring(0, stemLimit) + ext
        }
        return stripped.substring(0, MAX_FILE_NAME_LENGTH)
    }

    /**
     * Sanitizes an optional relative subfolder path (e.g. `"MyWatchList"`), dropping empty,
     * `"."`, and `".."` segments. Returns `null` if no valid segments remain.
     */
    fun sanitizeSubfolder(rawSubfolder: String?): String? {
        if (rawSubfolder.isNullOrBlank()) return null
        val segments = rawSubfolder
            .replace('\\', '/')
            .split('/')
            .mapNotNull { raw ->
                val trimmed = raw.trim()
                if (trimmed.isEmpty() || trimmed == "." || trimmed == "..") {
                    null
                } else {
                    ILLEGAL_CHARS.replace(trimmed, "_").trimStart('.').trim()
                        .takeIf(String::isNotEmpty)
                }
            }
        return if (segments.isEmpty()) null else segments.joinToString("/")
    }

    /**
     * Builds the MediaStore `RELATIVE_PATH` from a top-level public directory (e.g.
     * `Environment.DIRECTORY_DOWNLOADS`) and an optional subfolder.
     */
    fun buildRelativePath(baseDirectory: String, subfolder: String?): String {
        val cleanBase = baseDirectory.trim().trim('/', '\\')
        val cleanSub = sanitizeSubfolder(subfolder)
        return if (cleanSub == null) cleanBase else "$cleanBase/$cleanSub"
    }

    /**
     * Resolves an image MIME type from [requestedMimeType] (when a valid image MIME type) or the
     * extension of [fileName], defaulting to `image/png`.
     */
    fun resolveImageMimeType(fileName: String, requestedMimeType: String? = null): String {
        val requested = requestedMimeType?.trim()?.lowercase()
        if (!requested.isNullOrEmpty() && requested.startsWith("image/") && requested.length > 6) {
            return if (requested == "image/jpg") "image/jpeg" else requested
        }
        return when (extensionOf(fileName)) {
            "jpg", "jpeg" -> "image/jpeg"
            "webp" -> "image/webp"
            "gif" -> "image/gif"
            "png" -> "image/png"
            else -> "image/png"
        }
    }

    /**
     * Sanitizes an image filename, resolves its MIME type, and appends a matching image
     * extension when the filename does not already carry one.
     */
    fun resolveImageFile(rawName: String, requestedMimeType: String? = null): ResolvedMediaFile {
        val sanitized = sanitizeFileName(rawName, defaultBase = "image")
        val mimeType = resolveImageMimeType(sanitized, requestedMimeType)
        val ext = extensionOf(sanitized)
        val fileName = if (ext != null && ext in IMAGE_EXTENSIONS) {
            sanitized
        } else {
            "$sanitized.${extensionForImageMime(mimeType)}"
        }
        return ResolvedMediaFile(fileName = fileName, mimeType = mimeType)
    }

    /**
     * Resolves a download file MIME type from [requestedMimeType] (when containing `/`) or
     * the extension of [fileName], defaulting to `application/octet-stream`.
     */
    fun resolveDownloadMimeType(fileName: String, requestedMimeType: String? = null): String {
        val requested = requestedMimeType?.trim()?.lowercase()
        if (!requested.isNullOrEmpty() && requested.contains('/')) {
            return requested
        }
        return when (extensionOf(fileName)) {
            "json" -> "application/json"
            "ics" -> "text/calendar"
            "xml" -> "application/xml"
            "txt" -> "text/plain"
            "csv" -> "text/csv"
            "png" -> "image/png"
            "jpg", "jpeg" -> "image/jpeg"
            "webp" -> "image/webp"
            "gif" -> "image/gif"
            "pdf" -> "application/pdf"
            "zip" -> "application/zip"
            else -> "application/octet-stream"
        }
    }

    /**
     * Sanitizes a download filename and resolves its MIME type.
     */
    fun resolveDownloadFile(rawName: String, requestedMimeType: String? = null): ResolvedMediaFile {
        val sanitized = sanitizeFileName(rawName, defaultBase = "download")
        val mimeType = resolveDownloadMimeType(sanitized, requestedMimeType)
        return ResolvedMediaFile(fileName = sanitized, mimeType = mimeType)
    }

    private fun extensionOf(fileName: String): String? {
        val dot = fileName.lastIndexOf('.')
        if (dot <= 0 || dot == fileName.lastIndex) return null
        return fileName.substring(dot + 1).lowercase()
    }

    private fun extensionForImageMime(mimeType: String): String =
        when (mimeType.lowercase()) {
            "image/jpeg" -> "jpg"
            "image/webp" -> "webp"
            "image/gif" -> "gif"
            else -> "png"
        }
}
