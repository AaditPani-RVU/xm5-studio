package local.xm5studio

import android.app.Application
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.media.audiofx.AudioEffect
import android.os.IBinder
import android.util.Log
import kotlinx.coroutines.Job
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import local.xm5studio.ui.MainActivity

class App : Application() {
    override fun onCreate() {
        super.onCreate()
        Studio.init(this)
    }
}

/**
 * Keeps the process (and so the audio effect and the headphone link) alive while the EQ or auto-EQ is on.
 * It does no work of its own: no timers, no wake locks. The silent notification is required by Android.
 */
class EqService : Service() {
    private val scope = MainScope()
    private var job: Job? = null

    private val sessionReceiver = object : BroadcastReceiver() {
        override fun onReceive(c: Context, i: Intent) {
            val id = i.getIntExtra(AudioEffect.EXTRA_AUDIO_SESSION, -1)
            val pkg = i.getStringExtra(AudioEffect.EXTRA_PACKAGE_NAME).orEmpty()
            when (i.action) {
                AudioEffect.ACTION_OPEN_AUDIO_EFFECT_CONTROL_SESSION -> Studio.onAudioSessionOpened(id, pkg)
                AudioEffect.ACTION_CLOSE_AUDIO_EFFECT_CONTROL_SESSION -> Studio.onAudioSessionClosed(id)
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        Studio.init(this)
        val nm = getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel(CHANNEL, "EQ running", NotificationManager.IMPORTANCE_MIN).apply {
            description = "Shown while the equaliser is running. Silent."
            setShowBadge(false)
        })
        try {
            startForeground(1, build("XM5 Studio", ""), ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } catch (t: Throwable) {
            Log.w("EqService", "startForeground refused", t)
            stopSelf()
            return
        }
        registerReceiver(sessionReceiver, IntentFilter().apply {
            addAction(AudioEffect.ACTION_OPEN_AUDIO_EFFECT_CONTROL_SESSION)
            addAction(AudioEffect.ACTION_CLOSE_AUDIO_EFFECT_CONTROL_SESSION)
        }, RECEIVER_EXPORTED)
        job = scope.launch {
            Studio.ui.map { Triple(it.working.name, it.engine.headline, it.autoReason) }.distinctUntilChanged().collect { (name, engine, reason) ->
                nm.notify(1, build("$name  ·  ${engine.lowercase().replaceFirstChar { c -> c.uppercase() }}", reason.orEmpty()))
            }
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int) = START_STICKY

    override fun onDestroy() {
        runCatching { unregisterReceiver(sessionReceiver) }
        scope.cancel()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun build(title: String, text: String): Notification =
        Notification.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_eq)
            .setContentTitle(title)
            .setContentText(text)
            .setOngoing(true)
            .setContentIntent(PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE))
            .build()

    companion object {
        private const val CHANNEL = "eq"

        /** Starts or stops the service to match the settings. Call from the foreground (activity) or boot. */
        fun sync(context: Context) {
            val s = Studio.ui.value.settings
            val want = s.eqEnabled || s.autoEq
            val i = Intent(context, EqService::class.java)
            try {
                if (want) context.startForegroundService(i) else context.stopService(i)
            } catch (t: Throwable) {
                Log.w("EqService", "couldn't ${if (want) "start" else "stop"} service", t)
            }
        }
    }
}

class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_BOOT_COMPLETED || intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) {
            Studio.init(context)
            EqService.sync(context)
        }
    }
}
