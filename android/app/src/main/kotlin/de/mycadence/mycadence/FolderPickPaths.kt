package de.mycadence.mycadence

/**
 * Maps a folder picked in Android's system folder picker to a readable folder
 * path. Kept free of Android APIs so it runs in JVM unit tests.
 */
internal object FolderPickPaths {
    const val EXTERNAL_STORAGE_AUTHORITY = "com.android.externalstorage.documents"
    const val DOWNLOADS_AUTHORITY = "com.android.providers.downloads.documents"
    private const val RAW_PREFIX = "raw:"

    sealed interface Result {
        /** A folder MyCadence can scan. */
        data class Folder(val path: String) : Result

        /** The top of the internal storage or an SD card. */
        data class Root(val path: String) : Result

        /** No readable folder on this device, for example a cloud folder. */
        data object Unsupported : Result
    }

    /**
     * Maps a picked document tree to a folder path.
     *
     * [docId] is the tree document id reported by [authority]. Local storage
     * folders come from the external storage provider (`primary:Music/Rock`
     * for the internal storage, `<card id>:Music` for an SD card). The
     * download provider uses `raw:/...` paths and `downloads` for the Download
     * folder; `msd:<id>` (a single download) is not a folder. Other providers,
     * such as cloud drives, have no readable path.
     *
     * [externalStorage] is the internal storage directory, [downloads] the
     * public Download directory, [volumeRoot] the mount point of a storage
     * volume id and [isDirectory] tells whether a path is an existing folder.
     */
    fun resolve(
        authority: String?,
        docId: String?,
        externalStorage: String,
        downloads: String?,
        volumeRoot: (String) -> String? = { null },
        isDirectory: (String) -> Boolean,
    ): Result {
        if (docId.isNullOrEmpty()) return Result.Unsupported
        val fullPath = when {
            docId.startsWith(RAW_PREFIX) ->
                docId.substring(RAW_PREFIX.length).trimEnd('/')
            authority == EXTERNAL_STORAGE_AUTHORITY -> {
                val colon = docId.indexOf(':')
                if (colon <= 0) return Result.Unsupported
                val volume = docId.substring(0, colon)
                val relative = docId.substring(colon + 1).trim('/')
                val base = if (volume.equals("primary", ignoreCase = true)) {
                    externalStorage
                } else {
                    volumeRoot(volume) ?: return Result.Unsupported
                }
                val root = base.trimEnd('/')
                if (root.isEmpty()) return Result.Unsupported
                if (relative.isEmpty()) root else "$root/$relative"
            }
            authority == DOWNLOADS_AUTHORITY && docId == "downloads" -> {
                downloads?.trimEnd('/') ?: return Result.Unsupported
            }
            else -> return Result.Unsupported
        }
        if (fullPath.isEmpty() || !fullPath.startsWith("/")) {
            return Result.Unsupported
        }
        if (!isDirectory(fullPath)) return Result.Unsupported
        return if (isStorageRoot(fullPath, externalStorage)) {
            Result.Root(fullPath)
        } else {
            Result.Folder(fullPath)
        }
    }

    /** True for the top of the internal storage or an SD card. */
    fun isStorageRoot(path: String, externalStorage: String): Boolean {
        val clean = path.trimEnd('/')
        if (clean == externalStorage.trimEnd('/')) return true
        if (clean == "/storage" || clean == "/storage/emulated") return true
        return parentOf(clean) == "/storage"
    }

    private fun parentOf(path: String): String {
        val slash = path.lastIndexOf('/')
        return if (slash <= 0) "" else path.substring(0, slash)
    }
}
