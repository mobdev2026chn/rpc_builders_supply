package com.rpcbuilderssupply.rpc_builders_supply

import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        createNotificationChannel()
    }

    /**
     * The channel push notifications arrive on (the server sends
     * channelId "rpc_alerts"; AndroidManifest makes it the default too).
     * High importance shows them as heads-up banners with sound.
     */
    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val channel = NotificationChannel(
            "rpc_alerts",
            "RPC notifications",
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "Leads, RFQs, orders, dispatches and reminders"
        }
        getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
    }
}
