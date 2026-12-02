# M5 测试与构建验收记录

日期：2026-12-02。基线 `0a989cf`（v0.4.1），核心改动提交 `ec00db5`，目标版本 0.5.0。Godot 4.5.1-stable（f62fdbde1）；测试机 macOS 26.5.2、arm64。

## 结果综述

| 测试套件 | 本机源码 headless | 解压 macOS 原生程序 headless | Windows EXE 内嵌资源（在 macOS Godot 引擎下） |
|---|---:|---:|---:|
| first_shift 键盘 | 66/0 | 66/0 | 66/0 |
| first_shift 鼠标 | 66/0 | 66/0 | 66/0 |
| chapter_one（25 关） | 618/0 | 618/0 | 618/0 |
| buffs | 123/0 | 123/0 | 123/0 |
| m5_integration | 3010/0 | 3010/0 | 3010/0 |
| motion | 48/0 | 48/0 | 48/0 |
| soak | 77/0 | 77/0 | 77/0 |
| **合计（检查项/失败）** | **4008/0** | **4008/0** | **4008/0** |

三组是同一套回归的不同运行层次，不能把 12,024 次断言当作 12,024 个独立功能。Windows 内嵌数据验证**不是运行 Windows EXE**，Windows 原生验收仍待 Runner 或实机完成。

### P0 正确性

- 30 张卡均从新建的独立存档经自然摆钳、出钳、命中、回收、交付、真实 XP 升级、保存候选、键盘选卡、再次出钳验证。单卡测试采用可复算槽位和固定候选种子；正式地图由战役测试覆盖。
- 基础分 24 的小丑鱼连续三次交付时，「连续签到」分别得 24、24、39，结构化收益及飘字文本分别标明额外 +15，随后抓空清零。组合测试明确区分 G04 和其他加分。
- 完整 25 关战役固定种子通过，包括剧情、横移教学、章末种类检查、SP、奖励时钟、跨章出口。
- v0/v1/v2/v3 迁移、有效 v0.4.1 候选顺序及余 XP、G03 余数、重复交付去重、未来版本保护、临时写入恢复均通过。额外仅对本机实际 v2 存档的临时副本运行迁移，确认升级为 v3；未修改原存档。

### P1 操控、反馈、UI

- 实测同一个运动目标的交付时刻在 10、30、60、120、144 Hz 逻辑步长均为 0.783981 s（精度按输出舍入）。另覆盖移动目标折返、深水/沙底扩钳、空回、重件、横移解锁和归零帧。
- 各逻辑布局检查覆盖 640×360、960×540、1280×800、1920×1080；检查文本换行高度、控件画布边界、模态输入、主菜单透明点击区域、全 30 卡描述。该结果不代表 HiDPI 图形或按键触感真人通过。
- 实际非 Headless 图形启动尝试失败：显示初始化退出 134，另导出隔离视觉测试包成功，但图形启动调用超时中断。无真实截图；不能认定实际画质、系统缩放或听感已经验收。

### P2 稳定性/性能

- 最终源码测试：80 次进入、出钳、暂停、退出、续玩界面循环，节点基线/峰值 28/28；耗时 1,891 ms（与机器调度有关）。
- 三轮全 25 关压力测试：349,200 个逻辑步（60 Hz），模拟游戏时间 5,820 秒（97 分钟），3,129 次实际交付；最终源码运行耗时 15,793.962 ms，静态内存监视器在三个周期末分别为 59,608,950、59,609,414、59,609,414 字节。数据说明该场景的监视指标趋于稳定，不是进程 RSS 或所有对象无泄漏的证明。
- 解压 macOS Release 运行相同压力测试，全部通过；该 Release 的静态内存监视器返回 0（不可用），不据此推断内存占用。GPU 渲染 FPS、长时间真人运行和视觉流畅性仍需实测。
- 初次隔离 headless 强制退出发现 Dummy audio 的 `AudioStreamPlaybackWAV` 生命周期告警。最终修复仅禁止 headless 启动环境音乐（正常图形音频行为保持），再次导出后独立冷启动无该告警。最终三组套件均无脚本错误、FAIL、ObjectDB 泄漏或资源仍在使用告警；本机沙箱系统 CA 读取诊断 `get_system_ca_certificates ... ret != noErr` 可复现于基线，非游戏逻辑失败。

## 构建与包完整性

- macOS：ZIP 完整性检测通过，Mach-O universal 同时包含 arm64 与 x86_64，Info.plist 版本 0.5.0，临时签名 `codesign --verify --deep --strict` 通过；真实解压应用在本机 Apple Silicon headless 冷启动及回归通过。未公证，Intel Mac 未实机验证。
- Windows：ZIP 完整性检测通过，包含 PE32+ GUI x86-64 可执行文件；内嵌 Godot 包独立加载及全部回归通过。未作发行商签名，未在 Windows OS 原生运行。
- SHA-256：本地产物生成后已核对。
- CI：已更新双 OS matrix，分别运行源码与原生包测试、保留日志、推送候选合并后在两个 native job 均通过时才创建对应提交的 tag、草稿 Release，核对两个 ZIP 和 SHA256SUMS.txt 远端大小与摘要后才公开。此新工作流仅经静态语法/本地等价过程验证，尚未在 GitHub Runner 执行。

## 尚未完成的外部验收

| 项目 | 状态 |
|---|---|
| GitHub PR / Merge / 远端 v0.5.0 tag / Release | 原仓库的 ChatGPT GitHub integration 未获仓库所有者账户授权，分支创建 HTTP 403；CLI 网络无法解析 GitHub；浏览器控制超时。未推送、未创建 PR、未合并、未发布；不得把本地产物当作远端公开发行 |
| Windows 原生运行、Intel Mac 实机 | 待有可用 Runner/设备 |
| 实际渲染截图、分辨率/系统缩放、听感、真人手感 | 待图形环境可用后验收 |
| 策划确认 | G04 是否在领取时独立清零连击；奖励期普通槽补位时钟是否冻结；高压力关卡平衡需真人证据 |
| 美术/音乐 | 保持现有原资源；正式音乐、钳口视觉对齐和 HUD 反馈层次须团队联调 |

## 复现命令

在 Godot 工程目录，使用 4.5.1 引擎；确保使用独立的测试存档，勿覆盖玩家已有存档：

```sh
godot --headless --log-file /tmp/kiro-import.log --import
godot --headless --log-file /tmp/kiro-first.log --script res://tests/first_shift.gd
godot --headless --log-file /tmp/kiro-mouse.log --script res://tests/first_shift.gd -- --mouse
godot --headless --log-file /tmp/kiro-campaign.log --script res://tests/chapter_one.gd
godot --headless --log-file /tmp/kiro-buffs.log --script res://tests/buffs.gd
godot --headless --log-file /tmp/kiro-m5.log --script res://tests/m5_integration.gd
godot --headless --log-file /tmp/kiro-motion.log --script res://tests/motion.gd
godot --headless --log-file /tmp/kiro-soak.log --script res://tests/soak.gd
```

具体 30 卡断言和关卡数值分别见 `M5-buff-test-report.md` 和 `M5-balance-analysis.md`。发行包、本地完整构建与测试日志、校验值单独保留。
