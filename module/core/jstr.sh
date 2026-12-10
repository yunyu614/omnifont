#!/system/bin/sh
# OmniFont Core - JSON 字符串转义（唯一实现）
#
# 用法：sh core/jstr.sh '原始字符串'
#
# 之前的 jstr 只处理 \ " \t \n，漏了 \r 和其余 C0 控制字符，
# 中文/空格文件名没问题，但遇到异常字节会产出非法 JSON。
# 这里用 awk 逐字节处理，覆盖 \u0000-\u001f。

printf '%s' "$1" | awk '
BEGIN { ORS = ""; printf "\"" }
{
    if (NR > 1) printf "\\n"
    line = $0
    n = length(line)
    for (i = 1; i <= n; i++) {
        c = substr(line, i, 1)
        if (c == "\\")      printf "\\\\"
        else if (c == "\"") printf "\\\""
        else if (c == "\t") printf "\\t"
        else if (c == "\r") printf "\\r"
        else {
            matched = 0
            for (code = 1; code < 32; code++) {
                ctrl = sprintf("%c", code)
                if (c == ctrl) {
                    printf "\\u%04x", code
                    matched = 1
                    break
                }
            }
            if (!matched) printf "%s", c
        }
    }
}
END { printf "\"" }
'
