package com.tarekmarket.app.admin;

import com.google.firebase.messaging.FirebaseMessagingService;
import com.google.firebase.messaging.RemoteMessage;

import java.util.Map;

/** استقبال إشعارات الإدارة: طلب دليفري جديد أو روشتة جديدة. */
public class AdminMessagingService extends FirebaseMessagingService {

    @Override
    public void onNewToken(String token) {
        FcmRegistrar.saveDeviceToken(this, token);
        FcmRegistrar.registerAsync(this);
    }

    @Override
    public void onMessageReceived(RemoteMessage message) {
        String title = getString(R.string.app_name);
        String body = getString(R.string.push_default_body);
        if (message.getNotification() != null) {
            if (message.getNotification().getTitle() != null) title = message.getNotification().getTitle();
            if (message.getNotification().getBody() != null) body = message.getNotification().getBody();
        }
        Map<String, String> data = message.getData();
        if (data.get("title") != null) title = data.get("title");
        if (data.get("body") != null) body = data.get("body");
        Notifications.show(this, title, body, Notifications.tabFor(data.get("kind")));
    }
}
