package com.lifesaarthi.app

import android.app.Notification
import android.app.NotificationManager
import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Process
import android.provider.Settings
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import io.flutter.plugin.common.MethodChannel
import java.security.MessageDigest

// The listener and Flutter activity run in the same application process.
// All entry points run on the Android main thread (app min SDK 24).
internal object ReviewIntake {
    private val pins = mapOf(
        ReviewAlertParser.PHONEPE to BuildConfig.AT_CERT_PHONEPE,
        ReviewAlertParser.GPAY to BuildConfig.AT_CERT_GPAY,
        ReviewAlertParser.YONO to BuildConfig.AT_CERT_YONO
    )
    var connected = false
    private var source: String? = null
    private var generation: String? = null
    private var channel: MethodChannel? = null
    private var since = 0L
    private val queue = ArrayDeque<Map<String, Any?>>()
    private var notified = false
    private var overflow = false

    fun granted(context: Context): Boolean {
        val component = ComponentName(context, ReviewNotificationListener::class.java)
        if (Build.VERSION.SDK_INT >= 27) {
            return context.getSystemService(NotificationManager::class.java)
                .isNotificationListenerAccessGranted(component)
        }
        return Settings.Secure.getString(context.contentResolver, "enabled_notification_listeners")
            .orEmpty().split(':').any { ComponentName.unflattenFromString(it) == component }
    }

    @Suppress("DEPRECATION")
    fun trusted(context: Context, pkg: String): Boolean {
        val pin = pins[pkg] ?: return false
        return try {
            val signatures = if (Build.VERSION.SDK_INT >= 28) {
                context.packageManager.getPackageInfo(pkg, PackageManager.GET_SIGNING_CERTIFICATES)
                    .signingInfo?.apkContentsSigners
            } else {
                context.packageManager.getPackageInfo(pkg, PackageManager.GET_SIGNATURES).signatures
            }
            val signer = signatures?.singleOrNull() ?: return false
            val bytes = MessageDigest.getInstance("SHA-256").digest(signer.toByteArray())
            ReviewAlertParser.pinTrusted(pin, bytes.joinToString("") { "%02x".format(it) })
        } catch (_: PackageManager.NameNotFoundException) { false }
    }

    fun begin(context: Context, pkg: String, token: String, target: MethodChannel): Boolean {
        if (!connected || !granted(context) || !trusted(context, pkg)) return false
        stop()
        source = pkg
        generation = token
        channel = target
        since = System.currentTimeMillis()
        return true
    }

    fun stop(token: String? = null) {
        if (token != null && token != generation) return
        val previous = channel
        channel = null
        generation = null
        source = null
        queue.clear()
        notified = false
        overflow = false
        previous?.invokeMethod("stopped", null)
    }

    fun drain(context: Context, token: String): Map<String, Any>? {
        if (token != generation) return null
        if (!granted(context)) { stop(); return null }
        val batch = mapOf("alerts" to queue.toList(), "overflow" to overflow)
        queue.clear()
        overflow = false
        notified = false
        return batch
    }

    fun posted(context: Context, item: StatusBarNotification) {
        val pkg = source ?: return
        if (item.packageName != pkg || item.user != Process.myUserHandle() || item.postTime < since) return
        if (!connected || !granted(context) || !trusted(context, pkg)) { stop(); return }
        if (Build.VERSION.SDK_INT >= 29 && item.opPkg != pkg) return
        val notification = item.notification
        if (notification.flags and (Notification.FLAG_GROUP_SUMMARY or Notification.FLAG_ONGOING_EVENT) != 0) return
        val extras = notification.extras ?: return
        val title = extras.getCharSequence(Notification.EXTRA_TITLE) ?: return
        val body = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)
            ?: extras.getCharSequence(Notification.EXTRA_TEXT) ?: return
        if (title.length > 60 || body.length > 240) return
        val alert = ReviewAlertParser.parse(pkg, title.toString(), body.toString()) ?: return
        alert["posted"] = item.postTime
        // Never export the publisher's notification tag or raw delivery key:
        // only the versioned SHA-256 derived identity (section 6.1, D14)
        // crosses this boundary.
        alert["delivery"] = ReviewDeliveryKeys.of(pkg, item.key)
        if (queue.size < 64) queue.addLast(alert) else overflow = true
        if (!notified) {
            notified = true
            channel?.invokeMethod("available", null)
        }
    }
}

class ReviewNotificationListener : NotificationListenerService() {
    override fun onListenerConnected() { ReviewIntake.connected = true }
    override fun onListenerDisconnected() {
        ReviewIntake.connected = false
        ReviewIntake.stop()
    }
    override fun onDestroy() {
        onListenerDisconnected()
        super.onDestroy()
    }
    override fun onNotificationPosted(item: StatusBarNotification) { ReviewIntake.posted(this, item) }
}
