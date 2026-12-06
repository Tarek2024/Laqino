package com.tarekmarket.app.admin;

import android.content.Context;
import android.content.SharedPreferences;
import android.util.Log;

import com.google.firebase.FirebaseApp;
import com.google.firebase.messaging.FirebaseMessaging;

import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;

/**
 * بيسجّل توكن جهاز الإدارة عند السيرفر بنفس الـAPI بتاع التطبيق الأساسي
 * (POST /api/fcm/register بتوكن الجلسة + توكن الجهاز)، ويشيله عند الخروج.
 */
final class FcmRegistrar {

    private static final String TAG = "LaqinoAdmin";
    private static final String PREFS = "laqino_admin";
    private static final String KEY_AUTH = "auth_token";
    private static final String KEY_FCM = "fcm_token";
    private static final String BASE = "https://laqino.tech/api/fcm/";

    private FcmRegistrar() {
    }

    private static SharedPreferences prefs(Context context) {
        return context.getApplicationContext().getSharedPreferences(PREFS, Context.MODE_PRIVATE);
    }

    /** من الصفحة: توكن الجلسة الحالي (فاضي = خرج من الحساب). */
    static void onAuthToken(Context context, String authToken) {
        if (!BuildConfig.FCM_ENABLED) return;
        String token = authToken == null ? "" : authToken.trim();
        prefs(context).edit().putString(KEY_AUTH, token).apply();
        if (token.isEmpty()) {
            String device = prefs(context).getString(KEY_FCM, "");
            if (device != null && !device.isEmpty()) {
                post(context, "unregister", device);
            }
            return;
        }
        registerAsync(context);
    }

    static void saveDeviceToken(Context context, String token) {
        if (token == null || token.isEmpty()) return;
        prefs(context).edit().putString(KEY_FCM, token).apply();
    }

    static void registerAsync(Context context) {
        if (!BuildConfig.FCM_ENABLED) return;
        final Context app = context.getApplicationContext();
        if (FirebaseApp.getApps(app).isEmpty()) {
            Log.w(TAG, "Firebase not configured in this build; skipping push registration");
            return;
        }
        try {
            FirebaseMessaging.getInstance().getToken()
                    .addOnSuccessListener(token -> {
                        saveDeviceToken(app, token);
                        post(app, "register", token);
                    })
                    .addOnFailureListener(e -> Log.w(TAG, "FCM token unavailable", e));
        } catch (Exception e) {
            Log.w(TAG, "FCM init failed", e);
        }
    }

    private static void post(Context context, String path, String deviceToken) {
        final String auth = prefs(context).getString(KEY_AUTH, "");
        if (auth == null || auth.isEmpty() || deviceToken == null || deviceToken.isEmpty()) return;
        final String url = BASE + path;
        final String body = "{\"token\":\"" + deviceToken + "\",\"platform\":\"android\"}";
        new Thread(() -> {
            HttpURLConnection conn = null;
            try {
                conn = (HttpURLConnection) new URL(url).openConnection();
                conn.setConnectTimeout(8000);
                conn.setReadTimeout(8000);
                conn.setRequestMethod("POST");
                conn.setRequestProperty("Content-Type", "application/json; charset=utf-8");
                conn.setRequestProperty("Authorization", "Bearer " + auth);
                conn.setDoOutput(true);
                try (OutputStream out = conn.getOutputStream()) {
                    out.write(body.getBytes(StandardCharsets.UTF_8));
                }
                Log.i(TAG, path + " -> HTTP " + conn.getResponseCode());
            } catch (Exception e) {
                Log.w(TAG, "push token sync failed: " + path, e);
            } finally {
                if (conn != null) conn.disconnect();
            }
        }, "fcm-sync").start();
    }
}
