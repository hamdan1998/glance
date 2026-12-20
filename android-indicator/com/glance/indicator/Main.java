package com.glance.indicator;

import android.content.ComponentName;
import android.content.Context;
import android.service.notification.NotificationListenerService;
import android.service.notification.StatusBarNotification;
import java.io.InputStream;
import java.lang.reflect.Constructor;
import java.lang.reflect.Method;
import java.nio.charset.StandardCharsets;
import java.util.Base64;
import java.util.Collections;
import java.util.List;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicReference;

/**
 * Zero-APK Android mirroring status indicator with instant 1-tap stop for Glance.
 *
 * Runs ephemerally inside `adb shell app_process` as `com.android.shell` (which holds pre-granted
 * `POST_NOTIFICATIONS`, `SUBSTITUTE_NOTIFICATION_APP_NAME`, and `STATUS_BAR_SERVICE` permissions
 * across Android 11-17):
 *  - Posts a single silent, tappable notification labeled "Glance" with a crisp custom monochrome
 *    phone+Mac icon in the top status bar and a live elapsed chronometer.
 *  - Uses `NotificationListenerService.registerAsSystemService(...)` at 0% CPU so tapping the
 *    notification on the phone (`REASON_CLICK`) immediately notifies Glance on Mac
 *    (`GLANCE_INDICATOR_STOP_REQUESTED`) to disconnect cleanly.
 *  - If the user taps "Clear all" (`REASON_CANCEL_ALL`), silently re-posts the indicator so
 *    mirroring stays visible; if the Mac disconnects, closes stdin, or Wi-Fi drops, immediately
 *    cancels the notification and unregisters the listener directly on the device before exiting.
 */
public final class Main {
    private static final String PKG = "com.android.shell";
    private static final String CHANNEL_ID = "glance_mirror_live";
    private static final String CHANNEL_NAME = "Glance Mirroring";
    private static final String TAG = "glance_mirror";
    private static final String STOP_ACTION = "com.glance.indicator.ACTION_STOP_MIRRORING";
    private static final int NOTIFICATION_ID = 0x474C4E43; // "GLNC"
    private static final int IMPORTANCE_DEFAULT = 3;       // Visible status-bar icon; silenced via null sound & no vibration
    private static final int VISIBILITY_PUBLIC = 1;
    private static final int ACCENT_COLOR = 0xFF38BDF8;
    private static final int PENDING_INTENT_FLAGS = 0x08000000 | 0x04000000; // FLAG_UPDATE_CURRENT | FLAG_IMMUTABLE

