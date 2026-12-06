package local.xm5studio.music

import android.content.ComponentName
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.media.MediaMetadata
import android.media.session.MediaController
import android.media.session.MediaSessionManager
import android.media.session.PlaybackState
import android.os.Handler
import android.os.Looper
import android.service.notification.NotificationListenerService
import androidx.core.graphics.scale
import local.xm5studio.Studio

data class NowPlaying(
    val packageName: String,
    val appName: String,
    val title: String,
    val artist: String,
    val album: String,
    val albumArtist: String,
    /** Genre the player itself reports. Spotify and Apple Music usually leave this empty. */
    val genre: String,
    val playing: Boolean,
    val art: Bitmap? = null,
) {
    /** Identifies the song across apps (the same song in Spotify and Apple Music shares a key). */
    val trackKey: String get() = "${artist.trim().lowercase()}|${title.trim().lowercase()}"

    override fun equals(other: Any?) = other is NowPlaying && packageName == other.packageName &&
        title == other.title && artist == other.artist && album == other.album && genre == other.genre &&
        playing == other.playing && (art == null) == (other.art == null)

    override fun hashCode() = trackKey.hashCode()
}

/**
 * Reads what any media app is playing — Spotify, Apple Music, YouTube Music, anything with a media session.
 * Android only shares active media sessions with notification listeners, which is why this is one; it ignores
 * the notifications themselves. Entirely event-driven: callbacks fire on track/state changes, nothing polls.
 */
class MediaListenerService : NotificationListenerService() {
    private var msm: MediaSessionManager? = null
    private val main = Handler(Looper.getMainLooper())
    private val callbacks = mutableMapOf<MediaController, MediaController.Callback>()
    private var lastChosen: String? = null
    /** Album art is scaled once per track, not on every play/pause callback. */
    private var artSource: Bitmap? = null
    private var artScaled: Bitmap? = null

    private val sessionsListener = MediaSessionManager.OnActiveSessionsChangedListener { list ->
        update(list.orEmpty())
    }

    override fun onListenerConnected() {
        Studio.init(applicationContext)
        val m = getSystemService(MediaSessionManager::class.java)
        msm = m
        val cn = ComponentName(this, MediaListenerService::class.java)
        runCatching {
            m.addOnActiveSessionsChangedListener(sessionsListener, cn, main)
            update(m.getActiveSessions(cn))
        }
    }

    override fun onListenerDisconnected() {
        runCatching { msm?.removeOnActiveSessionsChangedListener(sessionsListener) }
        callbacks.forEach { (c, cb) -> c.unregisterCallback(cb) }
        callbacks.clear()
        Studio.onNowPlaying(null)
    }

    private fun update(list: List<MediaController>) {
        val tokens = list.map { it.sessionToken }.toSet()
        callbacks.keys.filter { it.sessionToken !in tokens }.forEach { c ->
            callbacks.remove(c)?.let { c.unregisterCallback(it) }
        }
        for (c in list) {
            if (callbacks.keys.any { it.sessionToken == c.sessionToken }) continue
            val cb = object : MediaController.Callback() {
                override fun onMetadataChanged(metadata: MediaMetadata?) = publish()
                override fun onPlaybackStateChanged(state: PlaybackState?) = publish()
                override fun onSessionDestroyed() = publish()
            }
            c.registerCallback(cb, main)
            callbacks[c] = cb
        }
        publish()
    }

    private fun publish() {
        val controllers = callbacks.keys.toList()
        val chosen = controllers.firstOrNull { it.playbackState?.state == PlaybackState.STATE_PLAYING }
            ?: controllers.firstOrNull { it.packageName == lastChosen }
            ?: controllers.firstOrNull { it.metadata != null }
        lastChosen = chosen?.packageName
        Studio.onNowPlaying(chosen?.let { toNowPlaying(it) })
    }

    private fun toNowPlaying(c: MediaController): NowPlaying? {
        val m = c.metadata ?: return null
        fun s(k: String) = m.getString(k)?.trim().orEmpty()
        val title = s(MediaMetadata.METADATA_KEY_TITLE).ifEmpty { s(MediaMetadata.METADATA_KEY_DISPLAY_TITLE) }
        if (title.isEmpty()) return null
        val artist = s(MediaMetadata.METADATA_KEY_ARTIST).ifEmpty { s(MediaMetadata.METADATA_KEY_DISPLAY_SUBTITLE) }
        val src = m.getBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART) ?: m.getBitmap(MediaMetadata.METADATA_KEY_ART)
            ?: m.getBitmap(MediaMetadata.METADATA_KEY_DISPLAY_ICON)
        if (src !== artSource) {
            artSource = src
            artScaled = src?.let { b -> runCatching { if (b.width > 256) b.scale(256, 256 * b.height / b.width) else b }.getOrNull() }
        }
        val art = artScaled
        return NowPlaying(
            packageName = c.packageName,
            appName = appName(c.packageName),
            title = title,
            artist = artist,
            album = s(MediaMetadata.METADATA_KEY_ALBUM),
            albumArtist = s(MediaMetadata.METADATA_KEY_ALBUM_ARTIST),
            genre = s(MediaMetadata.METADATA_KEY_GENRE),
            playing = c.playbackState?.state == PlaybackState.STATE_PLAYING,
            art = art,
        )
    }

    private fun appName(pkg: String): String = when (pkg) {
        "com.spotify.music" -> "Spotify"
        "com.apple.android.music" -> "Apple Music"
        "com.google.android.apps.youtube.music" -> "YouTube Music"
        else -> runCatching {
            packageManager.getApplicationLabel(packageManager.getApplicationInfo(pkg, PackageManager.ApplicationInfoFlags.of(0))).toString()
        }.getOrDefault(pkg)
    }
}
