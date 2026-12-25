package app.auraaq

import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.util.Locale
import kotlin.math.cos
import kotlin.math.hypot
import org.json.JSONArray
import org.json.JSONObject

/**
 * The masjids around a place, from OpenStreetMap. Joins what its search service and Photon find (each misses some),
 * and asks Overpass, which is often overloaded, only if they gave nothing. All serve the same map. No Android in here, so it can be tried on a computer.
 * They are told the place only to about 1 km (two decimals), never where the phone is.
 */
class MasjidSearch(private val agent: String, private val metres: Int = 6000) {
    /** What each service said, for finding faults. */
    val said = mutableListOf<String>()

    fun around(lat: Double, lng: Double): List<JSONObject> {
        val y = Math.round(lat * 100) / 100.0
        val x = Math.round(lng * 100) / 100.0
        var last: Exception? = null
        var answered = false
        val all = mutableListOf<JSONObject>()
        for ((name, ask) in listOf("nominatim" to ::nominatim, "photon" to ::photon, "overpass" to ::overpass)) {
            if (name == "overpass" && all.isNotEmpty()) break
            try {
                val found = ask(y, x)
                said += "$name ${found.size}"
                answered = true
                all += found
            } catch (e: Exception) {
                said += "$name ${e.message ?: e.javaClass.simpleName}"
                last = e
            }
        }
        if (!answered) throw last ?: IllegalStateException()
        return merged(all.filter { away(y, x, it.getDouble("lat"), it.getDouble("lng")) <= metres })
    }

    private fun box(lat: Double, lng: Double): List<String> {
        val up = metres / 111_320.0
        val side = up / cos(Math.toRadians(lat)).coerceAtLeast(.1)
        return listOf(lng - side, lat - up, lng + side, lat + up).map { String.format(Locale.US, "%.4f", it) }
    }

    private fun nominatim(lat: Double, lng: Double): List<JSONObject> {
        val b = box(lat, lng)
        val out = mutableListOf<JSONObject>()
        var asked = false
        // "[mosque]" finds them by kind, the word itself those known only by an Urdu or Arabic name
        for (word in listOf("[mosque]", "مسجد")) {
            val seen = mutableListOf<String>()
            for (page in 0 until 3) {
                if (asked) Thread.sleep(1100) // at most one question a second, as the service asks
                val skip = if (seen.isEmpty()) "" else "&exclude_place_ids=" + seen.joinToString(",")
                val a = try {
                    JSONArray(get("https://nominatim.openstreetmap.org/search?q=${enc(word)}&format=jsonv2&namedetails=1&extratags=1&dedupe=0&limit=40&bounded=1&viewbox=${b.joinToString(",")}$skip"))
                } catch (e: Exception) {
                    if (!asked) throw e
                    return out
                }
                asked = true
                for (i in 0 until a.length()) {
                    val e = a.getJSONObject(i)
                    seen += e.optString("place_id")
                    val names = e.optJSONObject("namedetails") ?: JSONObject()
                    val name = listOf(names.optString("name:en"), names.optString("name"), e.optString("name")).firstOrNull { it.isNotBlank() } ?: ""
                    // the search also finds churches, streets and schools
                    val religion = e.optJSONObject("extratags")?.optString("religion") ?: ""
                    val sure = religion == "muslim" || e.optString("type") == "mosque"
                    val maybe = religion.isEmpty() && e.optString("type") == "place_of_worship" && saysMasjid("$name ${names.optString("name")}")
                    if (!sure && !maybe) continue
                    out += masjid(e.getString("osm_type"), e.getLong("osm_id"), name, e.getDouble("lat"), e.getDouble("lon"))
                }
                if (a.length() < 40) break
            }
        }
        return out
    }

    private fun photon(lat: Double, lng: Double): List<JSONObject> {
        val b = box(lat, lng).joinToString(",")
        return listOf("mosque", "masjid", "مسجد", "جامع", "مصلى").flatMap { word -> photonFor(word, lat, lng, b) }
    }

    /** Photon does not say whose place of worship it is, so only the name counts. */
    private fun photonFor(word: String, lat: Double, lng: Double, b: String): List<JSONObject> {
        val a = JSONObject(get("https://photon.komoot.io/api/?q=${enc(word)}&lat=$lat&lon=$lng&limit=50&osm_tag=amenity:place_of_worship&bbox=$b")).getJSONArray("features")
        return (0 until a.length()).mapNotNull { i ->
            val p = a.getJSONObject(i).getJSONObject("properties")
            val at = a.getJSONObject(i).getJSONObject("geometry").getJSONArray("coordinates")
            val type = mapOf("N" to "node", "W" to "way", "R" to "relation")[p.getString("osm_type")] ?: p.getString("osm_type")
            if (!saysMasjid(p.optString("name"))) null else masjid(type, p.getLong("osm_id"), p.optString("name"), at.getDouble(1), at.getDouble(0))
        }
    }

