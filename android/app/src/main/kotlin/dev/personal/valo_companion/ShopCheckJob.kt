package dev.personal.valo_companion

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PersistableBundle
import android.webkit.CookieManager
import android.webkit.WebSettings
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

/**
 * The daily shop check. Runs `backgroundCheck` in lib/collection/background.dart in a headless Flutter engine,
 * which ends by calling `done` with the next run time. Each run books the next, so there is at most one job.
 */
class ShopCheckJob : JobService() {
    companion object {
        const val JOB_ID = 4242
        private const val CHANNEL_ID = "shop_alerts"
        private const val TIMEOUT_MS = 60_000L
        private const val DAY_MS = 24 * 60 * 60 * 1000L

        /** Books the check for [atMs], replacing any booked one. [force] (DIAG test runs) fetches past the cache. */
        fun schedule(ctx: Context, atMs: Long, force: Boolean = false) {
            val job = JobInfo.Builder(JOB_ID, ComponentName(ctx, ShopCheckJob::class.java))
                .setExtras(PersistableBundle().apply { putBoolean("force", force) })
                .setMinimumLatency(maxOf(0L, atMs - System.currentTimeMillis()))
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .setPersisted(true)
                .build()
            ctx.getSystemService(JobScheduler::class.java).schedule(job)
        }

        fun cancel(ctx: Context) = ctx.getSystemService(JobScheduler::class.java).cancel(JOB_ID)
    }

    private val main = Handler(Looper.getMainLooper())
    private var engine: FlutterEngine? = null
    private var params: JobParameters? = null

    /** If the run never reports back, stop it and try again in a day. */
    private val timeout = Runnable { finish(System.currentTimeMillis() + DAY_MS) }

    override fun onStartJob(params: JobParameters): Boolean {
        if (MainActivity.resumed) {
            // The open app loads the shop itself; check again later, when the cache will say it was seen.
            main.post { schedule(this, System.currentTimeMillis() + 60 * 60 * 1000L) }
            return false
        }
        this.params = params
        val force = params.extras.getBoolean("force")
        val loader = FlutterInjector.instance().flutterLoader()
        loader.startInitialization(applicationContext)
        loader.ensureInitializationComplete(applicationContext, null)
        val engine = FlutterEngine(applicationContext, null, false).also { engine = it }
        MethodChannel(engine.dartExecutor.binaryMessenger, "valo/background").setMethodCallHandler { call, result ->
            when (call.method) {
                "filesDir" -> result.success(filesDir.absolutePath)
                "force" -> result.success(force)
                "userAgent" -> result.success(WebSettings.getDefaultUserAgent(this))
                "cookies" -> result.success(CookieManager.getInstance().getCookie(call.arguments as String))
                "saveCookies" -> {
                    val url = call.argument<String>("url")!!
                    val cookies = CookieManager.getInstance()
                    for (header in call.argument<List<String>>("cookies")!!) cookies.setCookie(url, header)
                    cookies.flush()
                    result.success(null)
                }
                "notify" -> {
                    notify(call.argument<Int>("id")!!, call.argument<String>("title")!!, call.argument<String>("body")!!)
                    result.success(null)
                }
                "updateShopWidget" -> {
                    ShopWidgetProvider.refreshAll(this)
                    result.success(null)
                }
                "hasShopWidget" -> result.success(ShopWidgetProvider.hasWidget(this))
                "done" -> {
                    result.success(null)
                    finish((call.arguments as Number?)?.toLong())
                }
                else -> result.notImplemented()
            }
        }
        engine.dartExecutor.executeDartEntrypoint(
            DartExecutor.DartEntrypoint(
                loader.findAppBundlePath(),
                "package:valo_companion/collection/background.dart",
                "backgroundCheck",
            ),
        )
        main.postDelayed(timeout, TIMEOUT_MS)
        return true
    }

    /** The system stopped the run (e.g. the network dropped): try again in a day rather than retry now. */
    override fun onStopJob(params: JobParameters): Boolean {
        finish(System.currentTimeMillis() + DAY_MS)
        return false
    }

    /** Ends the run first, so booking the next one doesn't stop this one. */
    private fun finish(nextRunMs: Long?) {
        val p = params ?: return
        params = null
        main.removeCallbacks(timeout)
        main.post {
            engine?.destroy()
            engine = null
        }
        jobFinished(p, false)
        if (nextRunMs != null) schedule(this, nextRunMs)
    }

    private fun notify(id: Int, title: String, body: String) {
        val manager = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "Shop alerts", NotificationManager.IMPORTANCE_DEFAULT).apply {
                    description = "When a wishlist skin is in your daily shop"
                },
            )
        }
        val open = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        manager.notify(
            id,
            builder
                .setSmallIcon(R.drawable.ic_notification)
                .setColor(0xFFFF4655.toInt())
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(Notification.BigTextStyle().bigText(body))
                .setContentIntent(open)
                .setAutoCancel(true)
                .build(),
        )
    }
}
