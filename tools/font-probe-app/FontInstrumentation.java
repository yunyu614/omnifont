package org.omnifont.diagnostics;

import android.app.Activity;
import android.app.Instrumentation;
import android.os.Bundle;
import java.io.ByteArrayOutputStream;
import java.io.PrintStream;

/** Runs in the zygote-forked test APK process. Does not request permissions. */
public final class FontInstrumentation extends Instrumentation {
    @Override public void onCreate(Bundle arguments) {
        super.onCreate(arguments);
        start();
    }

    @Override public void onStart() {
        Bundle result = new Bundle();
        result.putString("font-map", "zygote-app-inherited");
        try {
            ByteArrayOutputStream bytes = new ByteArrayOutputStream();
            try (PrintStream out = new PrintStream(bytes, false, "UTF-8")) {
                XiaomiFontProbe.collect(out, false);
            }
            // Instrumentation outputs one line per Bundle key. Encode the
            // TSV so newlines in samples cannot be mistaken for result keys.
            result.putString("glyphs-base64", android.util.Base64.encodeToString(
                    bytes.toByteArray(), android.util.Base64.NO_WRAP));
            finish(Activity.RESULT_OK, result);
        } catch (Exception e) {
            result.putString("error", e.toString());
            finish(Activity.RESULT_CANCELED, result);
        }
    }
}
