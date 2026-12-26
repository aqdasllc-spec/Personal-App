package app.auraaq

import java.io.ByteArrayInputStream
import java.io.File
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.zip.GZIPInputStream

/**
 * The newest list of masjids: the one the app came with, or the one GitHub makes each month
 * (.github/workflows/masjids.yml), fetched here. Everybody gets the same file, so fetching it tells nobody a place.
 * No Android in here.
 */
class MasjidList(private val folder: File, private val build: Int, private val bundled: () -> InputStream) {
    private val file = File(folder, "masjids.bin")
    private val note = File(folder, "masjids.txt") // the app's build, when it was fetched, when it was tried

    private fun note(): List<Long> = try {
        note.readText().split(' ').map { it.toLong() }.takeIf { it.size == 3 && it[0] == build.toLong() }
    } catch (_: Exception) {
        null
    } ?: listOf(build.toLong(), 0L, 0L) // a newer app may bring a newer list than the one fetched

    fun open(): InputStream = if (note()[1] > 0 && file.exists()) file.inputStream() else bundled()

    /** Fetches a new one when it is time. True when there is one. Not on the main thread. */
    fun renew(now: Long, fetch: () -> ByteArray = ::download): Boolean {
        val (_, got, tried) = note()
        if (now - got < MONTH_MS || now - tried < DAY_MS) return false
        folder.mkdirs()
        note.writeText("$build $got $now")
        return try {
            val b = fetch()
            if (!good(b)) return false
            val part = File(folder, "masjids.part")
            part.writeBytes(b)
            if (!part.renameTo(file)) return false
            note.writeText("$build $now $now")
            true
        } catch (_: Exception) {
            false
        }
    }

    companion object {
        const val DAY_MS = 86_400_000L
        const val MONTH_MS = 30 * DAY_MS
        private const val MOST = 12_000_000 // bytes
        internal var least = 50_000

        /** Whole, and every line is a masjid. */
        fun good(b: ByteArray): Boolean = try {
            var n = 0
            GZIPInputStream(ByteArrayInputStream(b)).bufferedReader().useLines { lines ->
                for (l in lines) {
                    val p = l.split('\t')
                    require(p.size == 3 && p[0].toInt() in -9_000_000..9_000_000 && p[1].toInt() in -18_000_000..18_000_000 && p[2].length <= 80)
                    n++
                }
            }
            n >= least
        } catch (_: Exception) {
            false
        }

        private fun download(): ByteArray {
            val http = URL("https://github.com/aqdasllc-spec/Personal-App/releases/download/masjids/masjids.bin").openConnection() as HttpURLConnection
            try {
                http.connectTimeout = 10_000
                http.readTimeout = 20_000
                check(http.responseCode == 200)
                val out = java.io.ByteArrayOutputStream()
                http.inputStream.use { s ->
                    val part = ByteArray(32_768)
                    while (true) {
                        val n = s.read(part)
                        if (n < 0) break
                        out.write(part, 0, n)
                        check(out.size() <= MOST)
                    }
                }
                return out.toByteArray()
            } finally {
                http.disconnect()
            }
        }
    }
}
