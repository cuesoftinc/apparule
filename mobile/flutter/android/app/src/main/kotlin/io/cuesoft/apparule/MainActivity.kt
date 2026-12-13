package io.cuesoft.apparule

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Intent
import android.net.ConnectivityManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // The channel every push is posted on (default_notification_channel_id in the manifest): high importance so a message or an order update shows as a heads-up banner.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(PUSH_CHANNEL_ID, getString(R.string.push_channel_name), NotificationManager.IMPORTANCE_HIGH)
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PlayIntegrityChannel.CHANNEL)
            .setMethodCallHandler(PlayIntegrityChannel(applicationContext))
        // Data Saver on a metered network, or Battery Saver: feed videos hold their poster until tapped.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "io.cuesoft.apparule/reduced_data")
            .setMethodCallHandler { call, result ->
                if (call.method == "isReduced") {
                    val net = getSystemService(ConnectivityManager::class.java)
                    val dataSaver = net.isActiveNetworkMetered &&
                        net.restrictBackgroundStatus == ConnectivityManager.RESTRICT_BACKGROUND_STATUS_ENABLED
                    result.success(dataSaver || getSystemService(PowerManager::class.java).isPowerSaveMode)
                } else {
                    result.notImplemented()
                }
            }
        // The app's own page in system Settings (camera access that was declined).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "io.cuesoft.apparule/app_settings")
            .setMethodCallHandler { call, result ->
                if (call.method == "open") {
                    val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
                    intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    startActivity(intent)
                    result.success(true)
                } else {
                    result.notImplemented()
                }
            }
    }

    private companion object {
        const val PUSH_CHANNEL_ID = "apparule_activity"
    }
}
