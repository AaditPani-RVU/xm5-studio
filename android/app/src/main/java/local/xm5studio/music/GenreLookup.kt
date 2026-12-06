package local.xm5studio.music

import android.content.Context
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import local.xm5studio.core.GenreClassifier
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.util.Locale

/**
 * Finds a song's genre when the player doesn't report one (Spotify and Apple Music on Android don't).
 *
 * Asks Apple's public iTunes Search API, which returns the same catalogue genre the Mac app reads from
 * Music.app, so the classifier behaves identically on both. Only the artist and title are sent; no account,
 * key or identifier. Results are cached on the phone, so each song is looked up once, ever.
 */
class GenreLookup(context: Context) {
    private val cache = context.getSharedPreferences("genre_cache", Context.MODE_PRIVATE)

    /** Genre tag, "" when the catalogue has no match, or null when the lookup couldn't run (offline). */
    suspend fun lookup(artist: String, title: String): String? {
        val key = "${artist.lowercase()}|${title.lowercase()}"
        cache.getString(key, null)?.let { return it }
        val lead = artist.split(Regex(",| & | feat\\.? | x ", RegexOption.IGNORE_CASE)).first().trim()
        val cleanTitle = cleanTitle(title)
        val genre = withContext(Dispatchers.IO) {
            val song = search("$lead $cleanTitle", "song")?.let { pickSong(it, lead) } ?: return@withContext null
            song.ifEmpty { search(lead, "musicArtist")?.let { pickArtist(it, lead) } ?: "" }
        } ?: return null
        cache.edit().putString(key, genre).apply()
        return genre
    }

    private fun cleanTitle(t: String): String = t
        .replace(Regex("\\s*[(\\[](feat|ft|with|prod)[^)\\]]*[)\\]]", RegexOption.IGNORE_CASE), "")
        .replace(Regex("\\s+-\\s+.*(remaster|version|edit|live|mix|mono|stereo|deluxe).*$", RegexOption.IGNORE_CASE), "")
        .trim()

    private fun search(term: String, entity: String): JSONObject? {
        val country = Locale.getDefault().country.takeIf { it.length == 2 } ?: "US"
        val url = URL("https://itunes.apple.com/search?media=music&entity=$entity&limit=8&country=$country&term=" +
            URLEncoder.encode(term, "UTF-8"))
        val c = url.openConnection() as HttpURLConnection
        return try {
            c.connectTimeout = 6000; c.readTimeout = 6000
            c.setRequestProperty("User-Agent", "XM5Studio-Android")
            if (c.responseCode != 200) null else JSONObject(c.inputStream.bufferedReader().use { it.readText() })
        } catch (e: Exception) {
            null
        } finally {
            c.disconnect()
        }
    }

    private fun matches(a: String, b: String): Boolean {
        val x = GenreClassifier.normalise(a); val y = GenreClassifier.normalise(b)
        return x.isNotEmpty() && y.isNotEmpty() && (x.contains(y) || y.contains(x))
    }

    /** "" when nothing matched the artist (so the caller tries an artist lookup). */
    private fun pickSong(o: JSONObject, artist: String): String {
        val r = o.optJSONArray("results") ?: return ""
        for (i in 0 until r.length()) {
            val s = r.getJSONObject(i)
            if (matches(s.optString("artistName"), artist)) return s.optString("primaryGenreName")
        }
        return ""
    }

    private fun pickArtist(o: JSONObject, artist: String): String? {
        val r = o.optJSONArray("results") ?: return null
        for (i in 0 until r.length()) {
            val s = r.getJSONObject(i)
            if (matches(s.optString("artistName"), artist)) return s.optString("primaryGenreName").takeIf { it.isNotEmpty() }
        }
        return null
    }
}
