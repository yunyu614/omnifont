# K100PM：挂载提供者启动时序核对

## 公开源码结论，不是设备实测

- KernelSU [`init_event.rs`，825a389](https://github.com/tiann/KernelSU/blob/825a389b6880bfdd483ab80e2d5949d0456162e0/userspace/ksud/src/init_event.rs#L127-L147) 中，元模块 `post-fs-data` 优先，普通模块 `post-fs-data` 随后执行，然后才调用元模块 mount 脚本，最后运行 `post-mount`。普通模块启动脚本失败会记日志后继续；**返回非零不是阻止元模块挂载的机制**。
- Hybrid Mount [`v6.2.6 metamount.sh`](https://github.com/Hybrid-Mount/meta-hybrid_mount/blob/0a047415b795e760bfdb84e98ef7d4b653485c50/module/metamount.sh) 进入 `boot metamount`。[`boot_hook.rs`](https://github.com/Hybrid-Mount/meta-hybrid_mount/blob/0a047415b795e760bfdb84e98ef7d4b653485c50/src/boot_hook.rs#L32-L54) 显示非 APatch 路径在 `metamount` 运行挂载流水线，APatch 路径改在 `post-mount`；二者不得共用启动时序白名单。即使最终打开某个覆盖文件，也不能仅凭这个结果倒推出这些回调的执行顺序。

## 对 OmniFont 的实现约束

1. 不在 `post-mount` 才发布本次启动使用的字体，也不假设 `post-fs-data` 中止就能阻止旧载荷被扫描。新版写入入口在尚无真机时序证据时保持关闭。
2. 后续接入要验证普通模块回调、提供者首轮扫描以及系统加载字体的相对顺序；同一次启动读取 PID/boot ID 和描述符挂载 ID。还需验证失败/未执行普通模块回调时，系统确实不会加载待撤回载荷。
3. 不把主线 KernelSU 源码当作手机上 KernelSU/SukiSU 的构建证明。认证应记录实际二进制版本、元模块版本和启动阶段、卸载或禁用后的原厂挂载恢复。`baseline` 采集提供运行后快照，但不证明扫描先后次序。
