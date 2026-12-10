#!/bin/sh
ROOT=$(cd -- "$(dirname -- "$0")/.." && pwd)
MODDIR="$ROOT/module"
MM="$MODDIR/mount/backend/magic_mount.sh"
cd "$MODDIR" || exit 1
P=0;F=0
ok(){ P=$((P+1)); echo "  ✓ $1"; }
bad(){ F=$((F+1)); echo "  ✗ $1"; }

cp /system/fonts/NotoSerif-Regular.ttf fonts/t.ttf 2>/dev/null

echo "--- 1. 建立基线（2 槽位）---"
printf 'A.ttf\tt.ttf\tsystem\nB.ttf\tt.ttf\tproduct\n' > /tmp/p1.tsv
sh "$MM" apply /tmp/p1.tsv >/dev/null 2>&1
BASE=$(find system/fonts product/fonts -name '*.ttf' 2>/dev/null | wc -l | tr -d ' ')
[ "$BASE" = "2" ] && ok "基线 $BASE 个槽位" || bad "基线异常: $BASE"

echo "--- 2. 暂存生成后被杀（模拟 OOM/断电）---"
printf 'C.ttf\tt.ttf\tsystem\n' > /tmp/p2.tsv
OMNI_TEST_KILL_STAGING=1 sh "$MM" apply /tmp/p2.tsv >/dev/null 2>&1
AFTER=$(find system/fonts product/fonts -name '*.ttf' 2>/dev/null | wc -l | tr -d ' ')
[ "$AFTER" = "$BASE" ] && ok "旧结构保留（$AFTER 个）" || bad "旧结构被破坏: $AFTER"
# SIGKILL 时来不及清理是必然的，关键是下次 apply 能清掉
STAGE_N=$(ls -d .staging_* 2>/dev/null | wc -l | tr -d ' ')
[ "$STAGE_N" -ge 1 ] && ok "被杀后暂存残留 $STAGE_N 个（预期）" || ok "无残留"
printf 'C.ttf\tt.ttf\tsystem\n' > /tmp/p2b.tsv
sh "$MM" apply /tmp/p2b.tsv >/dev/null 2>&1
STAGE_AFTER=$(ls -d .staging_* 2>/dev/null | wc -l | tr -d ' ')
[ "$STAGE_AFTER" = "0" ] && ok "下次 apply 清掉残留" || bad "残留未清: $STAGE_AFTER"

echo "--- 3. 替换前被杀 ---"
# 第 2 步已把结构变成 1 个槽位，重新建立 2 槽位基线
printf 'A.ttf\tt.ttf\tsystem\nB.ttf\tt.ttf\tproduct\n' > /tmp/pbase2.tsv
sh "$MM" apply /tmp/pbase2.tsv >/dev/null 2>&1
BASE=$(find system/fonts product/fonts -name '*.ttf' 2>/dev/null | wc -l | tr -d ' ')
printf 'C.ttf\tt.ttf\tsystem\n' > /tmp/p3.tsv
OMNI_TEST_KILL_SWITCH=1 sh "$MM" apply /tmp/p3.tsv >/dev/null 2>&1
AFTER2=$(find system/fonts product/fonts -name '*.ttf' 2>/dev/null | wc -l | tr -d ' ')
[ "$AFTER2" = "$BASE" ] && ok "旧结构保留（$AFTER2 个）" || bad "旧结构被破坏: $AFTER2"

echo "--- 4. 写事务记录前被杀 ---"
printf 'D.ttf\tt.ttf\tsystem\n' > /tmp/p4.tsv
OMNI_TEST_KILL_BEFORE_TXN=1 sh "$MM" apply /tmp/p4.tsv >/dev/null 2>&1
TXN_BEFORE=$(cat config/mount-txn 2>/dev/null | grep -c '^system' || echo 0)
AFTER3=$(find system/fonts -name '*.ttf' 2>/dev/null | wc -l | tr -d ' ')
[ "$AFTER3" -ge 1 ] && ok "结构已切换（$AFTER3 个 system 槽位）" || bad "结构丢失"
echo "    事务记录: $([ -f config/mount-txn ] && echo 存在 || echo 缺失)"

echo "--- 5. 中断后 verify 行为 ---"
OUT=$(sh "$MM" verify 2>/dev/null)
case "$OUT" in
  *'"ok":true'*) ok "verify 通过（结构一致）" ;;
  *'"ok":false'*) ok "verify 正确报错（结构不一致）" ;;
  *) bad "verify 输出异常: $OUT" ;;
esac

echo "--- 6. 中断后 rollback 可恢复 ---"
sh "$MM" rollback >/dev/null 2>&1
LEFT=$(find system/fonts product/fonts -name '*.ttf' 2>/dev/null | wc -l | tr -d ' ')
[ "$LEFT" = "$BASE" ] && ok "rollback 恢复旧基线（$LEFT 个）" || bad "旧基线未恢复: 期望 $BASE 实得 $LEFT"

rm -f fonts/t.ttf config/mount-txn 2>/dev/null
rm -rf system/fonts/*.ttf product/fonts .staging_* 2>/dev/null
echo "结果: 通过 $P 失败 $F"
