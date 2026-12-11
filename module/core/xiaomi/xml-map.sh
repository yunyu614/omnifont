#!/system/bin/sh
# Read-only Android font XML family inventory. Emits JSON; never writes inputs.
set -eu
MODE=${1:-scan}
[ "$MODE" = scan ] || { echo '{"ok":false,"error":"usage: xml-map.sh scan FILE..."}'; exit 2; }
shift
printf '['
awk '
  function trim(s) { sub(/^[[:space:]]+/, "", s); sub(/[[:space:]]+$/, "", s); return s }
  function attr(s, key,    n,p,t,q) {
    n=key "=\""; p=index(s,n); if (!p) return ""
    t=substr(s,p+length(n)); q=index(t,"\""); if (!q) return ""
    return substr(t,1,q-1)
  }
  function emit(    role) {
    if (font_file == "") return
    role=family_role
    if (emitted++) printf ","
    printf "{\"source\":\"%s\",\"line\":%d,\"lang\":\"%s\",\"role\":\"%s\",\"file\":\"%s\",\"weight\":\"%s\",\"style\":\"%s\",\"index\":\"%s\",\"axes\":\"%s\"}", FILENAME, font_line, lang, role, font_file, weight, style, face_index, axes
  }
  FNR==1 { zh_hans_count=0; family_open=0; font_open=0; lang="" }
  {
    line=$0
    if (index(line,"<family") && !index(line,"</family")) {
      family_open=1; family_tag=line
      if (family_tag !~ />/) { while (getline more>0 && more !~ />/) family_tag=family_tag " " more; family_tag=family_tag " " more }
      lang=attr(family_tag,"lang"); if (lang=="") lang="und"
      if (lang == "zh-Hans") { zh_hans_count++; family_role=(zh_hans_count==1 ? "primary" : "fallback") }
      else if (lang == "zh") family_role="generic-fallback"
      else if (lang ~ /zh-Hant/) family_role="traditional"
      else if (lang == "ja") family_role="japanese"
      else if (lang == "ko") family_role="korean"
      else family_role="other"
    }
    if (family_open && index(line,"<font")) {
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
    if (index(line,"</family>")) { family_open=0; font_open=0; lang="" }
  }
' "$@"
printf ']\n'
