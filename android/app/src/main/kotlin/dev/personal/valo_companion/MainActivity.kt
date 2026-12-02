package dev.personal.valo_companion

import android.Manifest
import android.app.NotificationManager
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        /** On screen right now. The background shop check skips while it is: the app loads the shop itself. */
        @Volatile
        var resumed = false
        private const val NOTIFICATIONS_REQUEST = 1
    }

    private var pendingPermission: MethodChannel.Result? = null
    private var platformChannel: MethodChannel? = null
    private var pendingTab: String? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleTabIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleTabIntent(intent)
    }

    override fun onFlutterUiDisplayed() {
        super.onFlutterUiDisplayed()
        flushPendingTab()
    }

    override fun onResume() {
        super.onResume()
        resumed = true
    }

    override fun onPause() {
        resumed = false
        super.onPause()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Values and system calls Dart can't reach without plugins (path_provider needs NDK 28).
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "valo/platform")
        platformChannel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "filesDir" -> {
                    result.success(filesDir.absolutePath)
                    flushPendingTab()
                }
                // Readable over USB with plain `adb pull` (DIAG builds save Riot payloads here).
                "externalFilesDir" -> result.success(getExternalFilesDir(null)?.absolutePath)
                "scheduleShopCheck" -> {
                    ShopCheckJob.schedule(this, call.argument<Number>("at")!!.toLong(), call.argument<Boolean>("force") ?: false)
                    result.success(null)
                }
                "cancelShopCheck" -> {
                    ShopCheckJob.cancel(this)
                    result.success(null)
                }
                "notificationsAllowed" -> result.success(notificationsAllowed())
                "requestNotifications" -> requestNotifications(result)
                "openAppSettings" -> {
                    startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", packageName, null)))
                    result.success(null)
                }
                "updateShopWidget" -> {
                    ShopWidgetProvider.refreshAll(this)
                    result.success(null)
                }
                "hasShopWidget" -> result.success(ShopWidgetProvider.hasWidget(this))
                "canPinShopWidget" -> result.success(canPinShopWidget())
                "requestPinShopWidget" -> result.success(requestPinShopWidget())
                else -> result.notImplemented()
            }
        }
    }

    private fun notificationsAllowed() = getSystemService(NotificationManager::class.java).areNotificationsEnabled()

    private fun canPinShopWidget(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        val manager = getSystemService(AppWidgetManager::class.java) ?: return false
        return manager.isRequestPinAppWidgetSupported
    }

    private fun requestPinShopWidget(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        val manager = getSystemService(AppWidgetManager::class.java) ?: return false
        if (!manager.isRequestPinAppWidgetSupported) return false
        return manager.requestPinAppWidget(ComponentName(this, ShopWidgetProvider::class.java), null, null)
    }

    private fun requestNotifications(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        ) {
            result.success(notificationsAllowed())
            return
        }
        pendingPermission?.success(false)
        pendingPermission = result
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), NOTIFICATIONS_REQUEST)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != NOTIFICATIONS_REQUEST) return
        pendingPermission?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
        pendingPermission = null
    }

    private fun handleTabIntent(intent: Intent?) {
        val tab = intent?.getStringExtra("openTab") ?: return
        intent.removeExtra("openTab")
        sendOpenTab(tab)
    }

    private fun sendOpenTab(tab: String) {
        val channel = platformChannel
        if (channel == null) {
            pendingTab = tab
            return
        }
        channel.invokeMethod(
            "openTab",
            tab,
            object : MethodChannel.Result {
                override fun success(result: Any?) {}
                override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) {}
                override fun notImplemented() {
                    pendingTab = tab
                }
            },
        )
    }

    private fun flushPendingTab() {
        val tab = pendingTab ?: return
        pendingTab = null
        mainHandler.post { sendOpenTab(tab) }
    }
}
