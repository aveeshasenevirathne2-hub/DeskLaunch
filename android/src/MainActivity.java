package dev.desklaunch.android;

import android.app.Activity;
import android.app.ActivityOptions;
import android.app.StatusBarManager;
import android.content.ComponentName;
import android.content.Intent;
import android.content.pm.ResolveInfo;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.Icon;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.provider.Settings;
import android.view.Display;
import android.view.Gravity;
import android.view.WindowInsets;
import android.widget.Button;
import android.widget.GridLayout;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import java.util.Comparator;
import java.util.List;

public class MainActivity extends Activity {
    private final Handler handler = new Handler(Looper.getMainLooper());
    private TextView stateLabel;
    private Button sessionButton;

    private final Runnable tick = new Runnable() {
        @Override public void run() {
            if (stateLabel != null) {
                Sync.tick(MainActivity.this);
                String state = Session.state();
                stateLabel.setText(switch (state) {
                    case "active" -> "Desktop session open";
                    case "pending" -> "Waiting for your computer";
                    default -> "Ready to connect";
                });
                sessionButton.setText("idle".equals(state) ? "Open desktop" : "Stop request or session");
                handler.postDelayed(this, 900);
            }
        }
    };

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        if (this instanceof WorkspaceActivity || getDisplay() != null && getDisplay().getDisplayId() != Display.DEFAULT_DISPLAY) {
            renderWorkspace();
        } else {
            renderSetup();
        }
    }

    @Override protected void onResume() {
        super.onResume();
        handler.removeCallbacks(tick);
        handler.post(tick);
    }

    @Override public void onWindowFocusChanged(boolean focus) {
        super.onWindowFocusChanged(focus);
        if (stateLabel != null) { Sync.focused=focus; if (!focus) Sync.reset(); else Sync.tick(this); }
    }
    @Override protected void onPause() {
        handler.removeCallbacks(tick);
        Sync.reset();
        super.onPause();
    }

    private void renderSetup() {
        LinearLayout view = root();
        view.addView(text("DeskLaunch", 34, true));
        view.addView(text("Android workspace", 17, false));
        LinearLayout card = new LinearLayout(this);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setPadding(dp(19), dp(19), dp(19), dp(19));
        card.setBackground(shape(0xff23334f, 24));
        stateLabel = text("", 22, true);
        card.addView(stateLabel);
        card.addView(text("Start the DeskLaunch companion on your computer, then connect Android by USB or Wireless debugging.", 15, false));
        sessionButton = button("Open desktop", () -> {
            Session.toggle(this);
            handler.removeCallbacks(tick);
            handler.post(tick);
        });
        card.addView(sessionButton);
        LinearLayout.LayoutParams panel = new LinearLayout.LayoutParams(-1, -2);
        panel.topMargin = dp(20);
        view.addView(card, panel);
        view.addView(text("Mac sharing", 21, true));
        android.widget.Switch clip=new android.widget.Switch(this);
        clip.setText("Sync clipboard while open");
        clip.setChecked(Sync.enabled);
        clip.setOnCheckedChangeListener((v,b)->{Sync.reset(); Sync.enabled=b;});
        view.addView(clip);
        view.addView(button("Notification access", () -> startActivity(new Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))));
        view.addView(button("Add Quick Settings tile", this::addTile));
        view.addView(button("Open developer options", () -> {
            try {
                startActivity(new Intent(Settings.ACTION_APPLICATION_DEVELOPMENT_SETTINGS));
            } catch (android.content.ActivityNotFoundException error) {
                startActivity(new Intent(Settings.ACTION_SETTINGS));
            }
        }));
        view.addView(text("Once connected, tap DeskLaunch in Quick Settings. Tap again to close the desktop window.", 15, false));
    }

    private void addTile() {
        StatusBarManager manager = getSystemService(StatusBarManager.class);
        manager.requestAddTileService(new ComponentName(this, LaunchTile.class),
                "DeskLaunch", Icon.createWithResource(this, R.drawable.desk), getMainExecutor(),
                result -> android.widget.Toast.makeText(this,
                        "Check Quick Settings for DeskLaunch.", android.widget.Toast.LENGTH_SHORT).show());
    }

    private void renderWorkspace() {
        LinearLayout view = root();
        view.addView(text("Android workspace", 28, true));
        view.addView(text("Open an app on this display.", 14, false));
        Intent category = new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER);
        List<ResolveInfo> activities = getPackageManager().queryIntentActivities(category, 0);
        activities.sort(Comparator.comparing(item -> item.loadLabel(getPackageManager()).toString(), String.CASE_INSENSITIVE_ORDER));
        GridLayout grid = new GridLayout(this);
        int columns = Math.min(7, Math.max(2, getResources().getConfiguration().screenWidthDp / 144));
        grid.setColumnCount(columns);
        int index = 0;
        for (ResolveInfo activity : activities) {
            if (activity.activityInfo.packageName.equals(getPackageName())) continue;
            Button item = button(activity.loadLabel(getPackageManager()).toString(), () -> openOnDisplay(activity));
            item.setSingleLine(true);
            item.setEllipsize(android.text.TextUtils.TruncateAt.END);
            GridLayout.LayoutParams cells = new GridLayout.LayoutParams(
                    GridLayout.spec(index / columns), GridLayout.spec(index % columns, 1, 1f));
            cells.width = 0;
            cells.setMargins(dp(4), dp(3), dp(4), dp(3));
            grid.addView(item, cells);
            index++;
        }
        view.addView(grid);
    }

    private void openOnDisplay(ResolveInfo target) {
        Intent launch = new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
                .setClassName(target.activityInfo.packageName, target.activityInfo.name)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        try {
            startActivity(launch, ActivityOptions.makeBasic().setLaunchDisplayId(getDisplay().getDisplayId()).toBundle());
        } catch (RuntimeException error) {
            android.widget.Toast.makeText(this, "This app cannot open on the workspace display.", android.widget.Toast.LENGTH_SHORT).show();
        }
    }

    private LinearLayout root() {
        ScrollView scroll = new ScrollView(this);
        scroll.setFillViewport(true);
        LinearLayout body = new LinearLayout(this);
        body.setOrientation(LinearLayout.VERTICAL);
        body.setBackgroundColor(0xff111827);
        body.setPadding(dp(22), dp(20), dp(22), dp(20));
        body.setOnApplyWindowInsetsListener((view, insets) -> {
            android.graphics.Insets safe = insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
            view.setPadding(dp(22) + safe.left, dp(20) + safe.top, dp(22) + safe.right, dp(20) + safe.bottom);
            return insets;
        });
        scroll.addView(body);
        setContentView(scroll);
        return body;
    }

    private TextView text(String value, int size, boolean bold) {
        TextView view = new TextView(this);
        view.setText(value);
        view.setTextSize(size);
        view.setTextColor(bold ? Color.WHITE : 0xffc4d0e4);
        if (bold) view.setTypeface(Typeface.DEFAULT, Typeface.BOLD);
        view.setPadding(0, dp(5), 0, dp(7));
        return view;
    }

    private Button button(String label, Runnable action) {
        Button button = new Button(this);
        button.setAllCaps(false);
        button.setText(label);
        button.setGravity(Gravity.CENTER);
        button.setOnClickListener(view -> action.run());
        return button;
    }

    private GradientDrawable shape(int color, int radius) {
        GradientDrawable drawable = new GradientDrawable();
        drawable.setColor(color);
        drawable.setCornerRadius(dp(radius));
        return drawable;
    }

    private int dp(int value) { return Math.round(value * getResources().getDisplayMetrics().density); }
}
