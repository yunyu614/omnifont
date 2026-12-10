#!/system/bin/sh
set -eu
ROOT=$(cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)
MM="$ROOT/module/mount/backend/magic_mount.sh"
TMP=$(mktemp -d "${TMPDIR:-/tmp}/omnifont-mount.XXXXXX")
trap 'rm -rf "$TMP"' EXIT INT TERM

mkdir -p "$TMP/fonts" "$TMP/config" "$TMP/system/fonts" "$TMP/product/fonts" "$TMP/vendor/fonts"
printf 'base-font' > "$TMP/fonts/base.ttf"
printf 'new-font' > "$TMP/fonts/new.ttf"

# 旧版本由 OmniFont 管理的跨分区软链。
ln -s "$TMP/fonts/base.ttf" "$TMP/system/fonts/A.ttf"
ln -s "$TMP/fonts/base.ttf" "$TMP/product/fonts/B.ttf"
# 非 OmniFont 链接必须始终保留。
ln -s /system/fonts/External.ttf "$TMP/vendor/fonts/External.ttf"

printf 'C.ttf\tnew.ttf\tsystem\nD.ttf\tnew.ttf\tproduct\n' > "$TMP/plan.tsv"
MODDIR="$TMP" sh "$MM" apply "$TMP/plan.tsv" >/dev/null
[ -L "$TMP/system/fonts/C.ttf" ]
[ -L "$TMP/product/fonts/D.ttf" ]
[ ! -e "$TMP/system/fonts/A.ttf" ]
[ ! -e "$TMP/product/fonts/B.ttf" ]
[ -L "$TMP/vendor/fonts/External.ttf" ]

# 目标被其它组件占用时必须拒绝覆盖，并恢复当前 OmniFont 结构。
printf 'External.ttf\tnew.ttf\tvendor\n' > "$TMP/plan-conflict.tsv"
OUT=$(MODDIR="$TMP" sh "$MM" apply "$TMP/plan-conflict.tsv" 2>/dev/null || true)
case "$OUT" in *'"ok":false'*) ;; *) echo "expected slot conflict rejection"; exit 1 ;; esac
[ -L "$TMP/system/fonts/C.ttf" ]
[ -L "$TMP/product/fonts/D.ttf" ]
[ -L "$TMP/vendor/fonts/External.ttf" ]

# 在正式结构切换后、事务记录写入前强制杀进程。
printf 'E.ttf\tnew.ttf\tsystem\n' > "$TMP/plan2.tsv"
set +e
MODDIR="$TMP" OMNI_TEST_KILL_BEFORE_TXN=1 sh "$MM" apply "$TMP/plan2.tsv" >/dev/null 2>&1
set -e
[ -L "$TMP/system/fonts/E.ttf" ]

# rollback 必须清掉半成品并恢复上一次完整结构。
MODDIR="$TMP" sh "$MM" rollback >/dev/null
[ -L "$TMP/system/fonts/C.ttf" ]
[ -L "$TMP/product/fonts/D.ttf" ]
[ ! -e "$TMP/system/fonts/E.ttf" ]
[ -L "$TMP/vendor/fonts/External.ttf" ]

# 没有事务记录时也只能删除指向 OmniFont 字体库的链接。
rm -f "$TMP/config/mount-txn"
ln -s "$TMP/fonts/new.ttf" "$TMP/system/fonts/F.ttf"
MODDIR="$TMP" sh "$MM" rollback >/dev/null
[ ! -e "$TMP/system/fonts/F.ttf" ]
[ -L "$TMP/vendor/fonts/External.ttf" ]

echo "multi-partition mount transaction: pass"
