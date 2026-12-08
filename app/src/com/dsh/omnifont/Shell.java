package com.dsh.omnifont;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;

/**
 * su 执行封装。所有对 /data/adb 的访问都经 root。
 */
public final class Shell {

    public static final class Result {
        public final int code;
        public final String out;

        Result(int code, String out) {
            this.code = code;
            this.out = out;
        }

        public boolean ok() {
            return code == 0;
        }
    }

    private Shell() {
    }

    /** 是否具备 root */
    public static boolean hasRoot() {
        try {
            Result r = exec("id");
            return r.ok() && r.out.contains("uid=0");
        } catch (Throwable t) {
            return false;
        }
    }

    public static Result exec(String cmd) {
        Process p = null;
        try {
            p = new ProcessBuilder("su", "-c", cmd)
                    .redirectErrorStream(true)
                    .start();
            String out = readAll(p.getInputStream());
            int code = p.waitFor();
            return new Result(code, out);
        } catch (Throwable t) {
            return new Result(-1, String.valueOf(t.getMessage()));
        } finally {
            if (p != null) {
                try {
                    p.destroy();
                } catch (Throwable ignored) {
                }
            }
        }
    }

    private static String readAll(InputStream in) throws Exception {
        ByteArrayOutputStream bos = new ByteArrayOutputStream();
        byte[] buf = new byte[8192];
        int n;
        while ((n = in.read(buf)) > 0) {
            bos.write(buf, 0, n);
            if (bos.size() > 4 * 1024 * 1024) break; // 防爆
        }
        in.close();
        return bos.toString("UTF-8");
    }

    /** 单引号安全转义 */
    public static String q(String s) {
        return "'" + s.replace("'", "'\\''") + "'";
    }
}
