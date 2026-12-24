package dev.desklaunch.android;

import android.content.*;
import android.app.KeyguardManager;
import android.util.Base64;
import java.nio.charset.StandardCharsets;

final class Sync {
    static volatile boolean enabled, focused;
    static String last, outgoing="", incoming="";
    static android.media.Ringtone tone;
    static boolean unlocked(Context c) {
        return !c.getSystemService(KeyguardManager.class).isDeviceLocked();
    }
    static synchronized void tick(MainActivity a) {
        if (!enabled || !a.hasWindowFocus() || !unlocked(a)) return;
        ClipboardManager m=a.getSystemService(ClipboardManager.class);
        if (!incoming.isEmpty()) {
            last=incoming;
            incoming="";
            m.setPrimaryClip(ClipData.newPlainText("DeskLaunch",last));
            return;
        }
        ClipData clip=m.getPrimaryClip();
        if (clip==null || clip.getItemCount()!=1) { last=""; return; }
        var extras=clip.getDescription().getExtras();
        if (extras!=null && extras.getBoolean(ClipDescription.EXTRA_IS_SENSITIVE,false)) return;
        CharSequence t=clip.getItemAt(0).getText();
        if (t!=null && t.length()<=8000 && !t.toString().equals(last)) {
            if (last!=null) outgoing=t.toString();
            last=t.toString();
        }
    }
    static synchronized void reset() { last=null; incoming=outgoing=""; }
    static synchronized String call(Context c,String method,String arg) {
        if ("ring".equals(method)) {
            if (tone!=null) tone.stop();
            tone=android.media.RingtoneManager.getRingtone(c,android.provider.Settings.System.DEFAULT_RINGTONE_URI);
            if (tone==null) return "";
            tone.play();
            var playing=tone;
            new android.os.Handler(c.getMainLooper()).postDelayed(playing::stop,15000);
            return "ok";
        }
        if ("quiet".equals(method)) { if(tone!=null) tone.stop(); return "ok"; }
        if (!unlocked(c)) return "";
        String data="";
        if ("alerts".equals(method)) data=Alerts.snapshot();
        if ("clip".equals(method) && enabled && focused) {
            if (arg!=null && arg.length()<45000) {
                incoming=new String(Base64.decode(arg,Base64.DEFAULT),StandardCharsets.UTF_8);
                outgoing="";
            }
            data=outgoing;
            outgoing="";
        }
        return Base64.encodeToString(data.getBytes(StandardCharsets.UTF_8),Base64.NO_WRAP);
    }
}
