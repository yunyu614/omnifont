package org.omnifont.diagnostics;

import android.app.Activity;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.os.Bundle;
import android.util.Base64;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.io.ByteArrayOutputStream;
import java.io.PrintStream;

/** Manual entry for devices that don't expose an Android shell instrumentation route. */
public final class FontActivity extends Activity {
    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        LinearLayout panel = new LinearLayout(this);
        panel.setOrientation(LinearLayout.VERTICAL);
        panel.setPadding(32, 32, 32, 32);
        TextView status = new TextView(this);
        status.setText("正在采集字形诊断…");
        Button copy = new Button(this);
        copy.setText("复制诊断结果");
        copy.setEnabled(false);
        panel.addView(status);
        panel.addView(copy);
        setContentView(panel);
        new Thread(() -> {
            try {
                ByteArrayOutputStream bytes = new ByteArrayOutputStream();
                try (PrintStream out = new PrintStream(bytes, false, "UTF-8")) {
                    XiaomiFontProbe.collect(out, false);
                }
                String report = "OMNIFONT_APP_REPORT_V1\nfont-map=zygote-app-inherited\nglyphs-base64="
                        + Base64.encodeToString(bytes.toByteArray(), Base64.NO_WRAP) + "\nEND_OMNIFONT_APP_REPORT\n";
                try (java.io.FileOutputStream file = openFileOutput("glyph-report.txt", MODE_PRIVATE)) {
                    file.write(report.getBytes(java.nio.charset.StandardCharsets.UTF_8));
                }
                runOnUiThread(() -> {
                    status.setText("采集完成。结果已保存在本应用内，也可以手动复制。");
                    copy.setOnClickListener(v -> {
                        ClipboardManager clipboard = getSystemService(ClipboardManager.class);
                        clipboard.setPrimaryClip(ClipData.newPlainText("OmniFont 字形诊断", report));
                        status.setText("诊断结果已复制。");
                    });
                    copy.setEnabled(true);
                });
            } catch (Exception e) {
                runOnUiThread(() -> status.setText("采集失败：" + e));
            }
        }, "omnifont-glyph-probe").start();
    }
}
