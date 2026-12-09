package com.dsh.omnifont;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ContentResolver;
import android.content.Intent;
import android.database.Cursor;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.provider.OpenableColumns;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * OmniFont - 全局字体管家
 * 基于 HyperOS overlay 挂载点（/data/system/theme/fonts/Roboto-Regular.ttf）
 */
public class MainActivity extends Activity {

    private static final String MOD = "/data/adb/modules/omnifont";
    private static final int REQ_PICK = 1001;

    /* 颜色 */
    private static final int C_BG = 0xFF0B0D12;
    private static final int C_CARD = 0xFF14171F;
    private static final int C_CARD2 = 0xFF1A1E28;
    private static final int C_LINE = 0xFF252B38;
    private static final int C_TEXT = 0xFFE8ECF4;
    private static final int C_DIM = 0xFF8B95A8;
    private static final int C_ACCENT = 0xFF5B8CFF;
    private static final int C_ACCENT2 = 0xFF7C5BFF;
    private static final int C_OK = 0xFF34D399;
    private static final int C_WARN = 0xFFFBBF24;
    private static final int C_RED = 0xFFF87171;

    private final Handler ui = new Handler(Looper.getMainLooper());

    private TextView tvCur, tvMount, tvStatus, tvCount, tvEmpty;
    private View dot;
    private LinearLayout listBox;
    private Button btnApply, btnRestore, btnImport;
    private ProgressBar progress;
    private ScrollView scroll;

    private final List<FontInfo> fonts = new ArrayList<>();
    private final Map<String, Typeface> tfCache = new HashMap<>();

    private String current = "";
    private String selected = "";
    private boolean mounted = false;
    private int slots = 0;
    private boolean protect = false;
    private boolean autoDisabled = false;
    private boolean root = false;
    private boolean installed = false;
    private boolean busy = false;

