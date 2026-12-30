package de.mycadence.mycadence

import org.junit.Assert.assertEquals
import org.junit.Test

class FolderPickPathsTest {
    private val external = "/storage/emulated/0"
    private val card = "1A2B-3C4D"
    private val cardRoot = "/storage/$card"

    private fun resolve(
        authority: String?,
        docId: String?,
        downloads: String? = "$external/Download",
        volumes: Map<String, String> = mapOf(card to cardRoot),
        existing: Set<String>? = null,
    ) = FolderPickPaths.resolve(
        authority = authority,
        docId = docId,
        externalStorage = external,
        downloads = downloads,
        volumeRoot = { volumes[it] },
        isDirectory = { existing == null || it in existing },
    )

    private fun folder(path: String) = FolderPickPaths.Result.Folder(path)

    @Test
    fun mapsInternalStorageFolders() {
        assertEquals(
            folder("$external/Music/Rock"),
            resolve(FolderPickPaths.EXTERNAL_STORAGE_AUTHORITY, "primary:Music/Rock"),
        )
        assertEquals(
            folder("$external/My Music/Album"),
            resolve(FolderPickPaths.EXTERNAL_STORAGE_AUTHORITY, "primary:/My Music/Album/"),
        )
        assertEquals(
            folder("$external/Music"),
            resolve(FolderPickPaths.EXTERNAL_STORAGE_AUTHORITY, "PRIMARY:Music"),
        )
    }

    @Test
    fun mapsSdCardFolders() {
        assertEquals(
            folder("$cardRoot/Music/Album"),
            resolve(FolderPickPaths.EXTERNAL_STORAGE_AUTHORITY, "$card:Music/Album"),
        )
    }

    @Test
    fun unknownVolumeIsUnsupported() {
        assertEquals(
            FolderPickPaths.Result.Unsupported,
            resolve(FolderPickPaths.EXTERNAL_STORAGE_AUTHORITY, "FFFF-0000:Music"),
        )
    }

    @Test
    fun storageRootsAreReportedAsRoot() {
        assertEquals(
            FolderPickPaths.Result.Root(external),
            resolve(FolderPickPaths.EXTERNAL_STORAGE_AUTHORITY, "primary:"),
        )
        assertEquals(
            FolderPickPaths.Result.Root(cardRoot),
            resolve(FolderPickPaths.EXTERNAL_STORAGE_AUTHORITY, "$card:"),
        )
        assertEquals(
            FolderPickPaths.Result.Root(external),
            resolve(FolderPickPaths.DOWNLOADS_AUTHORITY, "raw:/storage/emulated/0/"),
        )
    }

    @Test
    fun mapsDownloadsProviderFolders() {
        assertEquals(
            folder("$external/Download/Sub"),
            resolve(
                FolderPickPaths.DOWNLOADS_AUTHORITY,
                "raw:/storage/emulated/0/Download/Sub",
            ),
        )
        assertEquals(
            folder("$external/Download"),
            resolve(FolderPickPaths.DOWNLOADS_AUTHORITY, "downloads"),
        )
        // A single download has no folder path.
        assertEquals(
            FolderPickPaths.Result.Unsupported,
            resolve(FolderPickPaths.DOWNLOADS_AUTHORITY, "msd:42"),
        )
    }

    @Test
    fun cloudAndUnknownProvidersAreUnsupported() {
        assertEquals(
            FolderPickPaths.Result.Unsupported,
            resolve("com.google.android.apps.docs.storage", "acc=1;doc=abc"),
        )
        assertEquals(
            FolderPickPaths.Result.Unsupported,
            resolve(null, "primary:Music"),
        )
    }

    @Test
    fun malformedIdsAreUnsupported() {
        assertEquals(
            FolderPickPaths.Result.Unsupported,
            resolve(FolderPickPaths.EXTERNAL_STORAGE_AUTHORITY, "Music"),
        )
        assertEquals(
            FolderPickPaths.Result.Unsupported,
            resolve(FolderPickPaths.EXTERNAL_STORAGE_AUTHORITY, ":Music"),
        )
        assertEquals(
            FolderPickPaths.Result.Unsupported,
            resolve(FolderPickPaths.EXTERNAL_STORAGE_AUTHORITY, null),
        )
        assertEquals(
            FolderPickPaths.Result.Unsupported,
            resolve(FolderPickPaths.DOWNLOADS_AUTHORITY, "raw:relative/path"),
        )
        assertEquals(
            FolderPickPaths.Result.Unsupported,
            resolve(FolderPickPaths.DOWNLOADS_AUTHORITY, "downloads", downloads = null),
        )
    }

    @Test
    fun missingFoldersAreUnsupported() {
        assertEquals(
            FolderPickPaths.Result.Unsupported,
            resolve(
                FolderPickPaths.EXTERNAL_STORAGE_AUTHORITY,
                "primary:Music/Gone",
                existing = setOf("$external/Music"),
            ),
        )
    }

    @Test
    fun recognizesStorageRoots() {
        assertEquals(true, FolderPickPaths.isStorageRoot(external, external))
        assertEquals(true, FolderPickPaths.isStorageRoot("$external/", external))
        assertEquals(true, FolderPickPaths.isStorageRoot(cardRoot, external))
        assertEquals(true, FolderPickPaths.isStorageRoot("/storage/emulated", external))
        assertEquals(false, FolderPickPaths.isStorageRoot("$external/Music", external))
        assertEquals(false, FolderPickPaths.isStorageRoot("$cardRoot/Music", external))
        assertEquals(false, FolderPickPaths.isStorageRoot("$external/Music2", external))
    }
}
