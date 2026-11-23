package dev.personal.valo_companion

import android.os.Process
import android.os.SystemClock
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Two values Dart can't get without path_provider (which needs NDK 28) or a native call.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "valo/platform").setMethodCallHandler { call, result ->
            when (call.method) {
                "filesDir" -> result.success(filesDir.absolutePath)
                // Readable over USB with plain `adb pull` (DIAG builds save Riot payloads here).
                "externalFilesDir" -> result.success(getExternalFilesDir(null)?.absolutePath)
                "msSinceProcessStart" -> result.success(SystemClock.elapsedRealtime() - Process.getStartElapsedRealtime())
                else -> result.notImplemented()
            }
        }
    }
}
