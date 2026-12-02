# 敢蟹有你 · M5 体验优化版 0.5.0

海象社长让 KIRO 把已经下班的同事抓回来。新档从第一章选关开始，依次开放五章 25 关。关内倒计时合计 30 分 50 秒，剧情、菜单、选卡与奖励时间另计。

## 启动与操作

从 GitHub Release 下载对应平台的 ZIP 并完整解压。macOS 打开「敢蟹有你.app」，支持 Apple Silicon 与 Intel。Windows x64 双击 CrabKiro.exe。两端均可离线游玩，无需安装 Godot。macOS 使用临时签名，未公证。Windows 包未作发行商签名。

| 操作 | 输入 |
| --- | --- |
| 推进对白或引导 | 点击或空格；长按 Ctrl 跳过本段剧情 |
| 瞄准与出钳 | 等待自动摆钳，按空格或点击水域锁角出钳 |
| 沿平台移动 | 从 2-1 起按 A/D 或左右箭头；出钳期间锁定站位 |
| 选择永久加成 | 点击「选择」或按 1、2、3 |
| 局内暂停与加成一览 | Esc 或右上菜单；箭头按钮查看当前加成 |

| 章节 | 章末目标 | 首通出口 |
| --- | --- | --- |
| 全员下班 | 1-5 达到 200 分，带回椰子章鱼 | 2-1 横移教学 |
| 寻找证人 | 2-5 达到 275 分，带回斑点花园鳗 | 《排查真凶》后进入 3-1 |
| 追踪海胆 | 3-5 达到 370 分，带回海月水母 | 4-1 |
| 合同真相 | 4-5 达到 475 分，带回刺头海胆 | 《撕开真相》后进入 5-1 |
| 集体下班 | 5-5 达到 590 分，带回小丑鱼、水母、海星，顺序任意 | 终章与尾声后返回第五章，可重玩 |

每关在倒计时归零时结算。2-2 起，在关内第 25 秒有 35% 的机会出现限时加急同事。3-1 起，首次达到目标分的 70% 后开启 6 秒奖励，关卡计时和动物位移暂停，出钳与回钳提速 50%。菜单和选卡也会暂停奖励钟。30 张永久卡全档各领一次。

## M5 体验更新

- 交付时区分基础分、额外积分与经验奖励；连续签到明确显示额外 15 分。条件型加成可在操作中感知。
- 提升出钳、碰撞、回收与交付时序的帧率一致性，保留原策划的关卡、单位、卡牌与剧情配置。
- 完善菜单、选卡、剧情、HUD、失败原因和音效反馈；未更换正式美术资源。
- 改善读档、待选卡恢复和存档字段校验，兼容现行及旧版进度。

详见 [CHANGELOG](CHANGELOG.md)、[M5 验收清单](docs/M5-acceptance.md) 与 [关卡数值分析](docs/M5-balance-analysis.md)、[BUFF 回归报告](docs/M5-buff-test-report.md) 与 [测试验收结果](docs/M5-test-results.md)。

## 存档

macOS 使用 `~/Library/Application Support/CrabKiro/`，Windows 使用 `%APPDATA%/CrabKiro/`。progress.cfg 保存进度，settings.cfg 保存音频设置。失败保留经验和卡牌。章末退出后点「继续」，会先补播待看剧情，再处理已抽出的候选。支持首关版、M2 版及早期四关章节布局的进度迁移。

## 构建与回归

使用 Godot 4.5.1-stable Standard 和对应版本导出模板。导入 project.godot，按 F5 开始。工程采用 Compatibility 渲染和 960×540 逻辑画布。开发机可在工程目录运行：

```sh
godot --headless --import
godot --headless --script res://tests/first_shift.gd
godot --headless --script res://tests/first_shift.gd -- --mouse
godot --headless --script res://tests/chapter_one.gd
godot --headless --script res://tests/buffs.gd
godot --headless --script res://tests/m5_integration.gd
godot --headless --script res://tests/motion.gd
godot --headless --script res://tests/soak.gd
```

chapter_one.gd 覆盖完整 25 关，使用独立临时存档与固定种子 20261130。另测 SP 临界帧、10 FPS 扫掠、普通鳗满足章末条件、奖励与选卡暂停、三类必抓目标、读档续播和旧档迁移。桌面验收工作流从源码导出，解压后运行实际发行程序。每次运行的系统、测试结果及压缩包 SHA-256 保存在 GitHub Actions 日志中。

配置取自 261129-蟹KIRO功能需求-张宸.xlsx 的 11 月 30 日修订版。关卡设计表含 25 关、195 个摆放槽和 7 个单次必抓槽，剧情编排表提供五段对白和出口。上一可玩版本为 v0.4.1。回退前请备份进度；v0.4.0 无法继续累计新版「带薪实习」的交付次数。

## 署名

策划 张宸 · 美术 维斯、张宸 · 程序 曹培文、卢卓然 · 音乐 乌鸦Producer。当前试玩版使用临时水族馆环境循环和仓库提供的七个音效。引擎及字体许可证随工程提供。
