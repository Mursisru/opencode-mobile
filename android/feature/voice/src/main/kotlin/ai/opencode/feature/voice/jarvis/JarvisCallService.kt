package ai.opencode.feature.voice.jarvis

import ai.opencode.core.log.AppLog
import ai.opencode.feature.voice.R
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

/** Keeps the Jarvis call's microphone capture alive while the phone screen is off. */
class JarvisCallService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        val manager = getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL, getString(R.string.voice_jarvis_call_notification_channel), NotificationManager.IMPORTANCE_LOW).apply {
                description = getString(R.string.voice_jarvis_call_notification_channel)
                setSound(null, null)
                enableVibration(false)
                setShowBadge(false)
            },
        )
        val open = PendingIntent.getActivity(
            this,
            0,
            Intent(this, JarvisCallActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val notification = Notification.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_voice_call_notification)
            .setContentTitle(getString(R.string.voice_jarvis_call_title))
            .setContentText(getString(R.string.voice_jarvis_call_live))
            .setContentIntent(open)
            .setOngoing(true)
            .setCategory(Notification.CATEGORY_CALL)
            .build()
        if (Build.VERSION.SDK_INT >= 29) {
            startForeground(NOTIFICATION, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
        } else {
            startForeground(NOTIFICATION, notification)
        }
        AppLog.voice.notice { "Jarvis call service started" }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int = START_NOT_STICKY

    override fun onDestroy() {
        AppLog.voice.notice { "Jarvis call service stopped" }
        super.onDestroy()
    }

    companion object {
        private const val CHANNEL = "jarvis_call"
        private const val NOTIFICATION = 47832

        fun start(context: Context) {
            val intent = Intent(context, JarvisCallService::class.java)
            runCatching {
                if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(intent) else context.startService(intent)
            }.onFailure { AppLog.voice.error { "Jarvis call service start failed: ${it.javaClass.simpleName}" } }
        }

        fun stop(context: Context) {
            runCatching { context.stopService(Intent(context, JarvisCallService::class.java)) }
        }
    }
}
