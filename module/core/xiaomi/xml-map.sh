#!/system/bin/sh
# Read-only Android font XML family inventory. Emits JSON; never writes inputs.
set -eu
MODE=${1:-scan}
[ "$MODE" = scan ] || { echo '{"ok":false,"error":"usage: xml-map.sh scan FILE..."}'; exit 2; }
shift
printf '['
first=1
for file in "$@"; do
  [ -r "$file" ] || continue
  awk -v source="$file" '
    function trim(s) { sub(/^[[:space:]]+/, "", s); sub(/[[:space:]]+$/, "", s); return s }
    function attr(s, key,    n,p,t,q) {
      n=key "=\""; p=index(s,n); if (!p) return ""
      t=substr(s,p+length(n)); q=index(t,"\""); if (!q) return ""
      return substr(t,1,q-1)
    }
    function json(s,    t) {
      t=s; gsub(/\\/, "\\\\", t); gsub(/"/, "\\\"", t)
      gsub(/\r/, "\\r", t); gsub(/\n/, "\\n", t); return t
    }
    function emit(    role,base) {
      if (font_file == "") return
      if (lang == "zh-Hans") {
        zh_hans_count++
        role=(zh_hans_count==1 ? "primary" : "fallback")
      } else if (lang == "zh") role="generic-fallback"
      else if (lang ~ /zh-Hant/) role="traditional"
      else if (lang == "ja") role="japanese"
      else if (lang == "ko") role="korean"
      else role="other"
      if (emitted++) printf ","
      printf "{\"source\":\"%s\",\"line\":%d,\"lang\":\"%s\",\"role\":\"%s\",\"file\":\"%s\",\"weight\":\"%s\",\"style\":\"%s\",\"axes\":\"%s\"}", json(source), font_line, json(lang), role, json(font_file), json(weight), json(style), json(axes)
    }
    {
      line=$0
      if (line ~ /<family([[:space:]>])/ && line !~ /<\/family/) {
        family_open=1; family_tag=line
        if (family_tag !~ />/) { while (getline more>0 && more !~ />/) family_tag=family_tag " " more; family_tag=family_tag " " more }
        lang=attr(family_tag,"lang"); if (lang=="") lang="und"
      }
      if (family_open && line ~ /<font([[:space:]>])/ && line !~ /<\/font/) {
        font_tag=line; font_line=FNR
        if (font_tag !~ />/) { while (getline more>0 && more !~ />/) font_tag=font_tag " " more; font_tag=font_tag " " more }
        weight=attr(font_tag,"weight"); if (weight=="") weight="400"
        style=attr(font_tag,"style"); if (style=="") style="normal"
        axes=""; font_file=""
        if (font_tag ~ /<axis[[:space:]>]/) {
          tmp=font_tag
          while (match(tmp,/<axis[^>]*>/)) {
            tag=substr(tmp,RSTART,RLENGTH); at=attr(tag,"tag"); av=attr(tag,"stylevalue")
            if (axes!="") axes=axes ";"
            axes=axes at "=" av
            tmp=substr(tmp,RSTART+RLENGTH)
          }
        }
        if (index(font_tag,"</font>")) {
          font_file=font_tag; sub(/^.*>/,"",font_file); sub(/<\/font>.*/,"",font_file); font_file=trim(font_file); emit(); font_open=0
        } else { font_open=1; font_content="" }
      } else if (font_open) {
        if (line ~ /<axis([[:space:]>])/ ) {
          tag=line; sub(/^.*<axis/,"<axis",tag); sub(/>.*/ ,">",tag)
          at=attr(tag,"tag"); av=attr(tag,"stylevalue")
          if (axes!="") axes=axes ";"
          axes=axes at "=" av
        }
        if (line ~ /<\/font>/) {
          font_content=font_content " " line
          font_file=font_content; sub(/^.*>/,"",font_file); sub(/<\/font>.*/,"",font_file); font_file=trim(font_file); emit(); font_open=0
        } else font_content=font_content " " line
      }
      if (line ~ /<\/family>/) { family_open=0; font_open=0; lang="" }
    }
  ' "$file" 
done
printf ']\n'
