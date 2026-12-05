package com.tarekmarket.laqino

import android.app.NotificationChannel
import android.app.NotificationManager
import android.media.AudioAttributes
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // القناة بتتنشأ من هنا (كود أندرويد أصلي) بدل ما نضيف مكتبة إشعارات:
        // نفس اسم القناة اللي السيرفر بيبعت عليها (domains/fcm.py: laqino_alerts).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "createChannels") {
                    createChannels()
                    result.success(true)
                } else if (call.method == "appId") {
                    // نسخة التطبيق (preview / app) من الـapplicationId الحقيقي.
                    result.success(packageName)
                } else {
                    result.notImplemented()
                }
            }
        // كمان عند فتح التطبيق: الإشعار ممكن يوصل قبل أي نداء من Dart.
        createChannels()
    }

    /**
     * تنبيهات لاقينو بأهمية عالية وصوت افتراضي.
     * من غير القناة دي، أندرويد 8+ بيعمل قناة بديلة بأهمية واطية (أو يخفي
     * التنبيه) لما السيرفر يبعت على channel_id مش موجود.
     */
    private fun createChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = getSystemService(NOTIFICATION_SERVICE) as? NotificationManager ?: return
        val soundAttributes = AudioAttributes.Builder()
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .setUsage(AudioAttributes.USAGE_NOTIFICATION)
            .build()
        val channel = NotificationChannel(
            CHANNEL_ID,
            "تنبيهات لاقينو",
            NotificationManager.IMPORTANCE_HIGH
        ).apply {
            description = "طلبات وتحديثات لاقينو"
            enableVibration(true)
            enableLights(true)
            setShowBadge(true)
            setSound(android.provider.Settings.System.DEFAULT_NOTIFICATION_URI, soundAttributes)
        }
        // createNotificationChannel آمنة تتنده كل مرة: بتحدّث الوصف بس ومش
        // بترجّع أهمية القناة لتحت لو المستخدم غيّرها بنفسه.
        nm.createNotificationChannel(channel)
    }

    companion object {
        private const val CHANNEL = "laqino/notifications"
        private const val CHANNEL_ID = "laqino_alerts"
    }
}
