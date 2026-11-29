package com.core360.core360

import org.junit.Assert.*
import org.junit.Test

class MusicFolderTest {
    @Test fun modernUsesRelativePath() {
        val folder = musicFolder(29, "Music/Tamil/", "/ignored/a.mp3")
        assertEquals("Tamil", folder.second)
        assertEquals(folder, musicFolder(34, "Music/Tamil/", null))
        assertFalse(folder.first.contains("Music"))
    }
    @Test fun legacyUsesParentAndStableIdentity() {
        val folder = musicFolder(24, null, "/storage/emulated/0/Music/a.mp3")
        assertEquals("Music", folder.second)
        assertEquals(folder, musicFolder(28, null, "/storage/emulated/0/Music/b.mp3"))
        assertNotEquals(folder.first, musicFolder(28, null, "/sdcard/Music/b.mp3").first)
        assertEquals("" to "", musicFolder(28, null, null))
    }
}
