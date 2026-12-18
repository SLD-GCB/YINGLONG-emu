# 应龙模拟器（Yinglong）

<img src="软件图标/JIAOLONG.png" width="160" alt="应龙模拟器图标">

应龙（Yinglong）是一个面向 Windows 的 Nintendo Switch 模拟器前端，使用 **Flutter** 重写了界面，后端直接复用 **Eden**（yuzu 分支，C++ / Vulkan）的完整模拟内核，并在其之上修复了多个上游遗留问题，但是Banner Saga1-3这一款游戏，运行时，会出现画面叠压，渲染出错的问题，还有拖影问题极其严重，我无法为这一款游戏做适配，因为历经三天仍然没有结果，希望各位可以提供一个现成的可以跑通的模拟器给我做参考，谢谢

本软件**不包含任何任天堂游戏、密钥或系统文件**，请自行准备并仅运行自己合法拥有的游戏备份。

# 性能展示

<img width="1618" height="917" alt="image" src="https://github.com/user-attachments/assets/9b7fe995-5d4b-4faa-a5c0-af7a41d66dd4" />

<img width="1918" height="1027" alt="屏幕截图 2026-12-18 193054" src="https://github.com/user-attachments/assets/9b3ca566-1498-4333-873c-995901cfd95d" />

<img width="1915" height="1045" alt="屏幕截图 2026-12-18 192922" src="https://github.com/user-attachments/assets/156d2775-e795-4a0f-a61c-3a8571b70a0c" />

<img width="1918" height="947" alt="屏幕截图 2026-12-18 193412" src="https://github.com/user-attachments/assets/ce0c01c4-4902-43cb-adc5-e60f3b232fb1" />

---

## 功能特性

### 游戏库
- 自动扫描游戏目录，识别 `.xci` / `.nsp` / `.nro` / `.ncz` / `.xcz`
- 读取 NACP，显示**中文游戏名**（按设置的系统语言挑选），封面图标
- 多游戏合卡（如 Banner Saga 1-3）自动拆分为独立条目，各自封面/版本
- 同一 TitleID 的更新与 DLC 自动归组，更新取**版本最高**的一个
- 顶部按钮：添加目录、导入密钥、导入固件、刷新、强制重读、列表/网格视图
- 刷新时右下/居中显示进度，完成后提示游戏数与补丁数

### 启动与加载
- 加载页面（类似 Ryujinx 风格）：游戏封面 + 「正在启动 游戏名」+ 取封面主色的进度条
- 引擎窗口从创建时就是前端子窗口，不再闪现独立窗口
- 顶部菜单栏可返回游戏库、显示帧率、重启引擎、退出游戏
- 启动游戏前可选择账号

### 游戏内容加载
- 本体、更新、DLC 一起加载
- **修复 Eden 上游问题**：更新包 ExeFS 只在 NCA 层与本体合并，更新里的 `main` / `rtld` 正确覆盖本体（《塞尔达传说 王国之泪》1.4.2 等游戏可直接启动）
- 更新版本查询修复（不再显示 `v0.0.0`）

### 补丁与金手指
- 扫描时自动识别 LayeredFS 补丁（`romfs` / `exefs`）与金手指（`cheats`）
- 自动安装到 `sdmc/atmosphere/contents/<TitleID>/<包名>/`
- 每个补丁包独立子目录，互不覆盖
- **同一份补丁/金手指只导入一次**（按内容哈希去重，自动清理历史重复项）
- 金手指**默认关闭**，在「补丁 / 金手指」页逐条选择启动时启用的条目
- 游戏启动后右上角 `</>` 只显示本次已启用的金手指，**不支持运行中开关**
- 删除补丁只删除引擎内副本，不动源文件

### 输入
- 手柄映射（XInput/SDL），绑定时使用**引擎枚举的真实 GUID**
- ZL/ZR 触发轴、右摇杆轴位映射修正
- 绑定界面实时预览按键/轴状态
- 每个按键/轴可单独重绑定

### 联网
- 设置项「飞行模式」：默认关闭，允许联网
- NIFM 网络状态不再依赖本机 IPv4 探测（与 Ryujinx 行为对齐）
- 伪设备 ID 缺失时可用程序 ID 派生，避免联网游戏启动崩溃
- SSL 非阻塞握手修复，读写前按需握手；ALPN 原样透传（h2/h3 由游戏决定）
- 模拟网络账号：`acc` 缓存接口、`acc:aa`、`CheckNetworkServiceAvailabilityAsync` 异步可用性
- 实测可进入 Ylands 等联网游戏主菜单

### 账号与存档
- 「用户」页创建/重命名/删除账号，选择启动账号
- 启动时选择账号
- **每个账号独立存档**：`sdmc` 之外，`profiles/<UUID>/save` 通过 junction 挂到 `nand/user/save`
- 游戏页顶部显示当前用户

### 界面
- 全中文界面
- 固定深海蓝 + 青蓝配色，不提供主题切换或自定义主题
- 左侧导航：游戏库、输入、联机、用户、设置、关于
- 「关于」页包含使用方法和注意事项
- 应用图标：`软件图标/JIAOLONG.png`（exe 图标、窗口图标、左侧头像统一使用）

