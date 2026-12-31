<div align="center">

<img src="assets/icons/miao.png" alt="MiaoPic Logo" width="96" height="96" />

# MiaoPic

**为设计师与创作者打造的本地优先视觉素材库、专业看图与情绪板工具**

Rust 核心引擎 · Qt 6 GPU 渲染 · 全格式色彩管理 · 无限画布白板 · 本地 AI & MCP 生态

[![Version](https://img.shields.io/badge/version-v1.1.0-111111?style=flat-square)](https://github.com/josephxie1/MiaoPic/releases)
[![Platform](https://img.shields.io/badge/platform-Windows%20x64-0078D6?style=flat-square)](https://github.com/LLLEIHH/MiaoPic/releases)
[![Stack](https://img.shields.io/badge/built%20with-Rust%20%2B%20Qt%206-E46F2A?style=flat-square)](#架构与源码构建)
[![License](https://img.shields.io/badge/license-GPL--3.0-2EA043?style=flat-square)](LICENSE)

[核心亮点](#为什么选择-miaopic) · [界面预览](#界面预览) · [快速上手](#快速上手) · [浏览器采集](#4-浏览器灵感捕获助手) · [AI 与 MCP](#5-内置-ai-助手与-mcp-生态) · [源码构建](#架构与源码构建)

</div>

---

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/gallery-hero-dark.webp" />
    <source media="(prefers-color-scheme: light)" srcset="docs/images/gallery-hero-light.webp" />
    <img src="docs/images/gallery-hero-dark.webp" alt="MiaoPic 主画廊界面预览（支持深色与浅色主题自适应切换）" width="100%" />
  </picture>
</p>
<p align="center"><sub>主画廊瀑布流视图 · 自适应深色 / 浅色双主题、彩色文件夹树、标签云与悬浮缩放控制栏</sub></p>

## 为什么选择 MiaoPic？

视觉创作者的素材往往散落在本地硬盘、NAS、网盘与无数浏览器标签页里。**MiaoPic** 致力于把「收藏 → 整理 → 查图 → 挑图 → 摆情绪板 → AI 协同创作」收束到一个**极速、克制、完全离线可控**的桌面工作台里：

- **原生级流畅与轻量化**：底层存储、图像解码、缩略图调度与检索全部由 Rust 驱动，前端基于 Qt 6 Quick + D3D11 硬件加速渲染。冷启动 `< 1 秒`，完整单文件安装包仅 **~45 MB**，无需管理员权限即可安装，卸载时按清单精准清理且绝不误删用户素材库。
- **数据完全归你，不绑架目录**：支持 **托管库（去重收纳）** 与 **索引库（原地映射）** 两种模式，兼容本地硬盘、移动硬盘、NAS 与网盘同步目录；内置 **Eagle `.library` 导入**，轻松平滑迁移已有资产。
- **开箱即用的专业解码与色彩还原**：从常规图片到 PSD/PSB、RAW、EXR、UltraHDR、AVIF、JXL、SVG、PDF/AI/EPS 全面原生内置，省去繁琐的外部解码器折腾。
- **真正顺手的创作闭环**：内置独立窗口无限白板、挑图对比工作台、相似图查重、浏览器拖拽采集、本地/多模型 AI 助手与 MCP Server，既能独自高效工作，也能让 AI Agent 帮你整理灵感。

---

## 界面预览

<table>
  <tr>
    <td width="50%" align="center">
      <img src="docs/images/board-moodboard.webp" alt="无限画布情绪板与灵感白板" width="100%" /><br />
      <sub><b>自由白板 / 情绪板</b> · 点阵画布、自由排版、文字便签与高清拼图导出</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/images/lightbox-inspector.webp" alt="灯箱看图与悬浮详情检查器" width="100%" /><br />
      <sub><b>超清灯箱与悬浮检查器</b> · 主色调一键复制（CSS/JSON/HEX）、星标备注与 C2PA / AI 溯源</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img src="docs/images/ai-sidebar.webp" alt="内置画室 AI 助手侧边栏" width="100%" /><br />
      <sub><b>画室 AI 助手</b> · 打标 + OCR、图钉批注、反推提示词、白板联动与语义检索</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/images/gallery-hero-light.webp" alt="浅色主题主画廊视图" width="100%" /><br />
      <sub><b>浅色主题工作台</b> · 细腻中性灰层级、毛玻璃浮层与全格式原图缩略图管线</sub>
    </td>
  </tr>
</table>

<details>
<summary>查看自绘无边框单文件安装向导预览（~45 MB，免管理员权限安装）</summary>
<p align="center">
  <img src="docs/images/installer-welcome.webp" alt="MiaoPic 自绘 Windows 安装向导" width="72%" />
</p>
</details>

---

## 核心特性

### 1. 双模式本地素材库与多维检索
- **托管库 & 索引库自由切换**：
  - **托管库**：基于内容寻址（BLAKE3 去重）自动归档管理，适合集中沉淀灵感素材。
  - **索引库**：直接扫描并映射你现有的本地目录或 NAS 同步文件夹，保留原有目录与文件名结构。
- **立体化组织体系**：支持多级彩色磨砂文件夹、标签、星级评分、素材堆叠（Stack）、智能文件夹、回收站与完整撤销/重做。
- **毫秒级多维找图**：支持关键词全文检索（SQLite FTS5）、主色与色相条筛选、以图搜图（视觉相似检索）、自然语言检索以及结构化搜索语法。

### 2. 全格式专业解码与色彩管线
无需额外安装第三方系统编解码器，核心引擎直接提供高质量解码与分块超清预览：

| 类别 | 支持格式 |
|---|---|
| **常规与现代图像** | PNG、JPEG、WebP、GIF、BMP、ICO、QOI、TIFF、TGA、DDS、AVIF、HEIC / HEIF、JPEG XL (JXL)、JPEG XR (JXR) |
| **设计稿与矢量文档** | PSD、PSB、SVG、PDF、AI、EPS |
| **摄影与高动态范围** | Camera RAW、OpenEXR、Radiance HDR、UltraHDR（GainMap 编码与还原） |

- **专业色彩管理**：内置 ICC 色彩配置、Display-P3、CMYK 与 LUT 支持，以及 HDR 亮度色调映射，确保看图与导出色彩准确一致。
- **批量无损处理与导出**：支持常见格式批量转换、尺寸/画质预设导出，以及剪贴板直贴入库与外部设计软件一键打开。

### 3. 丝滑画廊、挑图工作台与无限情绪板（白板）
- **高帧率浏览体验**：瀑布流与网格双视图虚拟化渲染，三级自适应缩略图桶与超清 LOD 分块灯箱，大图缩放清晰跟手。
- **挑图与查重工作台**：
  - **挑图（Culling）与多图对比**：并排细节比对、快捷星标/筛除，大幅提升摄影与生图选片效率。
  - **查重清理（Duplicate Studio）**：快速发现完全重复与视觉近似素材，释放磁盘空间。
- **独立窗口情绪板（Board）**：
  - 支持在独立窗口中打开无限画布，与主画廊并排拖拽使用。
  - 支持图片自由排布、非破坏性裁剪、文字标注、图层顺序调整、自动对齐排版以及一键导出高清拼图 PNG。

### 4. 浏览器灵感捕获助手
内置跨浏览器扩展（支持 **Chrome / Edge / Firefox MV3**），随安装包直接附带在 `extensions/browser-capture/` 目录，零繁琐配置，启动桌面端后自动发现并弹窗**一键允许连接**：

| 采集方式 | 默认快捷键 | 适用场景 |
|---|---|---|
| **拖动图片采集** | 鼠标拖动 `> 24px` | 右侧自动滑出文件夹树面板，拖到目标文件夹松手即入库，支持搜索与现场新建目录 |
| **区域无损截图** | `Alt+Shift+A` | 冻结网页无损帧，8 方向精准微调选区并选择目录存入 |
| **可视区域采集** | `Alt+Shift+V` | 仅截取网页内容区（不含书签栏与系统桌面），一键静默入库 |
| **保存画板图片** | `Alt+Shift+B` | 自动识别页面高分原图与 `srcset`，按页面标题建目录并结合 BLAKE3 增量去重 |
| **批量筛选采集** | `Alt+Shift+M` | 全屏图库浮层，按尺寸与格式筛选后统一打标、指定目录批量入库 |

- **AI 绘图站点元数据自动提取**：内置 **Midjourney**、**即梦 / Dreamina**、**可灵 / KlingAI** 等站点适配器，入库时自动记录 Prompt、模型参数与来源链接。

> 详细使用说明见 [浏览器采集插件文档](extensions/browser-capture/README.md)。

### 5. 内置 AI 助手与 MCP 生态
- **多模型自由接入**：支持 OpenAI 兼容接口、Gemini、Ollama / LM Studio 本地服务以及可选独立进程隔离的本地 ONNX 推理（`miaopic-ai-worker`）；API Key 仅存于 Windows 系统凭据加密存储（DPAPI），绝不写入素材库或随同步泄露。
- **看得见的智能整理**：支持自动打标、摘要、自然语言搜图与 AI 整理提案；涉及批量修改的操作提供 **Diff 预览与人工确认**，支持按批次一键撤销，**默认禁止删除原图**。
- **开箱即用的 MCP Server**：内置混合形态 MCP 服务（Streamable HTTP + `miaopic-mcp.exe` stdio 桥接），让 **Cursor、Claude Desktop、Antigravity** 等外部 AI Agent 实时感知当前选区、检索参考图、批量整理标签目录并协同编排白板。

> 架构与接入细节见 [AI 与 MCP 架构设计文档](docs/ai-and-mcp-architecture.md)。

### 6. 开放的插件与扩展 SDK
- 提供面向 **Node.js / Python / Rust** 的插件开发 SDK 与 CLI 校验工具，以及面向自定义解码器的 **L3 Codec ABI** 扩展规范。
- 详见 [SDK 使用指南](sdk/README.md)、[插件开发文档](docs/plugin-development.md) 与 [L3 编解码插件构建说明](docs/l3-codec-plugins-build.md)。

---

## 快速上手

### 1. 下载与安装（Windows 10 / 11 x64）
1. 前往 [GitHub Releases](https://github.com/LLLEIHH/MiaoPic/releases) 下载最新版 `MiaoPic-Setup-win-x64.exe`（可对照同名 `.sha256` 文件核验完整性）。
2. 双击运行自绘安装向导，默认安装至用户目录（**无需管理员权限**），几秒即可完成安装。
3. 内置检查更新支持 **GitHub Releases 与国内镜像** 自动切换，下载前强制执行文件体积与 SHA-256 完整性校验。

### 2. 导入已有素材或 Eagle 素材库
- **全新开始**：启动后选择「新建托管库」或「索引现有文件夹」，直接拖入图片、文件夹或粘贴剪贴板即可开始管理。
- **从 Eagle 迁移**：在素材库管理菜单中选择导入 Eagle `.library` 目录，保留原有文件夹结构、标签与素材元数据。

### 3. 安装浏览器采集插件
- **Chrome / Edge**：打开 `chrome://extensions`（或 `edge://extensions`）→ 开启「开发者模式」→ 点击「加载已解压的扩展程序」→ 选择安装目录下的 `extensions/browser-capture`（或其中的 `dist/chromium`）。
- **Firefox**：打开 `about:debugging#/runtime/this-firefox` → 载入 `extensions/browser-capture/dist/firefox/manifest.json`。
- 保持 MiaoPic 桌面端处于打开状态，点击浏览器扩展图标并在桌面端弹窗点击 **「允许连接」** 即可完成配对。

---

## 常见问题（FAQ）

<details>
<summary><strong>托管库和索引库应该怎么选？</strong></summary>

- 如果你习惯把各处搜集的图片集中丢进软件统一管理、自动去重，推荐 **托管库**。
- 如果你的图片已经在本地硬盘、移动硬盘或 NAS/网盘中整理好了目录结构，希望保留原路径并与其他软件共同读写，推荐 **索引库**。

</details>

<details>
<summary><strong>Windows 运行安装包时提示 SmartScreen 未知发布者怎么办？</strong></summary>

MiaoPic 为个人/社区驱动的开源免费项目，暂未购买商业 EV 代码签名证书，因此 Windows Defender SmartScreen 在新版本发布初期可能会弹出安全提醒。你可以点击「更多信息 → 仍要运行」，并在安装前使用 Release 附带的 `.sha256` 文件校验安装包哈希，或直接从本仓库源码自行编译打包。

</details>

<details>
<summary><strong>卸载 MiaoPic 会删除我的图片素材库吗？</strong></summary>

不会。安装程序在安装时会生成精确的 `install-manifest.json` 清单，卸载时仅移除清单内的程序文件、快捷方式与卸载注册表项，绝不触碰你独立的图片目录与素材库数据。

</details>

<details>
<summary><strong>MiaoPic 会上传我的图片或 API Key 吗？</strong></summary>

MiaoPic 坚持本地优先原则：不内置任何遥测或云端账号体系，所有素材与索引均保存在本机；仅当你主动配置并调用第三方云端 AI 接口、或检查软件更新时才会发起对应网络请求。

</details>

---

## 架构与源码构建

> 以下内容面向希望参与开发、审查代码或自行编译打包的开发者。

### 目录结构

```text
.
├── apps/desktop-qt/          # Qt 6 Quick / C++20 桌面客户端、QML 界面与 CTest 集成测试
├── crates/
│   ├── miaopic-core/         # Rust 核心引擎（SQLite/FTS5、解码、色彩、缩略图、同步、白板、检索）
│   ├── miaopic-ffi/          # C ABI 桥接层与异步 Tokio 运行时
│   ├── miaopic-ai/           # 统一 AI 协议、DPAPI 凭据存储与工具编排
│   ├── miaopic-ai-worker/    # 独立进程 AI 推理薄启动器
│   ├── miaopic-mcp/          # 内嵌 Streamable HTTP & stdio MCP Server
│   ├── installer/            # 自绘无边框单文件安装/卸载程序（miaopic-installer）
│   ├── miaopic-plugin-sdk/   # Rust 插件 SDK
│   └── miaopic-codec-abi/    # L3 编解码扩展 ABI 定义
├── extensions/browser-capture/  # Chrome / Edge / Firefox MV3 浏览器采集扩展
├── sdk/                      # Node.js / Python / Rust 扩展 SDK 与校验 CLI
├── scripts/                  # Windows 一键打包、洁净验收与 GPL-3.0 合规审计脚本
└── docs/                     # 架构与插件开发专题文档
```

### 环境要求（Windows x64）
- Rust Toolchain（stable MSVC）
- Visual Studio 2022+（含 C++ 桌面开发工具链）
- CMake + Ninja
- Qt `6.8.3`（`msvc2022_64`，设置 `QT_ROOT` 环境变量或默认安装在 `C:\Qt\6.8.3\msvc2022_64`）
- Node.js（用于构建和测试浏览器扩展）

### 本地构建与测试

```powershell
# 1. 运行 Rust 工作区全部单元测试
cargo test --workspace

# 2. 构建 Qt 6 桌面端并运行全部 CTest 集成测试
cmake --preset windows-msvc
cmake --build --preset windows-msvc
ctest --preset windows-msvc --output-on-failure

# 3. 测试并打包浏览器采集插件
node --test extensions/browser-capture/tests/extension.test.mjs
node extensions/browser-capture/scripts/build.mjs
```

### 一键发布打包与洁净验收

```powershell
# 编译 Release、裁剪最小 Qt 运行库、执行 GPL-3.0 许可证审计并生成单文件安装包与 .sha256
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/package-win.ps1

# 隔离环境变量下执行静默安装、健康检查烟测与零残留卸载端到端验收
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/verify-clean-package.ps1
```

---

## 开源协议与致谢

- 本项目基于 **GNU General Public License v3.0 (GPL-3.0)** 开源，详见 [LICENSE](LICENSE)。
- 完整的第三方开源组件版权与 NOTICE 声明见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
- 桌面端内置 **更纱黑体 UI 简体中文（Sarasa UI SC）**，遵循 SIL Open Font License 1.1（详见 `assets/fonts/OFL.txt`）。
