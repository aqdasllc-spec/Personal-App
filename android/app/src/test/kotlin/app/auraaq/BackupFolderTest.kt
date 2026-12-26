package app.auraaq

import org.junit.Assert.assertEquals
import org.junit.Test

class BackupFolderTest {
    @Test fun `the newest backups stay, and never none`() {
        assertEquals(listOf("a"), BackupFolder.old(listOf("a", "b", "c"), 2))
        assertEquals(emptyList<String>(), BackupFolder.old(listOf("a"), 2))
        assertEquals(listOf("a", "b"), BackupFolder.old(listOf("a", "b", "c"), 0))
    }
}
