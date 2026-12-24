package dev.desklaunch.android;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.database.Cursor;
import android.net.Uri;
import android.os.Binder;
import android.os.Bundle;

public final class HostBridge extends ContentProvider {
    @Override public boolean onCreate() { return true; }

    @Override public Bundle call(String method, String arg, Bundle extras) {
        if (Binder.getCallingUid() != 2000) throw new SecurityException("Authorized Android Debug Bridge required");
        Bundle result = new Bundle();
        if ("status".equals(method)) {
            synchronized (Session.class) {
                result.putString("state", Session.state());
                result.putString("request", Session.request());
            }
            return result;
        }
        if (method.matches("alerts|clip|ring|quiet")) {
            result.putString("payload", Sync.call(getContext(),method,arg));
            return result;
        }
        String[] fields = arg == null ? new String[0] : arg.split(":", -1);
        if (fields.length != 2 || !fields[0].matches("[0-9a-f-]{36}") || !fields[1].matches("[0-9a-f]{32}")) {
            result.putBoolean("accepted", false);
            return result;
        }
        boolean accepted = switch (method) {
            case "claim" -> Session.claim(getContext(), fields[0], fields[1]);
            case "heartbeat" -> Session.heartbeat(fields[0], fields[1]);
            case "release" -> Session.release(getContext(), fields[0], fields[1]);
            default -> false;
        };
        result.putBoolean("accepted", accepted);
        return result;
    }

    @Override public Cursor query(Uri uri, String[] p, String s, String[] a, String o) { return null; }
    @Override public String getType(Uri uri) { return null; }
    @Override public Uri insert(Uri uri, ContentValues values) { throw new UnsupportedOperationException(); }
    @Override public int update(Uri uri, ContentValues values, String s, String[] a) { throw new UnsupportedOperationException(); }
    @Override public int delete(Uri uri, String s, String[] a) { throw new UnsupportedOperationException(); }
}
