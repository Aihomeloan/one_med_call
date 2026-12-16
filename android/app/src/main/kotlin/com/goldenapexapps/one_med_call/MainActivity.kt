package com.goldenapexapps.one_med_call

import android.app.NotificationChannel
import android.app.NotificationManager
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        createAlertChannels()
    }

    // 1MedCall alert channels. The relay picks which one each alert uses.
    private fun createAlertChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = getSystemService(NotificationManager::class.java) ?: return
        val sound = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
        val attrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_NOTIFICATION)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()

        val loud = NotificationChannel(
            "crew_loud", "Job updates", NotificationManager.IMPORTANCE_HIGH
        ).apply {
            description = "All Trades Updates and job updates during your work hours"
            enableVibration(true)
            vibrationPattern = longArrayOf(0, 300, 200, 300)
            setSound(sound, attrs)
        }
        val call = NotificationChannel(
            "crew_call", "Crew Call", NotificationManager.IMPORTANCE_HIGH
        ).apply {
            description = "When you're picked for a Crew Call (long buzz)"
            enableVibration(true)
            vibrationPattern = longArrayOf(0, 700, 250, 700, 250, 700)
            setSound(sound, attrs)
        }
        val quiet = NotificationChannel(
            "crew_quiet", "Quiet job updates", NotificationManager.IMPORTANCE_LOW
        ).apply {
            description = "Updates outside your work hours"
            enableVibration(false)
            setSound(null, null)
        }
        nm.createNotificationChannels(listOf(loud, call, quiet))
    }
}