    private fun overpass(lat: Double, lng: Double): List<JSONObject> {
        val at = "around:$metres,$lat,$lng"
        val q = "[out:json][timeout:8];(nwr[\"amenity\"=\"place_of_worship\"][\"religion\"=\"muslim\"]($at);nwr[\"building\"=\"mosque\"]($at););out center 400;"
        val all = JSONObject(get("https://overpass-api.de/api/interpreter?data=${enc(q)}")).getJSONArray("elements")
        val out = mutableListOf<JSONObject>()
        for (i in 0 until all.length()) {
            val e = all.getJSONObject(i)
            val pos = e.optJSONObject("center") ?: e
            if (!pos.has("lat") || !pos.has("lon")) continue
            val tags = e.optJSONObject("tags") ?: JSONObject()
            val name = listOf("name:en", "name").map { tags.optString(it) }.firstOrNull { it.isNotBlank() } ?: ""
            out += masjid(e.getString("type"), e.getLong("id"), name, pos.getDouble("lat"), pos.getDouble("lon"))
        }
        return out
    }

    private fun saysMasjid(name: String) = Regex("mosque|masjid|musjid|masajid|jamia?\\b|musall?a|مسجد|جامع|مصلى|مصلي", RegexOption.IGNORE_CASE).containsMatchIn(name)

    private fun masjid(type: String, id: Long, name: String, lat: Double, lng: Double) =
        JSONObject().put("id", "$type-$id").put("name", name).put("lat", lat).put("lng", lng)

    /** The same masjid is often on the map twice: as a point and as a building. */
    private fun merged(all: List<JSONObject>): List<JSONObject> {
        val out = mutableListOf<JSONObject>()
        for (o in all) {
            val twin = out.indexOfFirst { away(it.getDouble("lat"), it.getDouble("lng"), o.getDouble("lat"), o.getDouble("lng")) < 60 }
            if (twin < 0) out += o else if (out[twin].getString("name").isBlank() && o.getString("name").isNotBlank()) out[twin] = o
        }
        return out
    }

    private fun away(a: Double, b: Double, x: Double, y: Double) = hypot((x - a) * 111_320, (y - b) * 111_320 * cos(Math.toRadians(a)))

    private fun enc(s: String) = URLEncoder.encode(s, "UTF-8")

    private fun get(url: String): String {
        val http = URL(url).openConnection() as HttpURLConnection
        try {
            http.connectTimeout = 7000
            http.readTimeout = 10000
            http.setRequestProperty("User-Agent", agent)
            http.setRequestProperty("Accept", "application/json")
            if (http.responseCode != 200) throw IllegalStateException("${http.responseCode}")
            return http.inputStream.bufferedReader().use { it.readText() }
        } finally {
            http.disconnect()
        }
    }
}

/**
 * The masjids around a place from Google Maps (Places API, "Nearby Search"), nearest first, at most twenty. Needs the
 * owner's own key. Google is told the exact place, because it is asked for a few hundred metres around it.
 * No Android in here. [app] and [cert] let the key be limited to this app.
 */
class GoogleMasjids(private val key: String, private val app: String, private val cert: String) {
    fun around(lat: Double, lng: Double, metres: Int): List<JSONObject> {
        val ask = JSONObject().put("includedTypes", JSONArray(listOf("mosque"))).put("maxResultCount", 20).put("rankPreference", "DISTANCE").put("languageCode", "en").put(
            "locationRestriction",
            JSONObject().put("circle", JSONObject().put("center", JSONObject().put("latitude", lat).put("longitude", lng)).put("radius", metres.toDouble())),
        )
        val http = URL("https://places.googleapis.com/v1/places:searchNearby").openConnection() as HttpURLConnection
        try {
            http.requestMethod = "POST"
            http.doOutput = true
            http.connectTimeout = 7000
            http.readTimeout = 10000
            http.setRequestProperty("Content-Type", "application/json")
            http.setRequestProperty("X-Goog-Api-Key", key)
            http.setRequestProperty("X-Goog-FieldMask", "places.id,places.displayName,places.location")
            if (cert.isNotEmpty()) {
                http.setRequestProperty("X-Android-Package", app)
                http.setRequestProperty("X-Android-Cert", cert)
            }
            http.outputStream.use { it.write(ask.toString().toByteArray()) }
            if (http.responseCode != 200) throw IllegalStateException("${http.responseCode}")
            return read(http.inputStream.bufferedReader().use { it.readText() })
        } finally {
            http.disconnect()
        }
    }

    companion object {
        /** An answer without "places" means that there are none. */
        fun read(answer: String): List<JSONObject> {
            val a = JSONObject(answer).optJSONArray("places") ?: return emptyList()
            return (0 until a.length()).mapNotNull { i ->
                val p = a.getJSONObject(i)
                val at = p.optJSONObject("location") ?: return@mapNotNull null
                JSONObject().put("id", "google-${p.getString("id")}").put("name", p.optJSONObject("displayName")?.optString("text").orEmpty())
                    .put("lat", at.getDouble("latitude")).put("lng", at.getDouble("longitude"))
            }
        }
    }
}
