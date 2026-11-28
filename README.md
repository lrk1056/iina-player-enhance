[English](README.md) | 简体中文

<p align="center">
<img height="256" src="./assets/logo.jpeg">
</p>

<h1 align="center">IINA</h1>

<p align="center">IINA 是一款 <b>现代化</b> 的 macOS 视频播放器。</p>
</p>

本项目是基于 [IINA](https://github.com/iina/iina) 1.5.1 的二次开发分支，新增视频无损剪辑保存等功能，相当于把 IINA 的播放能力与 QuickTime Player 的剪辑能力整合在一起。

> **非官方分支**：本项目与 IINA 官方团队无隶属关系，不以官方名义分发。上游 IINA 以 GPLv3 发布，本项目作为其衍生作品同样遵循 GPLv3，详见 [COPYING](./COPYING)。

<img height="256" src="./assets/Snipaste_2026-11-20_14-02-41.jpeg">

<img height="256" src="./assets/Snipaste_2026-11-20_14-04-06.jpeg">

---
[![Crowdin](https://badges.crowdin.net/iina/localized.svg)](https://crowdin.com/project/iina)

## 功能特性

* 基于 [mpv](https://github.com/mpv-player/mpv)，在 macOS 上提供最佳的解码能力
* 专为现代版本的 macOS（11.0+）设计
* 涵盖视频与音乐所需的一切功能：字幕、播放列表、章节……以及更多、更多！
* 无损视频剪辑，进度条内建修剪编辑器
* 支持 Force Touch、画中画以及进阶 Touch Bar
* 可自定义的用户界面，包括多种配色方案与屏幕控制器（OSC）布局位置
* 为音频文件设计的独立音乐模式
* 视频缩略图
* 在线字幕搜索与智能本地字幕匹配
* 无限制的播放历史记录
* 便捷且可交互的视频/音频滤镜设置
* 完全可自定义的键盘、鼠标、触控板与手势控制
* 面向高级用户的 mpv 配置文件与脚本系统
* 提供命令行工具与浏览器扩展
* 持续活跃开发中

## 视频剪辑

IINA 可以在不改动原文件的前提下修剪视频。编辑列表在保存之前仅存在于内存中，结果始终写入一个新文件。

### 进入与退出

使用 **Clip**（剪辑）菜单，或按下 <kbd>⌘T</kbd>。编辑器会在当前播放位置打开，且不会改变播放/暂停状态。

* <kbd>⌘T</kbd> — 进入或退出剪辑编辑器
* <kbd>⌘Y</kbd> — 在播放头位置分割
* <kbd>⌘⌫</kbd> — 删除选中的片段
* **Clip → Keep Only Selected Segment**（仅保留选中片段）— 丢弃其余所有内容
* <kbd>⌘E</kbd> — 保存剪辑
* <kbd>⌘Z</kbd> / <kbd>⇧⌘Z</kbd> — 撤销 / 重做（最多 5 步）

### 使用编辑器

拖动进度条两端的黄色手柄，即可设定选中片段的起点与终点。进度条会区分编辑状态：

* **实心黄色** — 将被保留的部分。选中片段的显示亮度高于其他保留片段。
* **带斜线纹理的灰色** — 将被丢弃的部分。
* **带菱形节点的亮色竖线** — 分割点。多个分割点可以共存，并可一目了然地计数。

在没有编辑时，进度条保持正常外观。

### 保存剪辑

**Save Clip…**（保存剪辑，<kbd>⌘E</kbd>）会在源文件所在目录建议 `<原文件名>-clip.<扩展名>`，常见容器沿用原扩展名，其他情况回退为 `.mkv`。源文件永远不会被覆盖；选择它作为保存目标会被拒绝。控制栏会显示导出进度，并提供取消按钮。

### 已知限制

* 导出采用流复制（stream copy）而不重新编码，因此剪切点会对齐到关键帧，无法做到逐帧精确。
* 仅复制视频与音频流；字幕和附件不会被包含。
* 撤销历史上限为 5 步。**Reset**（重置）可随时恢复到未编辑的范围。
* 迷你播放器、画中画模式以及网络流中不可使用剪辑编辑器。编辑期间会隐藏 A-B 循环手柄。

## 构建

IINA 使用 mpv 进行媒体播放。要构建 IINA，你可以获取我们已经构建好的库副本（按照下面的说明操作），也可以跳转到[这些说明](#手动构建-mpv)自行构建。

### 使用预编译库

1. 运行以下命令下载预编译库

```console
./other/download_libs.sh
```

> [!TIP]
> - 默认情况下，脚本会下载 universal（通用）二进制文件。你也可以使用 `--arch <ARCH>` 下载特定架构的二进制文件（`universal`、`arm64` 或 `x86_64`）
> - 文件会并行下载（默认 5 个并发）。可以使用 `--parallel <N>` 修改并发数（从 1 起不设上限）
> - 如果要构建旧版本的 IINA，必须修改脚本中的 `DYLIBS_DOWNLOAD_PATH` 以下载对应的 dylibs。例如 `https://iina.io/dylibs/1.2.0/universal/fileList.txt`。

> [!NOTE]
> 构建过程会从 `deps/lib` 复制库文件，并要求存在 `deps/executable/youtube-dl`。如果构建在 Copy 阶段失败，请确认两者都存在；并按照[手动构建 mpv](#手动构建-mpv)中的说明链接 `yt-dlp`。

2. 使用[最新公开发布的 Xcode](https://apps.apple.com/app/xcode/id497799835) 打开 iina.xcodeproj。*使用其他版本可能导致 IINA 无法构建。*

3. 构建项目。

### 手动构建 mpv

1. 构建你自己的 mpv 副本。可以使用我们的[官方构建脚本](https://github.com/iina/deps-buildscripts)来构建 mpv 及所有其他依赖。

2. 运行 `other/parse_doc.rb`。该脚本会获取最新的 mpv 文档并生成 `MPVOption.swift`、`MPVCommand.swift` 和 `MPVProperty.swift`。将它们从 `other/` 复制到 `iina/`，替换现有文件。仅在更新 libmpv 时需要执行此步骤。注意：如果 API 发生变化，播放器源代码可能也需要相应修改。

3. 将 *yt-dlp* 依赖链接到 deps/executable

   ```console
   mkdir -p deps/executable
   ln -s $(which yt-dlp) deps/executable/youtube-dl
   ```

4. 使用[最新公开发布的 Xcode](https://apps.apple.com/app/xcode/id497799835) 打开 `iina.xcodeproj`。*使用其他版本可能导致 IINA 无法构建。*

5. 在侧边栏的 Frameworks 分组中移除所有 `.dylib` 文件的引用，然后通过右键菜单点击 "Add Files to iina..."，将 `deps/lib` 中的所有 `.dylib` 文件添加到该分组。

6. 将所有导入的 `.dylib` 文件加入 iina target 的 "Build Phases" 标签页下的 "Copy Dylibs" 阶段。

7. 确保 "Build Phases" 下的 "Link Binary With Libraries" 阶段中包含所需的 `.dylib` 文件。Xcode 应该已经自动添加了所有 dylibs。

8. 构建项目。


## IINA 插件列表

### 官方插件
- **[Online Media](https://github.com/iina/plugin-online-media)** (`iina/plugin-online-media`) - 增强在线流媒体播放与下载体验。
- **[OpenSubtitles](https://github.com/iina/plugin-opensub)** (`iina/plugin-opensub`) - 搜索并下载字幕。
- **[User Scripts](https://github.com/iina/plugin-userscript)** (`iina/plugin-userscript`) - 运行自定义 JavaScript 片段。

### 社区插件

社区插件可以在 IINA 的「设置 → 插件」中的插件商店里直接浏览与安装。列表维护在 [`plugins.json`](plugins.json) 中。

<img src="https://iina.io/img/blog/150-release/plugin-store.png" alt="IINA 插件商店" width="600">

> 💡 **想让你的插件被收录？**
>
> 提交一个 pull request，在 [`plugins.json`](plugins.json) 中添加一条记录，并保持列表按 `name` 字母顺序排列：
>
> ```json
> {
>   "name": "我的插件",
>   "url": "https://github.com/username/iina-my-plugin",
>   "desc": "用一句话简要描述插件的功能。",
>   "id": "com.username.my-plugin"
> }
> ```
>
> `id` 必须与你插件的 `Info.json` 中的 `identifier` 一致。合并后，你的插件就会出现在应用内的插件商店中。
>
> 想开发一款插件？请查阅[插件文档](https://docs.iina.io/)了解插件的工作原理。

---

## 许可证

本项目是 [IINA](https://github.com/iina/iina) 的衍生作品，遵循 GNU General Public License v3.0，全文见 [COPYING](./COPYING)。上游代码版权归 IINA 作者所有；本项目新增修改的版权归其贡献者所有。