---

## 架构

```
Yinglong.exe            启动器：解包 runtime、设置环境变量、启动前端
Yinglong.pak            打包后的前端 + 宿主 + 启动器资源
yinglong/
  runtime/<版本>/       解包后的前端运行时
    yinglong.exe        Flutter 前端
    eden_host.dll       宿主 DLL（Win32 窗口、进程、文件、FFI 桥接）
  engine/
    eden-cli.exe        Eden 引擎（yuzu-cmd）
    *.dll               引擎依赖、MSVC 运行时
    user/               引擎便携数据目录（密钥、固件、存档、配置）
  frontend/             前端数据（游戏库缓存、封面、用户、主题）
```

- 前端与引擎为**两个进程**：前端通过 `eden_host.dll` 启动并嵌入引擎窗口
- `eden_host.dll` 链接 Eden 的 `core` / `common`，在进程内读取 NACP 元数据、校验与转换补丁
- 引擎窗口通过 `YINGLONG_PARENT_HWND` 在创建时即成为前端子窗口
- 金手指选择在加载时生效：前端把已启用条目名称写入 `cheat_state/<TitleID>.ctrl`，引擎 `TextCheatParser` 在加载作弊表时只启用这些条目；运行中不写入

---

## 使用方法

1. **准备密钥与固件**
   - 密钥：`prod.keys`（放入引擎的 `user/keys` 或通过设置导入）
   - 固件：通过设置导入 NAND 目录
   - 下载地址：https://github.com/SLD-GCB/ryujinx/releases
2. **添加游戏目录**：游戏库 → 右上角「添加游戏目录」
3. **刷新**：识别游戏、封面、更新、DLC 与补丁
4. **配置手柄**：输入页绑定按键并保存
5. **选择账号**：用户页创建账号
6. **启动游戏**：双击游戏卡片，加载页结束后进入游戏

### 数据位置

所有数据都在 `Yinglong.exe` 同级的 `yinglong/` 目录下，**不写入系统盘**。迁移时整体复制即可。

- 存档：`yinglong/engine/user/nand/user/save`（按账号切换为 junction）
- 账号存档：`yinglong/engine/user/profiles/<UUID>/save`
- 补丁/金手指：`yinglong/engine/user/sdmc/atmosphere/contents/<TitleID>/`
- 前端缓存：`yinglong/frontend/`

---

## 构建

要求：

- Windows 10/11 x64
- Visual Studio 2026 Build Tools（MSVC 19.50+，Eden 强制要求）
- CMake
- Flutter（默认路径 `D:\flutter`，可在 `build.ps1` 中修改）

仓库根目录**只有一个打包脚本**：

```powershell
powershell -ExecutionPolicy Bypass -File build.ps1
# 可选参数
build.ps1 -Version 1.1.2 -SkipFlutter -NoZip -Jobs 8
# 生成 Windows release 包（dist\release\Yinglong-<版本>-win-x64.zip + .sha256）
build.ps1 -Release
```

脚本完成：CMake 构建（`yuzu-cmd`、`eden_host`、`eden_pack`、`yinglong_launcher`）→ Flutter 构建 → 组装 pak → 生成 `dist/Yinglong` → 校验 → 打 zip。

应用图标来自 `软件图标/JIAOLONG.jpg`，同目录的 `JIAOLONG.ico` / `JIAOLONG.png` 供打包与前端使用；替换图标后重新运行 `build.ps1` 即可。

---

## 首次启动提示「Windows 已保护你的电脑」

这是 Windows Defender SmartScreen 对未签名程序的常规提示，不是病毒报警（本项目没有购买代码签名证书）。

处理方式：

- 点击 **「更多信息」→「仍要运行」**，只需一次
- 或解除下载锁定后再解压/运行：

```powershell
Unblock-File .\Yinglong-1.1.4-win-x64.zip
# 已解压时：
Get-ChildItem .\Yinglong-1.1.4-win-x64 -Recurse -File | Unblock-File
```

## 注意事项

- 密钥与固件需自行准备，本软件不提供也不分发
- 仅用于自己合法拥有的游戏备份
- 更新包只加载版本最高的一个
- 补丁需为 LayeredFS 结构（`romfs` / `exefs` / `cheats`），zip 不会自动解压
- 金手指可能影响存档或进度，请谨慎使用
- 与真实 Switch 相比，LDN（本地无线联机）尚未实现
- 重新打包不会清空 `yinglong/engine/user`，但代码升级前仍建议备份存档

---

## 致谢与许可

- **Eden**（yuzu 分支）— 模拟器内核，GPL-3.0-or-later
- **yuzu** — 原始项目
- **Ryujinx** — 联网、账号与更新处理逻辑参考
- **Flutter** — 前端框架，BSD-3-Clause
- **SDL3** / **Vulkan** / **OpenSSL** 等第三方组件，遵循各自许可证

本项目同样以 **GPL-3.0-or-later** 发布。
