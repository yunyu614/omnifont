#!/system/bin/sh
# OmniFont - fonts.xml 解析
#
# 输出（tab 分隔）：family <TAB> lang <TAB> weight <TAB> style <TAB> file
#
# 已知结构（HyperOS / AOSP fonts.xml）：
#   <family name="sans-serif">
#     <font weight="100" style="normal" postScriptName="MiSansVF">MiSansVF_Overlay.ttf
#         <axis tag="wght" stylevalue="150"/>
#     </font>
#   </family>
# 注意 <font> 内部可能嵌 <axis/> 自闭合标签，必须先剥掉再取文件名。

XMLS="
/system/etc/fonts.xml
/system_ext/etc/fonts.xml
/product/etc/fonts.xml
/vendor/etc/fonts.xml
/odm/etc/fonts.xml
/my_product/etc/fonts.xml
/system_ext/etc/hyper_fonts.xml
/product/etc/fonts_customization.xml
/system_ext/etc/fonts_customization.xml
"

for f in $XMLS; do
    [ -f "$f" ] || continue
    tr '\n' ' ' < "$f" 2>/dev/null \
        | sed 's/<family/\n<family/g' \
        | sed 's#</family>#</family>\n#g' \
        | while IFS= read -r line; do
            case "$line" in *'<family'*) ;; *) continue ;; esac
            fam=$(printf '%s' "$line" | sed -n 's/.*<family[^>]*name="\([^"]*\)".*/\1/p' | head -1)
            lang=$(printf '%s' "$line" | sed -n 's/.*<family[^>]*lang="\([^"]*\)".*/\1/p' | head -1)
            [ -n "$fam" ] || continue
            # 剥掉 <axis .../> 自闭合标签，避免干扰
            clean=$(printf '%s' "$line" | sed 's#<axis[^>]*/>##g')
            # 每个 <font 起一段
            printf '%s' "$clean" | sed 's#<font#\n<font#g' | while IFS= read -r fb; do
                case "$fb" in *'<font'*) ;; *) continue ;; esac
                w=$(printf '%s' "$fb" | sed -n 's/.*weight="\([0-9]*\)".*/\1/p' | head -1)
                st=$(printf '%s' "$fb" | sed -n 's/.*style="\([^"]*\)".*/\1/p' | head -1)
                # 文件名 = <font ...> 之后、下一个 < 之前
                fn=$(printf '%s' "$fb" | sed 's/.*<font[^>]*>//' | sed 's/<.*//' | tr -d ' \r\n')
                [ -n "$fn" ] || continue
                case "$fn" in *.ttf|*.otf|*.ttc|*.TTF|*.OTF|*.TTC) ;; *) continue ;; esac
                [ -n "$w" ] || w=400
                [ -n "$st" ] || st=normal
                printf '%s\t%s\t%s\t%s\t%s\n' "$fam" "$lang" "$w" "$st" "$fn"
            done
        done
done
exit 0
