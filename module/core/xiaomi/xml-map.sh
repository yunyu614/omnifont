#!/system/bin/sh
# Read-only Android font XML inventory. Preserves OEM customization operations;
# this is source inventory only and never claims to reproduce FontManager merge.
set -eu
MODE=${1:-scan}
[ "$MODE" = scan ] || { echo '{"ok":false,"error":"usage: xml-map.sh scan FILE..."}'; exit 2; }
shift
[ "$#" -gt 0 ] || { echo '{"ok":false,"error":"no XML inputs"}'; exit 2; }
printf '['
awk '
  function trim(s) { sub(/^[[:space:]]+/, "", s); sub(/[[:space:]]+$/, "", s); return s }
  function attr(s, key,    n,p,t,q) {
    n=key "=\""; p=index(s,n); if (!p) return ""
    t=substr(s,p+length(n)); q=index(t,"\""); if (!q) return ""
    return substr(t,1,q-1)
  }
  function esc(s) { gsub(/\\/, "\\\\", s); gsub(/"/, "\\\"", s); gsub(/\r/, "\\r", s); gsub(/\n/, "\\n", s); return s }
  function emit(    role,precedence) {
    if (font_file == "") return
    role=family_role
    precedence="declared-order"
    if (customization_type=="new-locale-family") {
      if (operation=="prepend") { role="customization-prepend"; precedence="prepend-before-base" }
      else if (operation=="append") { role="customization-append"; precedence="append-after-base" }
      else if (operation=="replace") { role="customization-replace"; precedence="replace-base" }
      else { role="customization-operation-unknown"; precedence="unresolved" }
    }
    if (emitted++) printf ","
    printf "{\"source\":\"%s\",\"line\":%d,\"lang\":\"%s\",\"role\":\"%s\",\"customization_type\":\"%s\",\"operation\":\"%s\",\"precedence\":\"%s\",\"file\":\"%s\",\"weight\":\"%s\",\"style\":\"%s\",\"index\":\"%s\",\"axes\":\"%s\"}", esc(FILENAME), font_line, esc(lang), esc(role), esc(customization_type), esc(operation), precedence, esc(font_file), esc(weight), esc(style), esc(face_index), esc(axes)
  }
  FNR==1 { family_open=0; font_open=0; lang=""; family_role=""; customization_type=""; operation="" }
  {
    line=$0
    if (line ~ /<family[[:space:]>]/ && line !~ /<family-list([[:space:]>])/ && line !~ /<\/family>/) {
      family_open=1; family_tag=line
      if (family_tag !~ />/) { while (getline more>0 && more !~ />/) family_tag=family_tag " " more; family_tag=family_tag " " more }
      lang=attr(family_tag,"lang"); if (lang=="") lang="und"
      customization_type=attr(family_tag,"customizationType")
      operation=attr(family_tag,"operation")
      if (customization_type=="new-locale-family") family_role="locale-customization"
      else if (lang == "zh-Hans") { zh_hans_count++; family_role=(zh_hans_count==1 ? "primary" : "fallback") }
      else if (lang == "zh") family_role="generic-fallback"
      else if (lang ~ /zh-Hant/) family_role="traditional"
      else if (lang == "ja") family_role="japanese"
      else if (lang == "ko") family_role="korean"
      else family_role="other"
    }
    if (family_open && line ~ /<font([[:space:]>])/) {
      font_tag=line; font_line=FNR
      if (font_tag !~ />/) { while (getline more>0 && more !~ />/) font_tag=font_tag " " more; font_tag=font_tag " " more }
      weight=attr(font_tag,"weight"); if (weight=="") weight="400"
      style=attr(font_tag,"style"); if (style=="") style="normal"
      axes=""; font_file=""; face_index=attr(font_tag,"index")
      if (index(font_tag,"<axis")) { tag=font_tag; sub(/^.*<axis/,"<axis",tag); sub(/>.*/ ,">",tag); axes=attr(tag,"tag") "=" attr(tag,"stylevalue") }
      if (index(font_tag,"</font>")) {
        font_file=font_tag; gsub(/<[^>]*>/," ",font_file); font_file=trim(font_file); emit(); font_open=0
      } else { font_open=1; font_content="" }
    } else if (font_open) {
      if (index(line,"<axis")) {
        tag=line; sub(/^.*<axis/,"<axis",tag); sub(/>.*/ ,">",tag)
        at=attr(tag,"tag"); av=attr(tag,"stylevalue")
        if (axes!="") axes=axes ";"
        axes=axes at "=" av
      }
      if (index(line,"</font>")) {
        font_content=font_content " " line
        font_file=font_content; gsub(/<[^>]*>/," ",font_file); font_file=trim(font_file); emit(); font_open=0
      } else font_content=font_content " " line
    }
    if (index(line,"</family>")) { family_open=0; font_open=0; lang=""; customization_type=""; operation="" }
  }
' "$@"
printf ']
'