    /* ================= 生命周期 ================= */

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        buildUi();
        handleIntent(getIntent());
        refresh();
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        handleIntent(intent);
    }

    @Override
    protected void onActivityResult(int req, int res, Intent data) {
        super.onActivityResult(req, res, data);
        if (req == REQ_PICK && res == RESULT_OK && data != null && data.getData() != null) {
            importFont(data.getData());
        }
    }

    private void handleIntent(Intent it) {
        if (it == null || !Intent.ACTION_VIEW.equals(it.getAction())) return;
        Uri u = it.getData();
        if (u != null) importFont(u);
    }

    /* ================= UI ================= */

    private int dp(float v) {
        return Math.round(v * getResources().getDisplayMetrics().density);
    }

    private GradientDrawable bg(int color, float radius) {
        GradientDrawable d = new GradientDrawable();
        d.setColor(color);
        d.setCornerRadius(dp(radius));
        return d;
    }

    private GradientDrawable bgStroke(int color, float radius, int strokeColor) {
        GradientDrawable d = bg(color, radius);
        d.setStroke(dp(1), strokeColor);
        return d;
    }

    private void buildUi() {
        scroll = new ScrollView(this);
        scroll.setBackgroundColor(C_BG);
        scroll.setFillViewport(true);

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        int pad = dp(16);
        root.setPadding(pad, dp(22), pad, dp(32));
        scroll.addView(root, new ViewGroup.LayoutParams(-1, -2));

        /* 标题 */
        LinearLayout head = new LinearLayout(this);
        head.setOrientation(LinearLayout.HORIZONTAL);
        head.setGravity(Gravity.CENTER_VERTICAL);
        head.setPadding(0, 0, 0, dp(18));

        TextView logo = new TextView(this);
        logo.setText("Aa");
        logo.setTextColor(0xFFFFFFFF);
        logo.setTextSize(19);
        logo.setTypeface(Typeface.DEFAULT_BOLD);
        logo.setGravity(Gravity.CENTER);
        GradientDrawable lg = new GradientDrawable(GradientDrawable.Orientation.TL_BR,
                new int[]{C_ACCENT, C_ACCENT2});
        lg.setCornerRadius(dp(13));
        logo.setBackground(lg);
        LinearLayout.LayoutParams llp = new LinearLayout.LayoutParams(dp(44), dp(44));
        llp.rightMargin = dp(12);
        head.addView(logo, llp);

        LinearLayout titleBox = new LinearLayout(this);
        titleBox.setOrientation(LinearLayout.VERTICAL);
        TextView t1 = new TextView(this);
        t1.setText("OmniFont");
        t1.setTextColor(C_TEXT);
        t1.setTextSize(19);
        t1.setTypeface(Typeface.DEFAULT_BOLD);
        TextView t2 = new TextView(this);
        t2.setText("全局字体管家");
        t2.setTextColor(C_DIM);
        t2.setTextSize(12);
        titleBox.addView(t1);
        titleBox.addView(t2);
        head.addView(titleBox, new LinearLayout.LayoutParams(0, -2, 1));

        Button btnRefresh = new Button(this);
        btnRefresh.setText("↻");
        btnRefresh.setTextSize(17);
        btnRefresh.setTextColor(C_DIM);
        btnRefresh.setBackground(bgStroke(C_CARD, 11, C_LINE));
        btnRefresh.setPadding(0, 0, 0, 0);
        btnRefresh.setOnClickListener(v -> refresh());
        head.addView(btnRefresh, new LinearLayout.LayoutParams(dp(38), dp(38)));

        root.addView(head);

        /* 状态卡 */
        LinearLayout card = new LinearLayout(this);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setBackground(bgStroke(C_CARD, 16, C_LINE));
        card.setPadding(dp(16), dp(16), dp(16), dp(16));

        LinearLayout statusRow = new LinearLayout(this);
        statusRow.setOrientation(LinearLayout.HORIZONTAL);
        statusRow.setGravity(Gravity.CENTER_VERTICAL);

        dot = new View(this);
        LinearLayout.LayoutParams dlp = new LinearLayout.LayoutParams(dp(8), dp(8));
        dlp.rightMargin = dp(9);
        dot.setBackground(bg(C_DIM, 4));
        statusRow.addView(dot, dlp);

        tvStatus = new TextView(this);
        tvStatus.setText("读取中…");
        tvStatus.setTextColor(C_TEXT);
        tvStatus.setTextSize(14);
        tvStatus.setTypeface(Typeface.DEFAULT_BOLD);
        statusRow.addView(tvStatus);

        progress = new ProgressBar(this, null, android.R.attr.progressBarStyleSmall);
        progress.setIndeterminate(true);
        progress.setVisibility(View.GONE);
        LinearLayout.LayoutParams plp = new LinearLayout.LayoutParams(dp(18), dp(18));
        plp.leftMargin = dp(10);
        statusRow.addView(progress, plp);

        card.addView(statusRow);

        LinearLayout kv = new LinearLayout(this);
        kv.setOrientation(LinearLayout.HORIZONTAL);
        LinearLayout.LayoutParams kvp = new LinearLayout.LayoutParams(-1, -2);
        kvp.topMargin = dp(14);
        kv.setLayoutParams(kvp);

        LinearLayout kv1 = kvBox("当前字体", true);
        tvCur = (TextView) kv1.getChildAt(1);
        LinearLayout.LayoutParams k1p = new LinearLayout.LayoutParams(0, -2, 1);
        k1p.rightMargin = dp(10);
        kv.addView(kv1, k1p);

        LinearLayout kv2 = kvBox("挂载状态", true);
        tvMount = (TextView) kv2.getChildAt(1);
        kv.addView(kv2, new LinearLayout.LayoutParams(0, -2, 1));

        card.addView(kv);
        root.addView(card, wrapTop(dp(0)));

        /* 字体列表 */
        LinearLayout listCard = new LinearLayout(this);
        listCard.setOrientation(LinearLayout.VERTICAL);
        listCard.setBackground(bgStroke(C_CARD, 16, C_LINE));
        listCard.setPadding(dp(16), dp(14), dp(16), dp(16));

        LinearLayout listHead = new LinearLayout(this);
        listHead.setOrientation(LinearLayout.HORIZONTAL);
        listHead.setGravity(Gravity.CENTER_VERTICAL);

        TextView lh = new TextView(this);
        lh.setText("字体列表");
        lh.setTextColor(C_TEXT);
        lh.setTextSize(14);
        lh.setTypeface(Typeface.DEFAULT_BOLD);
        listHead.addView(lh, new LinearLayout.LayoutParams(0, -2, 1));

        tvCount = new TextView(this);
        tvCount.setText("0");
        tvCount.setTextColor(C_DIM);
        tvCount.setTextSize(11);
        tvCount.setPadding(dp(8), dp(2), dp(8), dp(2));
        tvCount.setBackground(bg(C_CARD2, 20));
        listHead.addView(tvCount);

        listCard.addView(listHead);

        listBox = new LinearLayout(this);
        listBox.setOrientation(LinearLayout.VERTICAL);
        listCard.addView(listBox);

        tvEmpty = new TextView(this);
        tvEmpty.setText("字体目录为空\n\n点下方「导入字体」添加 .ttf / .otf / .ttc 文件");
        tvEmpty.setTextColor(C_DIM);
        tvEmpty.setTextSize(13);
        tvEmpty.setGravity(Gravity.CENTER);
        tvEmpty.setPadding(0, dp(34), 0, dp(34));
        tvEmpty.setLineSpacing(dp(5), 1f);
        tvEmpty.setVisibility(View.GONE);
        listCard.addView(tvEmpty);

        root.addView(listCard, wrapTop(dp(14)));

        /* 操作区 */
        LinearLayout actions = new LinearLayout(this);
        actions.setOrientation(LinearLayout.HORIZONTAL);
        LinearLayout.LayoutParams alp = new LinearLayout.LayoutParams(-1, -2);
        alp.topMargin = dp(18);
        actions.setLayoutParams(alp);

        btnImport = new Button(this);
        styleGhost(btnImport, "导入字体");
        btnImport.setOnClickListener(v -> pickFont());
        LinearLayout.LayoutParams b1 = new LinearLayout.LayoutParams(0, dp(50), 1);
        b1.rightMargin = dp(10);
        actions.addView(btnImport, b1);

        btnApply = new Button(this);
        stylePrimary(btnApply, "应用");
        btnApply.setEnabled(false);
        btnApply.setOnClickListener(v -> applySelected());
        LinearLayout.LayoutParams b2 = new LinearLayout.LayoutParams(0, dp(50), 1);
        b2.rightMargin = dp(10);
        actions.addView(btnApply, b2);

        btnRestore = new Button(this);
        styleGhost(btnRestore, "还原");
        btnRestore.setOnClickListener(v -> restoreSystem());
        actions.addView(btnRestore, new LinearLayout.LayoutParams(0, dp(50), 1));

        root.addView(actions);

        /* 页脚 */
        TextView foot = new TextView(this);
        foot.setText("OmniFont 1.0.0 · yunyu614 · 基于 HyperOS overlay 挂载点");
        foot.setTextColor(0xFF5B6478);
        foot.setTextSize(10.5f);
        foot.setGravity(Gravity.CENTER);
        LinearLayout.LayoutParams flp = new LinearLayout.LayoutParams(-1, -2);
        flp.topMargin = dp(22);
        root.addView(foot, flp);

        setContentView(scroll);
    }

    private LinearLayout.LayoutParams wrapTop(int top) {
        LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-1, -2);
        p.topMargin = top;
        return p;
    }

    private LinearLayout kvBox(String label, boolean bold) {
        LinearLayout box = new LinearLayout(this);
        box.setOrientation(LinearLayout.VERTICAL);
        box.setBackground(bg(C_CARD2, 11));
        box.setPadding(dp(12), dp(10), dp(12), dp(10));

        TextView l = new TextView(this);
        l.setText(label);
        l.setTextColor(C_DIM);
        l.setTextSize(11);

        TextView v = new TextView(this);
        v.setText("—");
        v.setTextColor(C_TEXT);
        v.setTextSize(13);
        v.setTypeface(bold ? Typeface.DEFAULT_BOLD : Typeface.DEFAULT);
        v.setSingleLine(true);
        v.setEllipsize(android.text.TextUtils.TruncateAt.END);

        box.addView(l);
        box.addView(v);
        return box;
    }

    private void stylePrimary(Button b, String text) {
        b.setText(text);
        b.setTextSize(14.5f);
        b.setTextColor(0xFFFFFFFF);
        b.setTypeface(Typeface.DEFAULT_BOLD);
        b.setAllCaps(false);
        b.setBackground(bgGrad(13));
    }

    private void styleGhost(Button b, String text) {
        b.setText(text);
        b.setTextSize(14.5f);
        b.setTextColor(C_DIM);
        b.setTypeface(Typeface.DEFAULT_BOLD);
        b.setAllCaps(false);
        b.setBackground(bgStroke(C_CARD, 13, C_LINE));
    }

    private GradientDrawable bgGrad(float r) {
        return new GradientDrawable(GradientDrawable.Orientation.TL_BR,
                new int[]{C_ACCENT, C_ACCENT2}) {
            {
                setCornerRadius(dp(r));
            }
        };
    }

    /* ================= 数据 ================= */

    private void refresh() {
        if (busy) return;
        setBusy(true, "读取中…");
        new Thread(() -> {
            boolean r = Shell.hasRoot();
            boolean inst = Shell.exec("test -f " + Shell.q(MOD + "/module.prop") + " && echo y").out.contains("y");
            String json = "";
            if (r && inst) {
                json = Shell.exec("sh " + Shell.q(MOD + "/bin/status.sh")).out;
            }
            final boolean fr = r, fi = inst;
            final String fj = json;
            ui.post(() -> {
                root = fr;
                installed = fi;
                setBusy(false, null);
                parseStatus(fj);
                render();
            });
        }, "refresh").start();
    }

    private void parseStatus(String json) {
        fonts.clear();
        current = "";
        mounted = false;
        if (json == null || json.trim().isEmpty()) return;
        try {
            JSONObject o = new JSONObject(json.trim());
            current = o.optString("current", "");
            mounted = o.optBoolean("mounted", false);
            slots = o.optInt("slots", 0);
            protect = o.optBoolean("protect", false);
            autoDisabled = o.optBoolean("autoDisabled", false);
            JSONArray arr = o.optJSONArray("fonts");
            if (arr != null) {
                for (int i = 0; i < arr.length(); i++) {
                    JSONObject f = arr.getJSONObject(i);
                    fonts.add(new FontInfo(
                            f.optString("name"),
                            f.optLong("size", 0),
                            f.optBoolean("active", false)));
                }
            }
        } catch (Throwable ignored) {
        }
    }

    private void render() {
        tvCur.setText(current.isEmpty() ? "未设置" : current);
        tvMount.setText(mounted ? ("已挂载 · " + slots + " 槽位") : "未挂载");
        tvCount.setText(String.valueOf(fonts.size()));

        int dotColor = !root ? C_RED : (mounted ? C_OK : (current.isEmpty() ? C_DIM : C_WARN));
        dot.setBackground(bg(dotColor, 4));

        if (!root) {
            tvStatus.setText("未获取 Root 权限");
        } else if (!installed) {
            tvStatus.setText("OmniFont 模块未安装");
        } else if (mounted) {
            tvStatus.setText("字体已生效 · " + slots + " 个槽位");
        } else if (!current.isEmpty()) {
            tvStatus.setText("已选择，待重启生效");
        } else {
            tvStatus.setText("使用系统默认字体");
        }

        if (selected.isEmpty() || !hasFont(selected)) {
            selected = !current.isEmpty() && hasFont(current)
                    ? current
                    : (fonts.isEmpty() ? "" : fonts.get(0).name);
        }

        listBox.removeAllViews();
        tvEmpty.setVisibility(fonts.isEmpty() ? View.VISIBLE : View.GONE);

        for (FontInfo f : fonts) {
            listBox.addView(buildRow(f));
        }

        btnApply.setEnabled(!busy && !selected.isEmpty() && !selected.equals(current));
        btnImport.setEnabled(!busy);
        btnRestore.setEnabled(!busy);
        btnApply.setText("应用");
    }

    private boolean hasFont(String name) {
        for (FontInfo f : fonts) if (f.name.equals(name)) return true;
        return false;
    }

    private View buildRow(final FontInfo f) {
        LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER_VERTICAL);
        row.setPadding(dp(10), dp(12), dp(10), dp(12));

        boolean sel = f.name.equals(selected);
        row.setBackground(sel ? bgStroke(0x1A5B8CFF, 12, 0x595B8CFF)
                : bg(0x00000000, 12));

        View radio = new View(this);
        GradientDrawable rd = new GradientDrawable();
        rd.setShape(GradientDrawable.OVAL);
        rd.setColor(sel ? C_ACCENT : 0x00000000);
        rd.setStroke(dp(2), sel ? C_ACCENT : 0xFF3A4356);
        radio.setBackground(rd);
        LinearLayout.LayoutParams rlp = new LinearLayout.LayoutParams(dp(19), dp(19));
        rlp.rightMargin = dp(12);
        row.addView(radio, rlp);

        LinearLayout body = new LinearLayout(this);
        body.setOrientation(LinearLayout.VERTICAL);

        TextView nm = new TextView(this);
        nm.setText(f.name);
        nm.setTextColor(C_TEXT);
        nm.setTextSize(14);
        nm.setTypeface(Typeface.DEFAULT_BOLD);
        nm.setSingleLine(true);
        nm.setEllipsize(android.text.TextUtils.TruncateAt.MIDDLE);

        TextView prev = new TextView(this);
        prev.setText("永 Aa 字体预览 Abc 123");
        prev.setTextSize(15);
        prev.setTextColor(sel ? C_TEXT : 0xFFB9C2D4);
        try {
            prev.setTypeface(previewTypeface(f.name));
        } catch (Throwable ignored) {
        }
        prev.setSingleLine(true);

        LinearLayout meta = new LinearLayout(this);
        meta.setOrientation(LinearLayout.HORIZONTAL);
        meta.setGravity(Gravity.CENTER_VERTICAL);

        TextView sz = new TextView(this);
        sz.setText(f.sizeText());
        sz.setTextColor(C_DIM);
        sz.setTextSize(11);
        meta.addView(sz);

        if (f.active) {
            TextView badge = new TextView(this);
            badge.setText("生效中");
            badge.setTextColor(C_OK);
            badge.setTextSize(10);
            badge.setTypeface(Typeface.DEFAULT_BOLD);
            badge.setBackground(bg(0x2934D399, 20));
            badge.setPadding(dp(7), dp(1), dp(7), dp(1));
            LinearLayout.LayoutParams blp = new LinearLayout.LayoutParams(-2, -2);
            blp.leftMargin = dp(7);
            meta.addView(badge, blp);
        }

        body.addView(nm);
        body.addView(prev);
        LinearLayout.LayoutParams mlp = new LinearLayout.LayoutParams(-2, -2);
        mlp.topMargin = dp(4);
        body.addView(meta, mlp);

        row.addView(body, new LinearLayout.LayoutParams(0, -2, 1));

        row.setOnClickListener(v -> {
            if (busy) return;
            selected = f.name;
            render();
        });

        return row;
    }

    private Typeface previewTypeface(String name) {
        Typeface tf = tfCache.get(name);
        if (tf != null) return tf;
        try {
            String ext = name.contains(".") ? name.substring(name.lastIndexOf('.')) : ".ttf";
            File cache = new File(getCacheDir(), "pv_" + Math.abs(name.hashCode()) + ext);
            if (!cache.exists() || cache.length() < 1024) {
                Shell.Result r = Shell.exec("cp " + Shell.q(MOD + "/fonts/" + name)
                        + " " + Shell.q(cache.getAbsolutePath())
                        + " && chmod 644 " + Shell.q(cache.getAbsolutePath()));
                if (!r.ok()) throw new IllegalStateException("preview copy failed");
            }
            tf = Typeface.createFromFile(cache);
        } catch (Throwable t) {
            tf = Typeface.DEFAULT;
        }
        tfCache.put(name, tf);
        return tf;
    }

    /* ================= 操作 ================= */

    private void setBusy(boolean b, String msg) {
        busy = b;
        progress.setVisibility(b ? View.VISIBLE : View.GONE);
        if (b && msg != null) tvStatus.setText(msg);
        btnImport.setEnabled(!b);
        btnRestore.setEnabled(!b);
        btnApply.setEnabled(!b && !selected.isEmpty() && !selected.equals(current));
    }

    private void pickFont() {
        if (!root) {
            toast("未获取 Root 权限");
            return;
        }
        if (!installed) {
            toast("请先安装 OmniFont 模块");
            return;
        }
        Intent i = new Intent(Intent.ACTION_GET_CONTENT);
        i.setType("*/*");
        i.addCategory(Intent.CATEGORY_OPENABLE);
        try {
            startActivityForResult(Intent.createChooser(i, "选择字体文件"), REQ_PICK);
        } catch (Throwable t) {
            toast("无法打开文件选择器");
        }
    }

    private void importFont(final Uri uri) {
        if (!root) {
            toast("未获取 Root 权限");
            return;
        }
        setBusy(true, "导入中…");
        new Thread(() -> {
            String err = null;
            String name = null;
            try {
                name = queryName(uri);
                if (name == null || name.isEmpty()) name = "font_" + System.currentTimeMillis() + ".ttf";
                name = name.replaceAll("[^A-Za-z0-9._\\-\\u4e00-\\u9fa5]", "_");
                if (!name.toLowerCase(Locale.US).matches(".*\\.(ttf|otf|ttc)$")) {
                    name = name + ".ttf";
                }

                File tmp = new File(getCacheDir(), "import_" + System.currentTimeMillis() + ".bin");
                InputStream in = getContentResolver().openInputStream(uri);
                if (in == null) throw new IllegalStateException("无法读取文件");
                FileOutputStream fos = new FileOutputStream(tmp);
                byte[] buf = new byte[64 * 1024];
                int n;
                while ((n = in.read(buf)) > 0) fos.write(buf, 0, n);
                fos.close();
                in.close();

                if (tmp.length() < 1024) throw new IllegalStateException("文件过小，不是字体");

                String dst = MOD + "/fonts/" + name;
                Shell.Result r = Shell.exec("mkdir -p " + Shell.q(MOD + "/fonts")
                        + " && cp " + Shell.q(tmp.getAbsolutePath()) + " " + Shell.q(dst)
                        + " && chmod 644 " + Shell.q(dst) + " && rm -f " + Shell.q(tmp.getAbsolutePath()));
                if (!r.ok()) throw new IllegalStateException("复制失败: " + r.out.trim());
            } catch (Throwable t) {
                err = String.valueOf(t.getMessage());
            }
            final String fe = err, fn = name;
            ui.post(() -> {
                setBusy(false, null);
                if (fe != null) {
                    toast("导入失败: " + fe);
                } else {
                    toast("已导入 " + fn);
                }
                refresh();
            });
        }, "import").start();
    }

    private String queryName(Uri uri) {
        ContentResolver cr = getContentResolver();
        Cursor c = null;
        try {
            c = cr.query(uri, null, null, null, null);
            if (c != null && c.moveToFirst()) {
                int idx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME);
                if (idx >= 0) return c.getString(idx);
            }
        } catch (Throwable ignored) {
        } finally {
            if (c != null) c.close();
        }
        String p = uri.getPath();
        return p == null ? null : new File(p).getName();
    }

    private void applySelected() {
        if (busy || selected.isEmpty()) return;
        new AlertDialog.Builder(this)
                .setTitle("应用字体")
                .setMessage("将「" + selected + "」设为全局字体。\n\n需要重启手机后完全生效，继续？")
                .setNegativeButton("取消", null)
                .setPositiveButton("应用", (d, w) -> doApply())
                .show();
    }

    private void doApply() {
        setBusy(true, "应用中…");
        btnApply.setText("应用中…");
        new Thread(() -> {
            String err = null;
            try {
                Shell.Result r = Shell.exec("sh " + Shell.q(MOD + "/bin/apply.sh") + " " + Shell.q(selected));
                if (!r.ok()) throw new IllegalStateException(r.out.trim());
                String out = r.out.trim();
                if (!out.contains("\"ok\":true")) throw new IllegalStateException(out);
            } catch (Throwable t) {
                err = String.valueOf(t.getMessage());
            }
            final String fe = err;
            ui.post(() -> {
                setBusy(false, null);
                if (fe != null) {
                    toast("应用失败: " + fe);
                    render();
                } else {
                    current = selected;
                    render();
                    toast("已应用，重启后生效");
                    askReboot();
                }
            });
        }, "apply").start();
    }

    private void restoreSystem() {
        if (busy) return;
        new AlertDialog.Builder(this)
                .setTitle("还原系统字体")
                .setMessage("将解除字体挂载并恢复系统默认字体。\n\n需要重启手机，继续？")
                .setNegativeButton("取消", null)
                .setPositiveButton("还原", (d, w) -> {
                    setBusy(true, "还原中…");
                    new Thread(() -> {
                        String err = null;
                        try {
                            Shell.Result r = Shell.exec("sh " + Shell.q(MOD + "/bin/restore.sh"));
                            if (!r.ok()) throw new IllegalStateException(r.out.trim());
                        } catch (Throwable t) {
                            err = String.valueOf(t.getMessage());
                        }
                        final String fe = err;
                        ui.post(() -> {
                            setBusy(false, null);
                            if (fe != null) {
                                toast("还原失败: " + fe);
                            } else {
                                current = "";
                                mounted = false;
                                render();
                                toast("已还原，重启后生效");
                                askReboot();
                            }
                        });
                    }, "restore").start();
                })
                .show();
    }

    private void askReboot() {
        new AlertDialog.Builder(this)
                .setTitle("需要重启")
                .setMessage("字体变更需要重启手机才能完全生效。\n\n现在重启？")
                .setNegativeButton("稍后", null)
                .setPositiveButton("重启", (d, w) -> Shell.exec("svc power reboot"))
                .show();
    }

    private void toast(final String msg) {
        runOnUiThread(() -> Toast.makeText(MainActivity.this, msg, Toast.LENGTH_SHORT).show());
    }
}
