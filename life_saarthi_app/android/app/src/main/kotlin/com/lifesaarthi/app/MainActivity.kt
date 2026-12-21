package com.lifesaarthi.app

import android.content.ActivityNotFoundException
import android.content.Intent
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val bridgeName = "com.lifesaarthi.app/notification-review"
    private var bridge: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        bridge = MethodChannel(messenger, bridgeName).also { control ->
            control.setMethodCallHandler { call, result ->
                val token = call.argument<String>("token").orEmpty()
                val pkg = call.argument<String>("source").orEmpty()
                when (call.method) {
                    "status" -> result.success(mapOf("granted" to ReviewIntake.granted(this),
                        "connected" to ReviewIntake.connected, "trusted" to ReviewIntake.trusted(this, pkg)))
                    "preview" -> {
                        val bank = pkg == ReviewAlertParser.YONO
                        val rows = listOf(
                            (if (bank) "Debited" else "Paid") + " INR 12.34 to Sample Merchant a/c XX1234 UPI ref 000000000001",
                            (if (bank) "Credited" else "Received") + " INR 25.01 from Sample Person a/c XX1234 UPI ref 000000000002"
                        ).mapIndexedNotNull { index, body ->
                            ReviewAlertParser.parse(pkg, "Transaction successful", body)?.apply {
                                put("delivery", "synthetic-$index")
                                put("posted", 1797811200000L)
                            }
                        }
                        result.success(rows + rows.take(1))
                    }
                    "settings" -> try {
                        startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                        result.success(true)
                    } catch (_: ActivityNotFoundException) { result.success(false) }
                    "begin" -> result.success(token.isNotEmpty() && ReviewIntake.begin(this, pkg, token,
                        MethodChannel(messenger, "$bridgeName/$token")))
                    "stop" -> { ReviewIntake.stop(token); result.success(null) }
                    "drain" -> result.success(ReviewIntake.drain(this, token))
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        ReviewIntake.stop()
        bridge?.setMethodCallHandler(null)
        bridge = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
