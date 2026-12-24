package dev.desklaunch.android;

import android.service.notification.NotificationListenerService;
import android.app.Notification;
import org.json.*;

public final class Alerts extends NotificationListenerService {
    static volatile Alerts current;
    public void onListenerConnected() { current = this; }
    public void onListenerDisconnected() { current = null; }
    static String snapshot() {
        JSONArray rows = new JSONArray();
        try {
            for (var item : current.getActiveNotifications()) {
                Notification n = item.getNotification();
                if (n.visibility == Notification.VISIBILITY_SECRET || (n.flags & Notification.FLAG_GROUP_SUMMARY)!=0) continue;
                rows.put(new JSONArray().put(item.getPackageName())
                    .put(limit(n.extras.getCharSequence(Notification.EXTRA_TITLE)))
                    .put(limit(n.extras.getCharSequence(Notification.EXTRA_TEXT))));
                if (rows.length() >= 40) break;
            }
        } catch (Exception unavailable) { return ""; }
        return rows.toString();
    }
    static String limit(CharSequence text) {
        return text == null ? "" : text.subSequence(0,Math.min(180,text.length())).toString();
    }
}
