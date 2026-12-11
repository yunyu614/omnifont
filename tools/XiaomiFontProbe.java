package org.omnifont.diagnostics;

import android.graphics.Paint;
import android.graphics.Typeface;
import android.graphics.fonts.Font;
import android.os.LocaleList;

import java.lang.reflect.Method;
import java.util.Locale;

/** Run with app_process on Android 12 or newer. Prints the fonts chosen by TextRunShaper. */
public final class XiaomiFontProbe {
    public static void main(String[] args) throws Exception {
        try {
            run(args);
        } catch (Exception failure) {
            failure.printStackTrace(System.err);
            System.exit(1);
        }
    }

    private static void run(String[] args) throws Exception {
        // app_process is not forked from the app zygote. Initialize only this
        // process's local preinstalled font map; this is not a live app map.
        Typeface.class.getMethod("loadPreinstalledSystemFontMap").invoke(null);
        System.err.println("probe: process-local preinstalled font map only");
        collect(System.out, args.length > 0);
    }

    public static void collect(java.io.PrintStream output, boolean single) throws Exception {
        Class<?> shaper = Class.forName("android.graphics.text.TextRunShaper");
        Method shape = shaper.getMethod("shapeTextRun", CharSequence.class, int.class, int.class,
                int.class, int.class, float.class, float.class, boolean.class, Paint.class);
        Class<?> positioned = shape.getReturnType();
        Method count = positioned.getMethod("glyphCount");
        Method getFont = positioned.getMethod("getFont", int.class);
        Method getGlyphId = positioned.getMethod("getGlyphId", int.class);
        for (String locale : new String[]{"zh-Hans-CN", "zh-Hant-TW", "ja-JP"}) {
            for (int weight : new int[]{400, 700}) {
                System.err.println("probe: paint " + locale + " " + weight);
                Paint paint = new Paint();
                System.err.println("probe: text size");
                paint.setTextSize(32);
                System.err.println("probe: text locales");
                paint.setTextLocales(new LocaleList(Locale.forLanguageTag(locale)));
                System.err.println("probe: typeface");
                paint.setTypeface(Typeface.create(Typeface.SANS_SERIF, weight, false));
                for (int cp : new int[]{0x4e2d, 0x9aa8, 0x9ad4, 0xff0c, 0x3002, 0x41}) {
                    if (single && (!locale.equals("zh-Hans-CN") || weight != 400 || cp != 0x4e2d)) continue;
                    System.err.printf(Locale.ROOT, "probe: shape U+%04X%n", cp);
                    String text = new String(Character.toChars(cp));
                    Object glyphs = shape.invoke(null, text, 0, text.length(), 0, text.length(),
                            0f, 0f, false, paint);
                    int length = (Integer) count.invoke(glyphs);
                    for (int i = 0; i < length; i++) {
                        Font font = (Font) getFont.invoke(glyphs, i);
                        output.printf(Locale.ROOT, "%s\t%d\tU+%04X\t%d\t%s\t%d\t%s%n",
                                locale, weight, cp, getGlyphId.invoke(glyphs, i), font.getFile(),
                                font.getTtcIndex(), java.util.Arrays.toString(font.getAxes()));
                    }
                }
            }
        }
    }
}
