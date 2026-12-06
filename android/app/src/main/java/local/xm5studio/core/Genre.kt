package local.xm5studio.core

/**
 * Genre tag → category, ported from the Mac GenreClassifier. A keyword match on the tag, refined by
 * artist for generic tags. No audio analysis, so a mislabelled genre gives a mislabelled category.
 */
object GenreClassifier {
    /** Lower-cases and replaces punctuation with single spaces, keeping `&` ("R&B", "D&B"). */
    fun normalise(s: String): String {
        val out = StringBuilder()
        var lastSpace = true
        for (ch in s.lowercase()) {
            if (ch.isLetterOrDigit() || ch == '&') { out.append(ch); lastSpace = false }
            else if (!lastSpace) { out.append(' '); lastSpace = true }
        }
        return out.toString().trim()
    }

    private val rules: List<Pair<GenreCategory, List<Pair<String, Boolean>>>> by lazy {
        GenreCategory.rules.map { (cat, words) ->
            cat to words.map { w ->
                val whole = w.endsWith("$")
                normalise(if (whole) w.dropLast(1) else w) to whole
            }
        }
    }

    private val artistHints: Map<String, GenreCategory> by lazy {
        buildMap { GenreCategory.artistHintSource.forEach { (c, names) -> names.forEach { put(normalise(it), c) } } }
    }

    private val refinable = setOf(
        GenreCategory.ROCK, GenreCategory.ALT_ROCK, GenreCategory.INDIE,
        GenreCategory.POP, GenreCategory.ACOUSTIC, GenreCategory.OTHER,
    )

    private val leadSplit = Regex(",| feat\\.? | ft\\.? | & | x | with ", RegexOption.IGNORE_CASE)

    fun classify(genre: String): GenreCategory {
        val g = normalise(genre)
        if (g.isEmpty()) return GenreCategory.OTHER
        val padded = " $g "
        for ((cat, words) in rules) {
            for ((w, whole) in words) if (padded.contains(" " + w + if (whole) " " else "")) return cat
        }
        return GenreCategory.OTHER
    }

    fun classify(genre: String, artist: String, albumArtist: String = ""): GenreCategory {
        val base = classify(genre)
        if (base !in refinable) return base
        for (name in listOf(artist, albumArtist)) {
            if (name.isBlank()) continue
            val whole = normalise(name)
            val lead = normalise(name.split(leadSplit).first())
            for (key in listOf(whole, lead)) {
                val alt = if (key.startsWith("the ")) key.drop(4) else "the $key"
                artistHints[key]?.let { return it }
                artistHints[alt]?.let { return it }
            }
        }
        return base
    }

    /** Default genre → preset mapping (factory preset ids), as on the Mac. */
    fun defaultMapping(presets: List<EqPreset>): Map<String, String> {
        val byName = presets.associateBy { it.name }
        return GenreCategory.entries.mapNotNull { c ->
            c.defaultPresetName?.let { byName[it] }?.let { c.key to it.id }
        }.toMap()
    }
}
