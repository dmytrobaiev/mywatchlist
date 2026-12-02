package com.teen.mywatchlist

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class MediaStoreHelpersTest {

    @Test
    fun selectStorageTarget_usesMediaStoreOnApi29AndUp() {
        assertEquals(StorageTarget.LEGACY_PUBLIC_DIR, MediaStoreHelpers.selectStorageTarget(24))
        assertEquals(StorageTarget.LEGACY_PUBLIC_DIR, MediaStoreHelpers.selectStorageTarget(28))
        assertEquals(StorageTarget.MEDIA_STORE, MediaStoreHelpers.selectStorageTarget(29))
        assertEquals(StorageTarget.MEDIA_STORE, MediaStoreHelpers.selectStorageTarget(33))
        assertEquals(StorageTarget.MEDIA_STORE, MediaStoreHelpers.selectStorageTarget(36))
    }

    @Test
    fun sanitizeFileName_stripsPathTraversalAndIllegalChars() {
        assertEquals("passwd", MediaStoreHelpers.sanitizeFileName("../../etc/passwd"))
        assertEquals("backup.json", MediaStoreHelpers.sanitizeFileName("""C:\Users\me\backup.json"""))
        assertEquals("a_b_c_d_e_f_g.ics", MediaStoreHelpers.sanitizeFileName("""a:b*c?d"e<f>g.ics"""))
        assertEquals("hidden.png", MediaStoreHelpers.sanitizeFileName("...hidden.png"))
        assertEquals("a_b.txt", MediaStoreHelpers.sanitizeFileName("a\u0000b.txt"))
    }

    @Test
    fun sanitizeFileName_fallsBackOnBlankOrDots() {
        assertEquals("file", MediaStoreHelpers.sanitizeFileName("   "))
        assertEquals("file", MediaStoreHelpers.sanitizeFileName("."))
        assertEquals("file", MediaStoreHelpers.sanitizeFileName(".."))
        assertEquals("download", MediaStoreHelpers.sanitizeFileName("...", defaultBase = "download"))
    }

    @Test
    fun sanitizeFileName_truncatesLongNamesPreservingExtension() {
        val longName = "a".repeat(250) + ".json"
        val sanitized = MediaStoreHelpers.sanitizeFileName(longName)
        assertEquals(MediaStoreHelpers.MAX_FILE_NAME_LENGTH, sanitized.length)
        assertTrue(sanitized.endsWith(".json"))
    }

    @Test
    fun sanitizeSubfolder_dropsTraversalAndBlankSegments() {
        assertNull(MediaStoreHelpers.sanitizeSubfolder(null))
        assertNull(MediaStoreHelpers.sanitizeSubfolder("   "))
        assertNull(MediaStoreHelpers.sanitizeSubfolder("../.."))
        assertEquals("MyWatchList", MediaStoreHelpers.sanitizeSubfolder("MyWatchList"))
        assertEquals("MyWatchList/Backups", MediaStoreHelpers.sanitizeSubfolder("../MyWatchList//./Backups/"))
        assertEquals("My_Album", MediaStoreHelpers.sanitizeSubfolder("My:Album"))
    }

    @Test
    fun buildRelativePath_combinesBaseAndOptionalSubfolder() {
        assertEquals("Download", MediaStoreHelpers.buildRelativePath("Download", null))
        assertEquals("Download", MediaStoreHelpers.buildRelativePath("Download", "  "))
        assertEquals("Download/MyWatchList", MediaStoreHelpers.buildRelativePath("Download", "MyWatchList"))
        assertEquals("Pictures/MyWatchList", MediaStoreHelpers.buildRelativePath("Pictures/", "/MyWatchList/"))
    }

    @Test
    fun resolveImageFile_infersMimeAndAppendsExtensionWhenMissing() {
        assertEquals(
            ResolvedMediaFile("graph_2026.png", "image/png"),
            MediaStoreHelpers.resolveImageFile("graph_2026"),
        )
        assertEquals(
            ResolvedMediaFile("cover.jpg", "image/jpeg"),
            MediaStoreHelpers.resolveImageFile("cover.jpg"),
        )
        assertEquals(
            ResolvedMediaFile("poster.jpeg", "image/jpeg"),
            MediaStoreHelpers.resolveImageFile("poster.jpeg"),
        )
        assertEquals(
            ResolvedMediaFile("banner.webp", "image/webp"),
            MediaStoreHelpers.resolveImageFile("banner.webp"),
        )
        assertEquals(
            ResolvedMediaFile("photo.jpg", "image/jpeg"),
            MediaStoreHelpers.resolveImageFile("photo", requestedMimeType = "image/jpeg"),
        )
        assertEquals(
            ResolvedMediaFile("clip.webp", "image/webp"),
            MediaStoreHelpers.resolveImageFile("clip", requestedMimeType = "IMAGE/WEBP"),
        )
    }

    @Test
    fun resolveDownloadFile_infersMimeTypesAndRespectsExplicitMime() {
        assertEquals(
            ResolvedMediaFile("mywatchlist_backup_2026-12-02.json", "application/json"),
            MediaStoreHelpers.resolveDownloadFile("mywatchlist_backup_2026-12-02.json"),
        )
        assertEquals(
            ResolvedMediaFile("Frieren_calendar.ics", "text/calendar"),
            MediaStoreHelpers.resolveDownloadFile("Frieren_calendar.ics"),
        )
        assertEquals(
            ResolvedMediaFile("animelist.xml", "application/xml"),
            MediaStoreHelpers.resolveDownloadFile("animelist.xml"),
        )
        assertEquals(
            ResolvedMediaFile("archive.bin", "application/octet-stream"),
            MediaStoreHelpers.resolveDownloadFile("archive.bin"),
        )
        assertEquals(
            ResolvedMediaFile("custom.dat", "text/calendar"),
            MediaStoreHelpers.resolveDownloadFile("../custom.dat", requestedMimeType = "text/calendar"),
        )
    }
}
