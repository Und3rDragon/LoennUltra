# Clöver

99% of Clöver's improvements over vanilla Loenn were vibecoded. If you made a map with this editor, please tick the "AI used" field as ***Major*** when uploading to GameBanana :)

Clöver 是 Celeste 地图编辑器 [Lönn](https://github.com/CelestialCartographers/Loenn) 的一个分支，fork 自 [LuckyBoy-7/Loenn](https://github.com/LuckyBoy-7/Loenn) 的 `better-loenn` 分支（v1.1.10）。保留原版全部功能，在此基础上改善中文支持、macOS Apple Silicon 支持、素材面板的信息展示、大图性能与插件兼容性。

> 原名 **Loenn Ultra**，v1.1.20 起更名为 Clöver。v1.1.20 之前的下载包文件名前缀为 `LoennUltra-`，v1.1.20 起改为 `Clover-`。

---

## 主要特性

### 中文支持

- 默认中文界面，可在设置中切换语言。
- 实体与触发器支持中文搜索，也支持社区俗称：搜「灰砖」「圆刺」「水母」「抓角加速块」都能命中。
- 官方图、Everest 与主流 Helper Mod 的实体/触发器悬停说明、属性字段标签与说明均已汉化，并统一了常用术语（社区翻译，便于理解，非官方译名）。
- 系统输入法候选词窗口可用，搜索框与属性输入框可正常输入中文。
- 只提供英文文本的 Mod 在中文界面下也能正常显示，不再出现 `%unknown%`。

### 性能与稳定性

- **性能优化**：大图拖动更顺畅，复杂地图的编辑与刷新响应更快。
- **资源回收**：长时间编辑或反复切换房间后，内存占用会更稳定，减少越用越卡的情况。
- **切回窗口**：从后台切回编辑器时的卡顿更少；贴图热重载默认关闭，需要时可在「设置 → 图形」开启「切回窗口时热重载贴图」。
- **保存可靠**：保存失败会明确提示，不再误报「已保存」，并修复了保存异常可能导致数据丢失的问题。
- **崩溃频率大幅降低**：修复了大量因数据异常导致的崩溃，长时间制图更稳定。

### 平台支持

- 提供 Windows、macOS、Linux 三平台版本。
- **macOS（Apple Silicon）**：现在本制图器可在 M 系列芯片上原生运行，避免转译导致的编辑卡顿和大图保存失败；同时修复了文件对话框及部分文件夹、文件名读取异常。
- **Linux**：修复了文件对话框无法正常加载的问题。
- **高 DPI 屏幕**：高分屏下界面、字体和素材显示更正常，大房间渲染不再异常。

### 编辑与制图

#### v1.1.32 新功能

- **房间改名时同步更新引用。** 重命名房间后，Clöver 会更新当前地图里受支持的房间引用，包括起始房间、部分背景效果和部分 Helper 的传送目标。撤销一次即可恢复房间名及这次一起更新的内容。
- **选择框外观可以自定义。** 在「设置 → 编辑器 → 选择外观」中，可以分别调整选中对象的外框、填充和变换手柄的填充颜色。矩形实体与触发器的边缘也更容易拖住。感谢 @randomquantifier（[#47](https://github.com/djgrayon/LoennUltra/pull/47)）。
- **触发器支持自定义配色。** 在「设置 → 编辑器 → 触发器」中，可以设置所有触发器的填充色和边框色以及透明度。留空时沿用原有配色。
- **放置工具支持自定义克隆快捷键。** 在快捷键设置中找到「克隆对象（键盘）」，设置后即可用键盘克隆鼠标指向的对象。感谢 @randomquantifier（[#46](https://github.com/djgrayon/LoennUltra/pull/46)）。
- **玩家残影可以调节采样和刷新频率。** 在「玩家残影 → 残影选项…」里可调整两项间隔。使用此功能时，请将随包提供的最新版 LoennHelper 放入 Celeste 的 Mods 文件夹。

- **地图搜索**：从「编辑 → 地图搜索...」或按 `Alt + F` 打开，可在全部房间或当前房间按实体、触发器、ID、flag、房间、贴花、对话、Lua 过场、音效与贴图查找；点击结果即可跳转并选中目标，也可用「查找下一个」连续查找下一项。
- **热重载**：贴图、砖块、Decal 与 Stylegrounds 修改后，切回编辑器会自动刷新；贴图热重载可在「设置 → 图形」中开启或关闭（默认关闭）。
- **打开地图**：可设置打开时定位到起始房间，或直接显示整张地图（设置 → 编辑器 → 通用）。
- **关闭地图**：文件菜单新增「关闭」，关闭当前地图但不退出编辑器；有未保存改动时会先确认。
- **素材面板**：支持预览图、分级样式、拷贝资源路径、在文件管理器中打开；收藏条目标出来源 Mod；过长的触发器文本自动换行。
- **贴花自由变换**：贴花的缩放和大小调整更加自由，并且增加了手柄用于自由旋转贴花。多选时可整组变换，也可分别变换
-  **界面翻新**：选中提示框不再是传统紫红，改成了更加清爽的配色提示框
- **Stylegrounds**：支持直接拖拽添加背景层与效果。
- **快捷入口**：菜单与工具栏显示当前快捷键，只有快捷键的操作也都有菜单入口；「编辑」菜单按「变换」「房间」分组。
- **属性编辑器**：可显示可选的英文副标题；右键可复制实体 SID 与属性标识符。
- **信息与调试**：按 `~` 打开信息面板，显示光标坐标、当前房间名与缩放倍率；调试工具可按名称查找实体与触发器并直接传送。
- **界面设置**：界面字体和地图文字字号可分别设置，列表支持拖拽排序。
- **目录入口**：「地图」菜单可直接打开本地数据目录和日志文件夹，方便备份与反馈问题。

### 依赖检查

- 自动检测缺失依赖，包括素材包依赖，以及对话中使用了 Prismatic Helper 指令时所需的依赖；缺失项会列在依赖窗口中，可一键添加。
- 保存地图时会检测可能未使用的依赖并弹窗提醒；未使用项在依赖窗口中以红色标出，可自行点击「移除依赖」处理。

### 项目管理（Celeste Mod Manager）

融合 **底龙（Und3rDragon）** 的 Celeste Mod Manager（原 Loenn 辅助程序，PR #14）：

- **项目快捷打开与文件夹创建**：自动识别当前地图所属的 Mod 项目，可查看并编辑项目名、作者名、Mod 名与合集类型；一键打开 Mod 内的地图文件，或创建 `everest.yaml`。
- **快速路径**：内置 Decal、Tileset、Styleground、地图、Dialog、XML、音频、地图图标等常用目录入口，点击即可打开对应文件夹（不存在时自动创建）；同时提供打开游戏目录下 Tutorials、Modder's Toolkit 录制与 Kayden's Commands 录制的快捷入口。
- **砖块导入与其他杂项功能**：可直接导入砖块贴图（PNG / JPG / BMP / GIF），设置前景或后景、砖块 ID、导入文件名与模板（Vanilla / Better / Spooooky），导入前会检查 ID 是否冲突，并可选择同时写入原版砖块定义；附带六套 Tileset 模板（better / framework / spooooky / vanilla / vanilla_background / vanilla_foreground）。

### 批量脚本（内置 14 个，均支持多选）

- **批量修改**：更改属性、在实体或触发器中替换文本。
- **房间处理**：将填充区域转换为房间（砖块取自相邻房间）、翻转房间内容或位置。
- **自动补全**：自动添加背景砖块（生成并填充背景砖）；在周围自动添加背景砖块（沿前景砖边缘与圆刺周围补充）；自动添加填充区域（沿房间边缘扩展实心砖，并生成整砖填充房间）；在对象周围添加尖刺（沿实体周围或前景砖区域轮廓添加）；在区域内添加圆刺（在圆形区域内批量添加，右键可复制现有配置）。
- **素材与致谢**：获取 Decal 署名、获取默认砖块集署名；转移已使用的 Decal（把地图用到的 Decal 从其他 Mod 复制进当前 Mod）；导出为 Zip（更新 Mod 版本并导出整个 Mod 文件夹）。
- **Mod 创建**：创建模板 Mod（新建含空白地图与默认 Celeste XML 的 Mod 文件夹）。
- **外部脚本**：支持加载 Mod 自带的 `Loenn/scripts` 脚本（兼容旧版 `LoennScripts`），内置脚本列表与参数界面已汉化；脚本可调整顺序、收藏，重名时会分别区分显示。


---

## 安装

### Windows

解压 `Clover-<版本>-windows.zip` 至空目录，运行 `Clöver.exe`。

### macOS

解压 `Clover-<版本>-macos.zip` 得到 `Clover.app`。首次运行若被系统拦截，在终端执行：

```bash
xattr -dr com.apple.quarantine /路径/到/Clover.app
chmod +x /路径/到/Clover.app/Contents/MacOS/*.sh
```

### Linux

解压 `Clover-<版本>-linux.zip` 后执行：

```bash
chmod +x Clöver.sh
./Clöver.sh
```

压缩包内已包含 `nfd.so` 与 `nfd_zenity.so`。

---

## 从原版 Lönn 迁移

- 配置文件独立：本分支使用 `loenn2-settings.conf`，不会覆盖原版的 `settings.conf`；首次启动时会从原版配置迁移一次。
- 语言设置位于 Settings → General → Language，切换后需重启 Clöver 生效。
- 插件优先读取 Mod 的 `Loenn2/` 目录，该目录不存在时回退至 `Loenn/`，现有插件通常无需修改。

## 快捷键

操作方式与原版一致，全部可在 Settings → Hotkeys 中修改。

| 快捷键 | 作用 |
|---|---|
| `Ctrl + S` / `Ctrl + Shift + S` | 保存 / 另存为 |
| `Ctrl + Z` / `Ctrl + Shift + Z` | 撤销 / 重做 |
| `Ctrl + T` / `Ctrl + Shift + T` | 新建房间 / 配置当前房间 |
| `Alt + 方向键` | 移动房间 |
| `Ctrl + A` / `Ctrl + Shift + A` | 全选 / 取消选择 |
| `Ctrl + C` / `Ctrl + X` / `Ctrl + V` | 复制 / 剪切 / 粘贴 |
| `Q` / `E`、`A` / `D` | 调整宽度、高度（按住 `Ctrl` 为 1 像素步进） |
| `L` / `R`、`V` / `H` | 旋转、翻转 |
| `~` | 信息面板 |
| `Alt + F` | 地图搜索 |
| `Tab` | 隐藏侧边栏 |
| `x` | 切换当前/上一个工具 |
| 滚轮 | 缩放画布 |
| 按住右键拖动 | 平移视图 |

## 界面截图

![贴花自由变换演示](https://github.com/user-attachments/assets/7841cda1-4b19-45e8-b9cc-022f293a89ce)

*拖动手柄，直接缩放或旋转贴花。*

![主窗口](docs/examples/example1.png)

![房间编辑](docs/examples/example2.png)

![设置窗口](docs/examples/example3.png)

![素材面板](docs/examples/example4.png)

![滤镜预览](docs/examples/example5.png)

![Stylegrounds 面板](docs/examples/example6.png)

![依赖窗口](docs/examples/example7.png)

## 反馈

问题与建议请提交至本仓库的 Issues，并说明操作步骤、预期结果与实际结果，尽量附上日志文件。

日志位置：Windows `%LOCALAPPDATA%\Loenn\`，macOS `~/Library/Application Support/Loenn/`。

## 关于本分支

上游项目为 [Lönn](https://github.com/CelestialCartographers/Loenn)；本分支直接 fork 自 [LuckyBoy-7/Loenn](https://github.com/LuckyBoy-7/Loenn) 的 `better-loenn` 分支 `v1.1.10`（`b084a59`），该分支本身基于上游的 `ui-olympUI` 分支。`v1.1.10` 之后的改动均由本仓库维护。

本分支由社区维护，属于非官方分支，与 Celeste 开发团队、原版 Lönn 作者、`better-loenn` 分支作者均无隶属关系。原版 Lönn 的问题请提交至原仓库。

原版 Lönn 是 [Ahorn](https://github.com/CelestialCartographers/Ahorn) 的后继项目，后者基于 [Maple](https://github.com/CelestialCartographers/Maple)。

## 许可

本项目源代码与资源（除下方列出的例外）沿用 Lönn 的 [MIT 许可](LICENSE)。

Lönn 的 logo 版权归原作者所有，仅可随原版软件分发。若基于本项目二次开发，请使用自己的名称与标识，避免与原版 Lönn 混淆。

本项目包含并使用以下开源项目：

- [dkjson](https://github.com/LuaDist/dkjson)
- [lua-yaml](https://github.com/exosite/lua-yaml)
- [luafilesystem 的 FFI 实现](https://github.com/sonoro1234/luafilesystem)
- [luajit-request 的一个 fork](https://github.com/Vexatos/luajit-request)
- [Selene](https://github.com/Vexatos/Selene)
- [xml2lua](https://github.com/manoelcampos/Xml2Lua)

依赖：

- [LÖVE](https://love2d.org/)
- [nativefiledialog 的 lua 绑定 fork](https://github.com/Vexatos/nativefiledialog/tree/master/lua)
- [libcurl](https://curl.se/libcurl/)
