package dev.desklaunch.android;

import android.content.ComponentName;
import android.content.Context;
import android.service.quicksettings.Tile;
import android.service.quicksettings.TileService;

public final class LaunchTile extends TileService {
    static void refresh(Context context) {
        TileService.requestListeningState(context, new ComponentName(context, LaunchTile.class));
    }

    @Override public void onStartListening() { update(); }

    @Override public void onClick() {
        if (isLocked()) {
            unlockAndRun(this::toggle);
        } else {
            toggle();
        }
    }

    private void toggle() {
        Session.toggle(this);
        update();
    }

    private void update() {
        Tile tile = getQsTile();
        if (tile == null) return;
        String state = Session.state();
        tile.setLabel("DeskLaunch");
        tile.setState("idle".equals(state) ? Tile.STATE_INACTIVE : Tile.STATE_ACTIVE);
        tile.setSubtitle(switch (state) {
            case "pending" -> "Waiting for computer";
            case "active" -> "Desktop open · Tap to stop";
            default -> "Open desktop";
        });
        tile.updateTile();
    }
}
