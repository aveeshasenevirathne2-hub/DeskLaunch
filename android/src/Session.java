package dev.desklaunch.android;

import android.content.Context;
import android.os.SystemClock;
import java.util.UUID;

final class Session {
    static final String AUTHORITY = "dev.desklaunch.android.bridge";
    private static String request;
    private static String owner;
    private static long expiration;
    private static String state = "idle";

    private Session() {}

    static synchronized String state() {
        if (expiration != 0 && SystemClock.elapsedRealtime() >= expiration) finish();
        return state;
    }

    static synchronized String request() {
        state();
        return request == null ? "-" : request;
    }

    static synchronized void toggle(Context context) {
        if ("idle".equals(state())) {
            request = UUID.randomUUID().toString();
            expiration = SystemClock.elapsedRealtime() + 120_000;
            state = "pending";
        } else {
            finish();
        }
        LaunchTile.refresh(context);
    }

    static synchronized boolean claim(Context context, String session, String host) {
        if (!"pending".equals(state()) || !session.equals(request)) return false;
        owner = host;
        expiration = SystemClock.elapsedRealtime() + 30_000;
        state = "active";
        LaunchTile.refresh(context);
        return true;
    }

    static synchronized boolean heartbeat(String session, String host) {
        if (!"active".equals(state()) || !session.equals(request) || !host.equals(owner)) return false;
        expiration = SystemClock.elapsedRealtime() + 30_000;
        return true;
    }

    static synchronized boolean release(Context context, String session, String host) {
        if (!heartbeat(session, host)) return false;
        finish();
        LaunchTile.refresh(context);
        return true;
    }

    private static void finish() {
        request = null;
        owner = null;
        expiration = 0;
        state = "idle";
    }
}
