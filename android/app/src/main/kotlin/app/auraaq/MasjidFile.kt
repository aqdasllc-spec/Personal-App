package app.auraaq

import java.io.InputStream
import java.util.zip.GZIPInputStream
import kotlin.math.cos
import kotlin.math.sqrt
import org.json.JSONObject

/**
 * The masjids that come with the app (assets/masjids.bin, made by tool/masjids/build.py): no internet, and nobody is
 * told the place. No Android in here.
 */
class MasjidFile(private val open: () -> InputStream) {
    /** Those within [metres], nearest first; null where the list knows nothing far and wide, as in a country it does not cover. */
    fun around(lat: Double, lng: Double, metres: Int): List<JSONObject>? {
        val wide = cos(Math.toRadians(lat))
        var known = false
        val out = ArrayList<Pair<Double, JSONObject>>()
        GZIPInputStream(open()).bufferedReader().useLines { lines ->
            for (line in lines) {
                val a = line.indexOf('\t')
                val b = line.indexOf('\t', a + 1)
                if (a < 1 || b < 0) continue
                val la = line.substring(0, a).toInt() / 1e5
                if (la < lat - KNOWN || la > lat + KNOWN) continue
                val lo = line.substring(a + 1, b).toInt() / 1e5
                val x = (la - lat) * 111_320
                val y = (lo - lng) * 111_320 * wide
                val d = sqrt(x * x + y * y)
                if (d <= KNOWN * 111_320) known = true
                if (d <= metres) out += d to JSONObject().put("id", "m$la,$lo").put("name", line.substring(b + 1)).put("lat", la).put("lng", lo)
            }
        }
        return if (known) out.sortedBy { it.first }.map { it.second } else null
    }

    private companion object {
        const val KNOWN = 0.1 // degrees, about 11 km
    }
}
