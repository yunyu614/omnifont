package com.dsh.omnifont;

/** 字体条目 */
public final class FontInfo {
    public final String name;
    public final long size;
    public final boolean active;

    public FontInfo(String name, long size, boolean active) {
        this.name = name;
        this.size = size;
        this.active = active;
    }

    public String sizeText() {
        long s = size;
        if (s < 1024) return s + " B";
        double d = s / 1024.0;
        if (d < 1024) return fmt(d) + " KB";
        d /= 1024.0;
        if (d < 1024) return fmt(d) + " MB";
        return fmt(d / 1024.0) + " GB";
    }

    private static String fmt(double d) {
        return d >= 10 ? String.valueOf(Math.round(d)) : String.format(java.util.Locale.US, "%.1f", d);
    }
}
