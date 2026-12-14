package com.mediroutine.mediroutine

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private lateinit var doseAlarms: MethodChannel
    private var doseResponsesReady = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        doseAlarms = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mediroutine/dose_alarms")
        doseAlarms.setMethodCallHandler { call, result ->
            when (call.method) {
                "replace" -> {
                    DoseAlarmReceiver.replace(applicationContext, call.arguments as String)
                    result.success(null)
                }
                "getResponse" -> {
                    doseResponsesReady = true
                    result.success(DoseAlarmReceiver.takeResponse(this, intent))
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mediroutine/clinic_dialer")
            .setMethodCallHandler { call, result ->
                if (call.method != "dial") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val number = call.arguments as? String
                if (number == null || !Regex("\\+?[0-9]{7,15}").matches(number)) {
                    result.success(false)
                    return@setMethodCallHandler
                }
                try {
                    startActivity(Intent(Intent.ACTION_DIAL, Uri.fromParts("tel", number, null)))
                    result.success(true)
                } catch (_: ActivityNotFoundException) {
                    result.success(false)
                }
            }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (doseResponsesReady) {
            DoseAlarmReceiver.takeResponse(this, intent)?.let {
                doseAlarms.invokeMethod("response", it)
            }
        }
    }
}