    // 72x72 pure-white alpha-template Glance dual-pane (phone + Mac) status-bar icon PNG
    private static final String ICON_PNG_BASE64 =
        "iVBORw0KGgoAAAANSUhEUgAAAEgAAABICAYAAABV7bNHAAAAAXNSR0IArs4c6QAAADhlWElmTU0AKgAAAAgAAYdpAAQAAAABAAAAGgAAAAAAAqACAAQAAAABAAAASKADAAQAAAABAAAASAAAAACz+WTVAAADp0lEQVR4Ae2aPWsVQRSG96rcwqCVXSCCCVjYWGkU/MBCSZ0yjU2iFhH8BUr+hKBgZ5kuoIVFTERiZWUhiKCgWCRN/MBGr+8Lm83s5Kwzk539yp4DL3d25uyZM8/Onbt3d5JETQkoASWgBJSAElACSkAJCAQGQl2UqtFodBiBLkEz0GnoOHQIasr+ouNt6D30DFofDAZ/8FmvEQw0D32B2mzMj3nyQhZa1BmEzk6gp2XocmGP7WtYQ0qzmE2bUmrRAKVwNtDJpNRRy+s+IL8LEqQoa0I6TTlzugiH124KWpa+blFmEALPo4NH7KnAPqOeqn9R3E2Ia81Eqt3afGkBs+ixWVUaEOAwxj3omBk4LX/D53N0+kloa6QK+U6j44fQWSGBr6ibQL5NXkghrZqrAGkMegtJdtVMJ8oaZAbsQhkz5CfyvFOQK+/bMuslII4ekPiLy3XRNt7UZuYNCHNxCC1CG9B3yMfoR3+eN8x6bU9BAsQ7/jDD4Mahou8smryM54+H9VytN/JZFTJfNXt1ziAE4JVfgaRV34zlKvP8lTSey7c17U5AyPQWVBbOzoAZh/E6Yz6A5iKPJna8yOnlwx3JH4pHZ4Taj6jjXwv+XBbZGBpmoVOWgxTPcunQobCIvUHdUZ8h0A+if858zq3DB0mVX6SFRJdwD/FLqN9Tlfot7WnoUIXPGmQPh/+vQizUPyR25b77AVR5Um3qQAE5roYCUkAOAo5mnUEKyEHA0awzSAE5CDiadQYpIAcBR3PfZ5D0Xp6bHDLrOyC+SLSNO0Ay6y0gPOrgC0QJELfHZNZLQIDDh3l8uyoZ9w5l1jtA6cx5BQLSc3a+el7P6KDg88jV9I9eRsI3EZSq2nw2LzzAQ77ce/nGAYHKSehK1XQ84q/B54nt17uvmA0gPeYGKu4yy80etimgJOHMEXeX9R0QF+QF6Bpmjrg/kYDasAZxc9VLJlOx8Q45/jZg/MrYdj5kIDh52g4Qcn7TvvtZg24EJn090L9b7vbVx/Fv6Db037erbE/96J8zkwAazkGbOYdyB4y1aPZRablcrvLZZsLwuC97la6Ncm/l8xX7YQ4oQjl2vKKULhY1hNT7AHoXEtDD144nbR/2CON0ee308HDwAfTUI06Iix3vBU7eCgng8GWsu7i3qePWIUmwEnDzZtn9iTsLCuMMHQPsXjMGdSA3cUa9Erzy0EHbBhyVkQZTAkpACSgBJaAElIASUAJKQAkoASVQC4F/qvdk0PFQin8AAAAASUVORK5CYII=";

    private static final AtomicBoolean CLEANED_UP = new AtomicBoolean(false);
    private static final AtomicBoolean STOP_SIGNALED = new AtomicBoolean(false);
    private static final AtomicReference<NotificationListenerService> ACTIVE_LISTENER = new AtomicReference<>(null);

    public static void main(String[] args) {
        if (args.length == 0) {
            System.err.println("Usage: Main hold|hold-b64 <title> <text> [appName] | cancel");
            System.exit(2);
            return;
        }

        try {
            prepareLooper();
            final Object nm = getNotificationManager();
            final int userId = resolveCurrentUserId();

            String mode = args[0];
            if ("cancel".equals(mode)) {
                cancelNotification(nm, userId);
                return;
            }

            if ("hold".equals(mode) || "hold-b64".equals(mode)) {
                boolean isB64 = "hold-b64".equals(mode);
                final String title = args.length > 1 ? decodeArg(args[1], isB64) : "Mirroring via Wi-Fi";
                final String text = args.length > 2 ? decodeArg(args[2], isB64) : "Tap to stop · Mac";
                final String appName = args.length > 3 ? decodeArg(args[3], isB64) : "Glance";
                final long startedAtMs = System.currentTimeMillis();

                final Context shellCtx = getShellContext();
                ensureSilentVisibleChannel(nm);

                // Register lightweight system notification listener (0% CPU) to detect 1-tap stop (REASON_CLICK)
                registerStopListener(shellCtx, nm, userId, title, text, appName, startedAtMs);

                Object notification = buildNotification(shellCtx, title, text, appName, startedAtMs);
                enqueueNotification(nm, notification, userId);

                Runtime.getRuntime().addShutdownHook(new Thread(() -> cleanupOnce(nm, userId, true)));

                System.out.println("GLANCE_INDICATOR_READY");
                System.out.flush();

                // Background daemon thread blocks at 0% CPU on stdin until Mac sends quit or closes pipe (disconnect / Wi-Fi drop)
                Thread stdinWatcher = new Thread(() -> {
                    try {
                        InputStream in = System.in;
                        byte[] buf = new byte[64];
                        while (true) {
                            int n = in.read(buf);
                            if (n <= 0) {
                                break;
                            }
                            for (int i = 0; i < n; i++) {
                                if (buf[i] == 'q' || buf[i] == '\n' || buf[i] == 4) {
                                    cleanupOnce(nm, userId, true);
                                    System.exit(0);
                                    return;
                                }
                            }
                        }
                    } catch (Throwable ignored) {
                    } finally {
                        cleanupOnce(nm, userId, true);
                        System.exit(0);
                    }
                }, "glance-stdin-watcher");
                stdinWatcher.setDaemon(true);
                stdinWatcher.start();

                // Main thread runs Android Looper at 0% CPU so onNotificationRemoved dispatches immediately on tap
                Class.forName("android.os.Looper").getMethod("loop").invoke(null);
                return;
            }

            System.err.println("Unknown mode: " + mode);
            System.exit(2);
        } catch (Throwable t) {
            t.printStackTrace(System.err);
            System.exit(1);
        }
    }

