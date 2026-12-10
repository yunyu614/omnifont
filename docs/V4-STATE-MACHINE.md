# OmniFont v4 状态机与安全边界

## 核心状态

`idle → selected → inspecting → planned → validating → prepared → applying → applied_pending_reboot → boot_verifying → mounted → runtime_check_pending`

终态包括：
- `effective_verified`：只有目标组合有 L3 真机证据时才允许。
- `effective_unverified`：文件/配置层已应用，但无法证明所有目标进程实际加载。
- `unsupported`：无可用 Profile 或 backend。
- `failed`：当前事务失败。
- `rollback_pending` / `rolled_back`：恢复阶段。

## 不可违反的规则

- UI 不得从 current 字体名、文件存在、软链接存在推导成功。
- 每次变更生成唯一 transaction id。
- 事务 manifest 记录 manager、ROM profile、Android SDK、backend、目标路径、原始对象类型、原始内容哈希、目标哈希、备份路径、执行阶段。
- 所有写入先写临时文件并验证，再原子替换；跨路径操作必须具备可恢复日志。
- rollback 只还原 manifest 明确列出的对象，禁止通配符删除和覆盖外部模块对象。
- 不可信 Profile 只能 inspect/dry-run。
- 安全恢复入口必须独立于 WebUI，UI 崩溃不能阻断恢复。
- 任何无法确认的权限、挂载命名空间或目标进程可见性均报告 unknown，不报告 pass。

## 后端契约

每个后端实现 detect / inspect / plan / validate / prepare / apply / verify / rollback / cleanup。
每个动作输出固定 JSON：`ok`, `code`, `message`, `transaction_id`, `evidence`。
错误码稳定，不用 grep 人类可读文案决定成功。
