# 敢蟹有你 · 首章试玩版 0.2.1

在 1-1 读序章与三页教学，随后可依次通关第一章五关和第二章第一关。各关提前达标后可以继续抓捕，到零才结算。2-1 通关后回第二章选关，保留 2-2 的解锁进度，供下一版接续。

## 试玩与操作

macOS 解压后打开「敢蟹有你.app」，Windows x64 解压后打开 CrabKiro.exe。均可离线运行，玩家无需安装引擎。Mac 包含 Apple Silicon 与 Intel 二进制，采用临时签名，未公证。Windows 试玩包未做发行商签名。

| 关卡 | 时间 | 目标 | 操作要点 |
| --- | ---: | ---: | --- |
| 1-1 第一钳 | 50 秒 | 145 分 | 自动摆钳，按空格或点击水域伸钳；送到 KIRO 身边才计分 |
| 1-2 展缸边 | 52 秒 | 160 分 | 水母沿出生点左右往返 |
| 1-3 椰子压阵 | 54 秒 | 170 分 | 章鱼 80 分，重型回收耗时更长 |
| 1-4 交接班 | 56 秒 | 185 分 | 观察镜像布局，选择另一侧的目标 |
| 1-5 点名下班 | 58 秒 | 200 分并带回椰子章鱼 | 左侧目标随交付更新；缺种类会在选关提示 |
| 2-1 侧门通道 | 60 秒 | 215 分 | 按 A/D 或左右键移动，伸钳和回收期间锁定位置 |

空格或点击推进对白，按住 Ctrl 跳过序章。升级时点卡面下方「选择」或按 1、2、3。Esc 打开或关闭菜单，右上箭头查看已获加成与当前速度、钳口。主界面的设置可独立调节音乐与音效。

30 张卡在存档内各领一次。速度、力量、范围各 8 张，通用 6 张。滑轨鞋在解锁 2-1 后入池。前四级需要的经验依次为 3、5、7、9，此后每级需要 12，累计 336 XP 至 31 级。归零帧送达的单位先入账，达标时如有升级待选，会留到下次玩法前领取。

## 继续开发

用 Godot **4.5.1-stable Standard** 导入 project.godot，按 F5 运行。工程使用 Compatibility 渲染器，逻辑分辨率 960 × 540。工作区的 GodotTools/Godot.app 已带本次使用的两个 Release 导出模板。其他开发机使用同版本编辑器及模板。

默认进度位于 macOS 的 `~/Library/Application Support/CrabKiro/progress.cfg` 或 Windows 的 `%APPDATA%/CrabKiro/progress.cfg`。设置另存为 settings.cfg。支持 0.1.0 的已读剧情、已获卡牌、经验、解锁关和未领取候选；正常失败保留局外成长。新游戏覆盖前会二次确认。

从工程目录运行以下命令。godot 指 4.5.1 可执行文件，导出前建立同级 KiroBuilds/v0.2.1 文件夹，或在编辑器中选择输出位置。两套测试使用临时进度档。

```sh
godot --headless --import
godot --headless --script res://tests/first_shift.gd
godot --headless --script res://tests/chapter_one.gd
godot --headless --export-release "macOS" ../KiroBuilds/v0.2.1/CrabKiro-macOS.zip
godot --headless --export-release "Windows Desktop" ../KiroBuilds/v0.2.1/CrabKiro.exe
```

## 数据与署名

策划 张宸 · 美术 维斯、张宸 · 程序 曹培文、卢卓然 · 音乐 乌鸦Producer。试玩版另配一段程序生成的临时水族馆环境循环，正式配乐可直接替换 aquarium.wav。

[团队资源仓库 eeac109](https://github.com/xiaotu-explorer/crab-kiro-resources-repository/tree/eeac109486cf539f18cbaf2c149bda182db565c7)。data/levels.json 与 units.json 来自「关卡设计」的六行关卡参数、六种单位和 43 个摆放槽。cards.json 对应「功能详情」52–81 行；prologue.json 对应「剧情编排」12–36 行。art.json 记录 UI 和单位原图。引擎及字体许可证随工程提供。