    private static void registerStopListener(
        Context shellCtx,
        Object nm,
        int userId,
        String title,
        String text,
        String appName,
        long startedAtMs
    ) {
        try {
            NotificationListenerService listener = new NotificationListenerService() {
                @Override
                public void onNotificationRemoved(StatusBarNotification sbn, RankingMap rankingMap, int reason) {
                    if (sbn == null || CLEANED_UP.get()) {
                        return;
                    }
                    if (!PKG.equals(sbn.getPackageName()) || !TAG.equals(sbn.getTag()) || sbn.getId() != NOTIFICATION_ID) {
                        return;
                    }
                    if (reason == REASON_CLICK) {
                        // User tapped the Glance notification on their phone to stop mirroring!
                        if (STOP_SIGNALED.compareAndSet(false, true)) {
                            System.out.println("GLANCE_INDICATOR_STOP_REQUESTED");
                            System.out.flush();
                            cleanupOnce(nm, userId, false);
                            System.exit(0);
                        }
                    } else if (reason == REASON_CANCEL_ALL) {
                        // User tapped "Clear all" in the shade — keep mirroring reminder visible silently
                        Thread repost = new Thread(() -> {
                            try {
                                Thread.sleep(300);
                                if (!CLEANED_UP.get() && !STOP_SIGNALED.get()) {
                                    Object n = buildNotification(shellCtx, title, text, appName, startedAtMs);
                                    enqueueNotification(nm, n, userId);
                                }
                            } catch (Throwable ignored) {
                            }
                        }, "glance-repost");
                        repost.setDaemon(true);
                        repost.start();
                    }
                }
            };
            listener.registerAsSystemService(
                shellCtx,
                new ComponentName(PKG, "com.glance.indicator.StopListener"),
                userId
            );
            ACTIVE_LISTENER.set(listener);
        } catch (Throwable ignored) {
            // Gracefully degrade to display-only indicator if a custom ROM restricts registerAsSystemService
        }
    }

    private static String decodeArg(String raw, boolean isB64) {
        if (!isB64) {
            return raw;
        }
        return new String(Base64.getDecoder().decode(raw), StandardCharsets.UTF_8);
    }

    private static void cleanupOnce(Object nm, int userId, boolean cancelNotif) {
        if (CLEANED_UP.compareAndSet(false, true)) {
            NotificationListenerService listener = ACTIVE_LISTENER.getAndSet(null);
            if (listener != null) {
                try {
                    listener.unregisterAsSystemService();
                } catch (Throwable ignored) {
                }
            }
            if (cancelNotif) {
                try {
                    cancelNotification(nm, userId);
                } catch (Throwable ignored) {
                }
            }
        }
    }

