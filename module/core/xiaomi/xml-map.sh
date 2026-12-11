#!/system/bin/sh
# Read-only Android font XML inventory, not a FontManager merge or write plan.
set -eu
case ${1:-} in
  scan) shift ;;
  *) printf '[]\n'; echo 'usage: xml-map.sh scan FILE...' >&2; exit 2 ;;
esac
[ "$#" -gt 0 ] || { printf '[]\n'; echo 'xml-map: no XML inputs' >&2; exit 2; }

# Some Android awk builds use C strings and silently lose embedded NULs.
# Compare each regular input to its NUL-stripped form before tokenizing.
for file do
  case $file in /*) input=$file ;; *) input=./$file ;; esac
  # Both sides only read the file; cmp does not write either operand.
  # shellcheck disable=SC2094
  if ! [ -f "$input" ] || ! [ -r "$input" ] ||
     ! (LC_ALL=C tr -d '\000' < "$input" | cmp -s "$input" -); then
    printf 'xml-map: unreadable XML file or NUL byte: %s\n' "$file" >&2
    printf '[]\n'
    exit 2
  fi
done

# Android environments already provide awk (including manager BusyBox). Use a
# bounded XML 1.0/UTF-8 scanner for familyset and fonts-modification, with no
# DTDs, external entities or external parser dependency. Treat file arguments
# as literal names, not awk assignments; never publish rows from a failed scan.
LC_ALL=C awk '
  function fail(message) {
    printf "xml-map: %s:%d: %s\n", source, line, message > "/dev/stderr"
    print "[]"
    exit 2
  }
  function trim(s) { sub(/^[ \t\r\n]+/, "", s); sub(/[ \t\r\n]+$/, "", s); return s }
  function json(s,    out,i,c) {
    out="\""
    for (i=1; i<=length(s); i++) {
      c=substr(s,i,1)
      if (c=="\"" || c=="\\") out=out "\\" c
      else if (byte[c]<32) out=out sprintf("\\u%04x", byte[c])
      else out=out c
    }
    return out "\""
  }
  function xmlchar(n) {
    return n==9 || n==10 || n==13 || (n>=32 && n<=55295) || (n>=57344 && n<=65533) || (n>=65536 && n<=1114111)
  }
  function utf8(n) {
    if (!xmlchar(n)) fail("invalid XML character reference")
    if (n<128) return sprintf("%c",n)
    if (n<2048) return sprintf("%c%c",192+int(n/64),128+n%64)
    if (n<65536) return sprintf("%c%c%c",224+int(n/4096),128+int(n/64)%64,128+n%64)
    return sprintf("%c%c%c%c",240+int(n/262144),128+int(n/4096)%64,128+int(n/64)%64,128+n%64)
  }
  function validate_utf8(s,    i,n,b,j,min) {
    for (i=1; i<=length(s); i++) {
      n=byte[substr(s,i,1)]
      if (n<128) {
        if (!xmlchar(n)) fail("invalid XML character")
        continue
      }
      if (n>=194 && n<=223) { n-=192; j=1; min=128 }
      else if (n>=224 && n<=239) { n-=224; j=2; min=2048 }
      else if (n>=240 && n<=244) { n-=240; j=3; min=65536 }
      else fail("invalid UTF-8")
      while (j--) {
        b=byte[substr(s,++i,1)]
        if (b<128 || b>191) fail("invalid UTF-8")
        n=n*64+b-128
      }
      if (n<min || !xmlchar(n)) fail("invalid XML character")
    }
  }
  function decode(s,    out,i,j,r,base,d,n,c) {
    out=""
    while ((i=index(s,"&"))) {
      out=out substr(s,1,i-1); s=substr(s,i+1); j=index(s,";")
      if (!j) fail("unterminated entity reference")
      r=substr(s,1,j-1); s=substr(s,j+1)
      if (r=="amp") c="&"
      else if (r=="lt") c="<"
      else if (r=="gt") c=">"
      else if (r=="quot") c="\""
      else if (r=="apos") c=sprintf("%c",39)
      else if (r ~ /^#[0-9]+$/ || r ~ /^#x[0-9a-fA-F]+$/) {
        base=(substr(r,2,1)=="x" ? 16 : 10); n=0
        for (d=(base==16 ? 3 : 2); d<=length(r); d++) {
          n=n*base+index("0123456789abcdef",tolower(substr(r,d,1)))-1
          if (n>1114111) fail("invalid XML character reference")
        }
        c=utf8(n)
      } else fail("unsupported entity reference")
      out=out c
    }
    return out s
  }
  function ch() { return substr(doc,pos,1) }
  function skipws(    start) {
    start=pos
    while (ch() ~ /[ \t\n]/) { if (ch()=="\n") line++; pos++ }
    return pos>start
  }
  # XML names used by Android and namespace QNames in this inventory are ASCII.
  function name(    start,s) {
    start=pos
    while (ch() ~ /[A-Za-z0-9_.:-]/) pos++
    s=substr(doc,start,pos-start)
    if (s !~ /^[A-Za-z_][A-Za-z0-9_.-]*(:[A-Za-z_][A-Za-z0-9_.-]*)?$/) fail("invalid or unsupported XML name")
    return s
  }
  function consume_until(end,    start) {
    start=pos
    while (pos<=length(doc) && substr(doc,pos,length(end))!=end) {
      if (ch()=="\n") line++
      pos++
    }
    if (pos>length(doc)) fail("unterminated XML markup")
    return substr(doc,start,pos-start)
  }
  function read_attrs(declaration,    key,q,s) {
    for (key in attrs) delete attrs[key]
    for (key in attr_order) delete attr_order[key]
    attr_count=0
    while (skipws() && ch() ~ /[A-Za-z_]/) {
      key=name()
      if (key in attrs) fail("duplicate XML attribute")
      skipws(); if (ch()!="=") fail("expected attribute equals sign")
      pos++; skipws(); q=ch()
      if (q!="\"" && q!=sprintf("%c",39)) fail("expected quoted attribute")
      pos++; s=consume_until(q); pos++
      if (index(s,"<")) fail("invalid XML attribute")
      gsub(/[ \t\n]/," ",s)
      if (declaration && index(s,"&")) fail("entity in XML declaration")
      attrs[key]=decode(s); attr_order[++attr_count]=key
    }
  }
  function ns(prefix,    i,k) {
    if (prefix=="xml") return xml_ns
    for (i=depth; i>0; i--) {
      k=i SUBSEP prefix
      if (k in ns_uri) return ns_uri[k]
    }
    if (prefix!="") fail("undeclared XML namespace prefix")
    return ""
  }
  function set_ns(key,prefix,    uri) {
    uri=attrs[key]
    if (prefix=="xmlns" || uri==xmlns_ns || (prefix=="xml")!=(uri==xml_ns) || (prefix!="" && uri=="")) fail("invalid XML namespace declaration")
    ns_uri[depth,prefix]=uri; ns_prefix[depth,++ns_count[depth]]=prefix
  }
  function local_name(q) { sub(/^[^:]+:/,"",q); return q }
  function prefix_of(q) { if (index(q,":")) { sub(/:.*/,"",q); return q } return "" }
  function emit(    role,precedence,file) {
    file=trim(font_text)
    if (file=="") return 0
    precedence="declared-order"; role=family_role
    if (customization_type=="new-locale-family") {
      if (operation=="prepend") { role="customization-prepend"; precedence="prepend-before-base" }
      else if (operation=="append") { role="customization-append"; precedence="append-after-base" }
      else if (operation=="replace") { role="customization-replace"; precedence="replace-base" }
      else { role="customization-operation-unknown"; precedence="unresolved" }
    }
    rows[++row_count]="{\"source\":" json(source) ",\"line\":" font_line ",\"family_line\":" family_line \
      ",\"source_kind\":" json(source_kind) ",\"evidence_level\":\"static-xml\",\"family_name\":" json(family_name) \
      ",\"lang\":" json(lang) ",\"role\":" json(role) ",\"customization_type\":" json(customization_type) \
      ",\"operation\":" json(operation) ",\"precedence\":" json(precedence) ",\"file\":" json(file) \
      ",\"post_script_name\":" json(post_script_name) ",\"weight\":" json(weight) \
      ",\"style\":" json(style) ",\"index\":" json(face_index) ",\"axes\":" json(axes) "}"
    return 1
  }
  function open_tag(q,start,    key,p,uri,expanded,seen,tag,parent,k) {
    if (++depth>64) fail("XML nesting limit exceeded")
    element[depth]=q; kind[depth]="skip"
    for (key in attrs) {
      if (key=="xmlns") set_ns(key,"")
      else if (prefix_of(key)=="xmlns") set_ns(key,local_name(key))
    }
    for (key in attrs) {
      p=prefix_of(key)
      if (key=="xmlns" || p=="xmlns") continue
      expanded=(p=="" ? "" : ns(p)) SUBSEP local_name(key)
      if (expanded in seen) fail("duplicate expanded XML attribute")
      seen[expanded]=1
    }
    tag=local_name(q); uri=ns(prefix_of(q)); parent=kind[depth-1]
    if (depth==1) {
      if (root_seen++) fail("multiple XML roots")
      if (tag!="familyset" && tag!="fonts-modification") fail("unsupported font configuration root")
      root_uri=uri; source_kind=(tag=="familyset" ? "base" : "oem-customization"); kind[depth]="root"
    } else if (uri!=root_uri) return
    else if (tag=="family-list" && parent=="root") {
      kind[depth]="list"; list_name=attrs["name"]
    } else if (tag=="family" && (parent=="root" || parent=="list")) {
      kind[depth]="family"; family_line=start; family_has_row=0
      family_name=("name" in attrs ? attrs["name"] : (parent=="list" ? list_name : ""))
      lang=attrs["lang"]; if (lang=="") lang="und"
      customization_type=attrs["customizationType"]; operation=attrs["operation"]
      family_role="other"
      # Legacy role labels are per-source declarations, never effective order.
      if (lang=="zh-Hans") family_role=(zh_hans_count ? "fallback" : "primary")
      else if (lang=="zh") family_role="generic-fallback"
      else if (lang ~ /(^|,)[ \t]*zh-Hant(-[^,]+)?[ \t]*(,|$)/) family_role="traditional"
      else if (lang=="ja") family_role="japanese"
      else if (lang=="ko") family_role="korean"
    } else if (tag=="font" && parent=="family") {
      kind[depth]="font"; font_line=start; font_text=""; axes=""
      weight=("weight" in attrs ? attrs["weight"] : "400")
      style=("style" in attrs ? attrs["style"] : "normal")
      face_index=attrs["index"]; post_script_name=attrs["postScriptName"]
    } else if (tag=="axis" && parent=="font") {
      k=attrs["tag"]; key=attrs["stylevalue"]
      if (k !~ /^[ -~][ -~][ -~][ -~]$/ || k ~ /[;=]/ || key !~ /^[+-]?([0-9]+([.][0-9]*)?|[.][0-9]+)([eE][+-]?[0-9]+)?$/) fail("invalid font axis declaration")
      axes=axes (axes=="" ? "" : ";") k "=" key
    }
  }
  function close_tag(q,    i) {
    if (!depth || q!=element[depth]) fail("mismatched XML closing tag")
    if (kind[depth]=="font" && emit()) family_has_row=1
    if (kind[depth]=="family" && family_has_row && lang=="zh-Hans" && customization_type!="new-locale-family") zh_hans_count++
    for (i=1; i<=ns_count[depth]; i++) {
      delete ns_uri[depth,ns_prefix[depth,i]]; delete ns_prefix[depth,i]
    }
    delete ns_count[depth]; delete element[depth]; delete kind[depth]; depth--
  }
  function text(s) {
    if (!depth && trim(s)!="") fail("text outside XML root")
    if (kind[depth]=="font") font_text=font_text s
  }
  function parse(    start,at,q,s,i,k) {
    pos=1; line=1; depth=0; root_seen=0; zh_hans_count=0
    if (substr(doc,1,3)==sprintf("%c%c%c",239,187,191)) pos=4
    at=pos
    while (pos<=length(doc)) {
      start=line
      if (ch()!="<") {
        i=pos
        while (pos<=length(doc) && ch()!="<") { if (ch()=="\n") line++; pos++ }
        s=substr(doc,i,pos-i)
        if (index(s,"]]>")) fail("CDATA terminator in XML text")
        if (!depth && index(s,"&")) fail("entity outside XML root")
        text(decode(s))
      } else if (substr(doc,pos,4)=="<!--") {
        pos+=4; s=consume_until("--")
        if (substr(doc,pos,3)!="-->") fail("invalid XML comment")
        pos+=3
      } else if (substr(doc,pos,9)=="<![CDATA[") {
        if (!depth) fail("CDATA outside XML root")
        pos+=9; text(consume_until("]]>")); pos+=3
      } else if (substr(doc,pos,2)=="<?") {
        i=pos; pos+=2; q=name()
        if (tolower(q)=="xml") {
          if (q!="xml" || i!=at) fail("misplaced XML declaration")
          read_attrs(1)
          if (attr_order[1]!="version" || attrs["version"]!="1.0") fail("unsupported XML version")
          k=2
          if (attr_order[k]=="encoding") {
            if (tolower(attrs["encoding"])!="utf-8") fail("unsupported XML encoding")
            k++
          }
          if (attr_order[k]=="standalone") {
            if (attrs["standalone"]!="yes" && attrs["standalone"]!="no") fail("invalid XML declaration")
            k++
          }
          if (k<=attr_count || substr(doc,pos,2)!="?>") fail("invalid XML declaration")
        } else {
          if (substr(doc,pos,2)!="?>" && !skipws()) fail("invalid XML processing instruction")
          consume_until("?>")
        }
        pos+=2
      } else if (substr(doc,pos,2)=="<!") fail("unsupported XML markup (DTDs are not read)")
      else if (substr(doc,pos,2)=="</") {
        pos+=2; q=name(); skipws()
        if (ch()!=">") fail("invalid XML closing tag")
        pos++; close_tag(q)
      } else {
        pos++; q=name(); read_attrs()
        s=(substr(doc,pos,2)=="/>")
        if (!s && ch()!=">") fail("invalid XML opening tag")
        pos+=1+s; open_tag(q,start)
        if (s) close_tag(q)
      }
    }
    if (!root_seen || depth) fail("empty or incomplete XML document")
  }
  BEGIN {
    for (i=0; i<256; i++) byte[sprintf("%c",i)]=i
    xml_ns="http://www.w3.org/XML/1998/namespace"
    xmlns_ns="http://www.w3.org/2000/xmlns/"
    for (arg=2; arg<ARGC; arg++) {
      source=ARGV[arg]; doc=""; line=1
      validate_utf8(source)
      while ((rc=(getline record < source))>0) {
        if (length(doc)+length(record)+1>2097152) fail("XML source exceeds 2 MiB")
        validate_utf8(record)
        sub(/\r$/,"",record); gsub(/\r/,"\n",record)
        doc=doc record "\n"; line++
      }
      if (rc<0 || close(source)!=0) fail("cannot read XML input")
      parse()
    }
    printf "["
    for (i=1; i<=row_count; i++) printf "%s%s", (i==1 ? "" : ","), rows[i]
    print "]"
    exit
  }
' xml-map "$@"
