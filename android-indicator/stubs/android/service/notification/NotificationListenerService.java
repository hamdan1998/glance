package android.service.notification;

import android.content.ComponentName;
import android.content.Context;
import android.os.RemoteException;

public abstract class NotificationListenerService {
    public static final int REASON_CLICK = 1;
    public static final int REASON_CANCEL = 2;
    public static final int REASON_CANCEL_ALL = 3;

    public static class RankingMap {}

    public void onListenerConnected() {}
    public void onNotificationRemoved(StatusBarNotification sbn, RankingMap rankingMap, int reason) {}
    public void registerAsSystemService(Context context, ComponentName componentName, int currentUser) throws RemoteException {}
    public void unregisterAsSystemService() throws RemoteException {}
}