    private static void prepareLooper() {
        try {
            Class<?> looperClass = Class.forName("android.os.Looper");
            Object mainLooper = looperClass.getMethod("getMainLooper").invoke(null);
            if (mainLooper == null) {
                looperClass.getMethod("prepareMainLooper").invoke(null);
            }
        } catch (Throwable ignored) {
        }
    }

    private static Context getShellContext() throws Exception {
        Class<?> atClass = Class.forName("android.app.ActivityThread");
        Object at = atClass.getMethod("currentActivityThread").invoke(null);
        if (at == null) {
            at = atClass.getMethod("systemMain").invoke(null);
        }
        Object sysCtx = atClass.getMethod("getSystemContext").invoke(at);
        try {
            return (Context) Class.forName("android.content.Context")
                .getMethod("createPackageContext", String.class, int.class)
                .invoke(sysCtx, PKG, 2);
        } catch (Throwable ignored) {
            return (Context) sysCtx;
        }
    }

    private static Object getNotificationManager() throws Exception {
        Class<?> smClass = Class.forName("android.os.ServiceManager");
        Object binder = smClass.getMethod("getService", String.class).invoke(null, "notification");
        if (binder == null) {
            throw new IllegalStateException("Notification service binder unavailable");
        }
        Class<?> stubClass = Class.forName("android.app.INotificationManager$Stub");
        Class<?> iBinderClass = Class.forName("android.os.IBinder");
        return stubClass.getMethod("asInterface", iBinderClass).invoke(null, binder);
    }

    private static int resolveCurrentUserId() {
        try {
            Class<?> amClass = Class.forName("android.app.ActivityManager");
            Object res = amClass.getMethod("getCurrentUser").invoke(null);
            if (res instanceof Integer) {
                return (Integer) res;
            }
        } catch (Throwable ignored) {
        }
        return 0;
    }

    private static void ensureSilentVisibleChannel(Object nm) throws Exception {
        Class<?> channelClass = Class.forName("android.app.NotificationChannel");
        Constructor<?> ctor = channelClass.getConstructor(String.class, CharSequence.class, int.class);
        Object channel = ctor.newInstance(CHANNEL_ID, CHANNEL_NAME, IMPORTANCE_DEFAULT);

        try {
            channelClass.getMethod("setShowBadge", boolean.class).invoke(channel, false);
        } catch (Throwable ignored) {
        }
        try {
            channelClass.getMethod("enableVibration", boolean.class).invoke(channel, false);
        } catch (Throwable ignored) {
        }
        try {
            channelClass.getMethod("enableLights", boolean.class).invoke(channel, false);
        } catch (Throwable ignored) {
        }
        try {
            Class<?> uriClass = Class.forName("android.net.Uri");
            Class<?> audioAttrClass = Class.forName("android.media.AudioAttributes");
            channelClass.getMethod("setSound", uriClass, audioAttrClass).invoke(channel, null, null);
        } catch (Throwable ignored) {
        }

        Class<?> sliceClass = Class.forName("android.content.pm.ParceledListSlice");
        Object slice = sliceClass.getConstructor(List.class).newInstance(Collections.singletonList(channel));

        for (Method m : nm.getClass().getMethods()) {
            if ("createNotificationChannels".equals(m.getName()) && m.getParameterCount() == 2) {
                m.invoke(nm, PKG, slice);
                return;
            }
        }
    }

