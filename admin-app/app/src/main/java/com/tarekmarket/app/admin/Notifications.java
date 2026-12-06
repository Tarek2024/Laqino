package com.tarekmarket.app.admin;

import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.os.Build;

import androidx.core.app.NotificationCompat;
import androidx.core.app.NotificationManagerCompat;

/** قناة إشعارات الإدارة + عرض الإشعار + فتح الشاشة الصح عند الضغط. */
final class Notifications {

    static final String CHANNEL_ID = "laqino_alerts";   // نفس الـchannel_id اللي السيرفر بيبعته
    private static final String CHANNEL_NAME = "تنبيهات الإدارة";

    private Notifications() {
    }

    static void ensureChannel(Context context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return;
        NotificationManager manager = context.getSystemService(NotificationManager.class);
        if (manager == null) return;
        NotificationChannel channel = new NotificationChannel(CHANNEL_ID, CHANNEL_NAME,
                NotificationManager.IMPORTANCE_HIGH);
        channel.setDescription("طلبات الدليفري والروشتات الجديدة");
        manager.createNotificationChannel(channel);
    }

    /** القسم اللي اللوحة بتفتح عليه: الطلبات لطلب الدليفري، الروشتات للروشتة. */
    static String tabFor(String kind) {
        if (kind == null) return null;
        if ("admin_rx".equals(kind)) return "rx";
        if ("admin_delivery".equals(kind)) return "orders";
        return null;
    }

    static void show(Context context, String title, String body, String tab) {
        ensureChannel(context);
        if (!NotificationManagerCompat.from(context).areNotificationsEnabled()) return;
        Intent open = new Intent(context, MainActivity.class);
        open.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP
                | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        if (tab != null) open.putExtra(MainActivity.EXTRA_TAB, tab);
        int flags = PendingIntent.FLAG_UPDATE_CURRENT;
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) flags |= PendingIntent.FLAG_IMMUTABLE;
        PendingIntent pending = PendingIntent.getActivity(context, (int) (System.currentTimeMillis() % 100000), open, flags);
        NotificationCompat.Builder builder = new NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(R.drawable.ic_stat_admin)
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(new NotificationCompat.BigTextStyle().bigText(body))
                .setAutoCancel(true)
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setContentIntent(pending);
        try {
            NotificationManagerCompat.from(context).notify((int) (System.currentTimeMillis() % 100000), builder.build());
        } catch (SecurityException ignored) {
            // إذن الإشعارات مرفوض من المستخدم: مفيش حاجة نعملها
        }
    }
}
