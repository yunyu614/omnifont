package com.dsh.omnifont.hook;

import android.content.res.AssetManager;
import android.graphics.Typeface;

import java.io.File;
import java.io.FileInputStream;
import java.io.InputStream;
import java.util.Locale;

import de.robv.android.xposed.IXposedHookLoadPackage;
import de.robv.android.xposed.XC_MethodHook;
import de.robv.android.xposed.XposedBridge;
import de.robv.android.xposed.XposedHelpers;
import de.robv.android.xposed.callbacks.XC_LoadPackage;

/**
 * FontBridge —— 在目标应用内接管字体读取。
 *
 * 原理：应用画字最终都要经 Typeface。把「系统文本字体」的加载点
 * 换成用户字体，应用内字体即随系统字体一起变，不必改 APK。
 *
 * 安全边界：只替换文本字体（Roboto / MiSans / Noto / Droid），
 * emoji、图标、品牌字体一律放行，避免出现方块与破图标。
 */
public class FontBridge implements IXposedHookLoadPackage {

    private static final String FONT_DIR = "/data/adb/modules/omnifont/fonts/";
    private static final String CONF = "/data/adb/modules/omnifont/config/current";
    private static final String HOOK_LOG = "/data/adb/modules/omnifont/hook.log";

    private static volatile Typeface custom;
    private static volatile boolean tried;

    @Override
    public void handleLoadPackage(XC_LoadPackage.LoadPackageParam lp) {
        // 系统进程不动，避免开机阶段出问题
        if (lp == null || lp.packageName == null) return;
        if ("android".equals(lp.packageName)) return;

        try {
            hookCreateFromFile();
            hookCreateFromFileObj();
            hookCreateFromAsset();
            hookResourcesGetFont();
        } catch (Throwable t) {
            log("hook 安装失败: " + t);
        }
    }

    /* ================= Hook 点 ================= */

    /** Typeface.createFromFile(String path) */
    private void hookCreateFromFile() {
        try {
            XposedHelpers.findAndHookMethod(Typeface.class, "createFromFile", String.class,
                    new XC_MethodHook() {
                        @Override
                        protected void afterHookedMethod(MethodHookParam param) {
                            Object path = param.args != null && param.args.length > 0 ? param.args[0] : null;
                            if (path instanceof String && shouldReplace((String) path)) {
                                Typeface f = customFont();
                                if (f != null) param.setResult(f);
                            }
                        }
                    });
        } catch (Throwable ignored) {
        }
    }

    /** Typeface.createFromFile(File file) */
    private void hookCreateFromFileObj() {
        try {
            XposedHelpers.findAndHookMethod(Typeface.class, "createFromFile", File.class,
                    new XC_MethodHook() {
                        @Override
                        protected void afterHookedMethod(MethodHookParam param) {
                            Object f0 = param.args != null && param.args.length > 0 ? param.args[0] : null;
                            if (f0 instanceof File && shouldReplace(((File) f0).getName())) {
                                Typeface f = customFont();
                                if (f != null) param.setResult(f);
                            }
                        }
                    });
        } catch (Throwable ignored) {
        }
    }

    /** Typeface.createFromAsset(AssetManager, String path) */
    private void hookCreateFromAsset() {
        try {
            XposedHelpers.findAndHookMethod(Typeface.class, "createFromAsset",
                    AssetManager.class, String.class, new XC_MethodHook() {
                        @Override
                        protected void afterHookedMethod(MethodHookParam param) {
                            Object p = param.args != null && param.args.length > 1 ? param.args[1] : null;
                            if (p instanceof String && shouldReplace((String) p)) {
                                Typeface f = customFont();
                                if (f != null) param.setResult(f);
                            }
                        }
                    });
        } catch (Throwable ignored) {
        }
    }

    /** Resources.getFont(int) —— 资源字体路径 */
    private void hookResourcesGetFont() {
        try {
            XposedHelpers.findAndHookMethod("android.content.res.Resources", null,
                    "getFont", int.class, new XC_MethodHook() {
                        @Override
                        protected void afterHookedMethod(MethodHookParam param) {
                            Typeface f = customFont();
                            if (f != null) param.setResult(f);
                        }
                    });
        } catch (Throwable ignored) {
        }
    }

    /* ================= 逻辑 ================= */

    /** 只接管文本字体 */
    private static boolean shouldReplace(String path) {
        if (path == null) return false;
        String p = path.toLowerCase(Locale.US);

        // 放行：emoji / 图标 / 符号 / 品牌
        if (p.contains("emoji") || p.contains("icon") || p.contains("symbol")
                || p.contains("material") || p.contains("fontawesome")
                || p.contains("logo") || p.contains("brand")) {
            return false;
        }
        // 只接管系统文本字体
        return p.contains("roboto") || p.contains("misans")
                || p.contains("notosans") || p.contains("notoserif")
                || p.contains("droidsans") || p.contains("miui");
    }

    /** 读取当前字体，懒加载并缓存 */
    private static Typeface customFont() {
        if (tried) return custom;
        synchronized (FontBridge.class) {
            if (tried) return custom;
            tried = true;
            try {
                String name = readConf();
                if (name == null || name.isEmpty()) return null;

                File f = new File(FONT_DIR + name);
                if (!f.exists() || f.length() < 1024) return null;

                custom = Typeface.createFromFile(f);
                log("已接管字体: " + name);
            } catch (Throwable t) {
                log("加载失败: " + t);
            }
            return custom;
        }
    }

    private static String readConf() {
        FileInputStream in = null;
        try {
            in = new FileInputStream(CONF);
            byte[] buf = new byte[256];
            int n = in.read(buf);
            if (n <= 0) return null;
            return new String(buf, 0, n, "UTF-8").trim();
        } catch (Throwable t) {
            return null;
        } finally {
            if (in != null) {
                try {
                    in.close();
                } catch (Throwable ignored) {
                }
            }
        }
    }

    private static void log(String msg) {
        XposedBridge.log("[OmniFont] " + msg);
        try {
            java.io.FileOutputStream out = new java.io.FileOutputStream(HOOK_LOG, true);
            out.write(("[OmniFont] " + msg + "\n").getBytes("UTF-8"));
            out.close();
        } catch (Throwable ignored) {
        }
    }
}