    private static Object buildNotification(
        Context shellCtx,
        String title,
        String text,
        String appName,
        long startedAtMs
    ) throws Exception {
        Class<?> contextClass = Class.forName("android.content.Context");
        Class<?> builderClass = Class.forName("android.app.Notification$Builder");
        Object builder = builderClass.getConstructor(contextClass, String.class).newInstance(shellCtx, CHANNEL_ID);

        // Custom crisp white Glance icon in top Android status bar
        try {
            byte[] pngBytes = Base64.getDecoder().decode(ICON_PNG_BASE64);
            Class<?> iconClass = Class.forName("android.graphics.drawable.Icon");
            Object icon = iconClass.getMethod("createWithData", byte[].class, int.class, int.class)
                .invoke(null, pngBytes, 0, pngBytes.length);
            builderClass.getMethod("setSmallIcon", iconClass).invoke(builder, icon);
        } catch (Throwable ignored) {
            builderClass.getMethod("setSmallIcon", int.class).invoke(builder, 0x01080077);
        }

        builderClass.getMethod("setContentTitle", CharSequence.class).invoke(builder, title);
        builderClass.getMethod("setContentText", CharSequence.class).invoke(builder, text);
        // Auto-cancel on tap so tapping the notification collapses the shade & fires REASON_CLICK to our listener
        builderClass.getMethod("setOngoing", boolean.class).invoke(builder, false);
        builderClass.getMethod("setAutoCancel", boolean.class).invoke(builder, true);
        builderClass.getMethod("setOnlyAlertOnce", boolean.class).invoke(builder, true);
        builderClass.getMethod("setShowWhen", boolean.class).invoke(builder, true);
        builderClass.getMethod("setUsesChronometer", boolean.class).invoke(builder, true);
        builderClass.getMethod("setWhen", long.class).invoke(builder, startedAtMs);
        builderClass.getMethod("setCategory", String.class).invoke(builder, "status");
        builderClass.getMethod("setVisibility", int.class).invoke(builder, VISIBILITY_PUBLIC);
        builderClass.getMethod("setColor", int.class).invoke(builder, ACCENT_COLOR);

        // Attach a PendingIntent so tapping the notification triggers Android's onNotificationClick -> REASON_CLICK
        try {
            Class<?> intentCls = Class.forName("android.content.Intent");
            Object stopIntent = intentCls.getConstructor(String.class).newInstance(STOP_ACTION);
            intentCls.getMethod("setPackage", String.class).invoke(stopIntent, PKG);

            Class<?> piCls = Class.forName("android.app.PendingIntent");
            Object pi = piCls.getMethod("getBroadcast", contextClass, int.class, intentCls, int.class)
                .invoke(null, shellCtx, NOTIFICATION_ID, stopIntent, PENDING_INTENT_FLAGS);
            builderClass.getMethod("setContentIntent", piCls).invoke(builder, pi);
        } catch (Throwable ignored) {
        }

        // Display "Glance" instead of "Shell" via pre-granted SUBSTITUTE_NOTIFICATION_APP_NAME
        Class<?> bundleClass = Class.forName("android.os.Bundle");
        Object extras = bundleClass.getConstructor().newInstance();
        bundleClass.getMethod("putString", String.class, String.class).invoke(extras, "android.substName", appName);
        builderClass.getMethod("addExtras", bundleClass).invoke(builder, extras);

        return builderClass.getMethod("build").invoke(builder);
    }

    private static void enqueueNotification(Object nm, Object notification, int userId) throws Exception {
        for (Method m : nm.getClass().getMethods()) {
            if ("enqueueNotificationWithTag".equals(m.getName()) && m.getParameterCount() == 6) {
                m.invoke(nm, PKG, PKG, TAG, NOTIFICATION_ID, notification, userId);
                return;
            }
        }
        throw new NoSuchMethodException("INotificationManager.enqueueNotificationWithTag(6) not found");
    }

    private static void cancelNotification(Object nm, int userId) throws Exception {
        for (Method m : nm.getClass().getMethods()) {
            if ("cancelNotificationWithTag".equals(m.getName())) {
                int count = m.getParameterCount();
                if (count == 5) {
                    m.invoke(nm, PKG, PKG, TAG, NOTIFICATION_ID, userId);
                    return;
                } else if (count == 4) {
                    m.invoke(nm, PKG, TAG, NOTIFICATION_ID, userId);
                    return;
                }
            }
        }
    }
}
