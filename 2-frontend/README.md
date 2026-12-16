# 应龙前端（Eden / Windows）

自有 Flutter 前端，用来替换 Eden 的 Qt 界面。界面结构沿用蛟龙，引擎换成 Eden，
打包形式和蛟龙一致：**入口程序 + 运行时包 + 便携数据目录**。

## 目录

```
2-frontend/
  app/                 Flutter 工程（Windows 优先）
  host/                eden_host.dll：拉起引擎进程并把窗口嵌进 Flutter
  launcher/            Yinglong.exe 启动器：校验 pak、解包、拉起前端
  tools/               eden_pack.exe 打包工具 + JLPK 格式实现
  build.bat            原生组件（宿主 / 打包工具 / 启动器）
  build-windows.ps1    一键构建（原生 → 前端 → pak → 发行目录）
```

## 构建

```powershell
# 全量（引擎用现成发行目录；-BuildEngine 则从 1-eden 源码构建）
powershell -ExecutionPolicy Bypass -File 2-frontend\build-windows.ps1

# 只改前端时
powershell -ExecutionPolicy Bypass -File 2-frontend\build-windows.ps1 -SkipFlutter

# 调试布局：不打包，直接把运行时展开到 dist\Yinglong\runtime\<版本>\
powershell -ExecutionPolicy Bypass -File 2-frontend\build-windows.ps1 -NoPak
```

产物：

```
2-frontend/dist/Yinglong/
  Yinglong.exe        启动器（读取 pak → 校验 → 解包 → 拉起前端）
  Yinglong.pak        运行时包（前端 + eden_host.dll + eden-cli.exe + 依赖）
  yinglong/engine/    便携引擎数据目录（config/keys/nand/log/cache/icons）
  yinglong/frontend/  游戏库、图标、输入配置
  version.json
```

启动器参数：

```
Yinglong.exe              正常运行
Yinglong.exe --verify     只校验 pak
Yinglong.exe --extract    只解包到 runtime\<版本>\
```

## 运行时包格式（JLPK）

与蛟龙 `tools/jiaolong_pack` 一致，`eden_pack` 可独立使用：

```
eden_pack pack   --input <目录> --output <pak> [--product 应龙] [--version <版本>]
eden_pack list  --input <pak>
eden_pack verify --input <pak>
eden_pack unpack --input <pak> --output <目录>
```

布局：`magic "JLPK0001" | u32 版本 | u64 manifest 长度 | manifest JSON | data | footer`，
footer 为 `"JLPKEND1" | u64 总长 | sha256(整包)`。每个文件单独记录 sha256，启动器
先校验整包再逐文件校验，半包或篡改会直接报错。当前写 `store`（不压缩），
格式已预留 `compression` 字段。

## 当前状态

- [x] Flutter 前端编译通过（`dart analyze` 0 error）
- [x] 宿主嵌入链路：拉起进程 → 找窗口 → `SetParent` 子窗口 → 跟随矩形 → 停止
- [x] 对**真实 eden.exe** 跑通嵌入测试（8/8），窗口几何与生命周期都正确
- [x] 打包链路：pack → verify → 启动器解包 → 运行时目录完整
- [x] 详情页动作全部接上：启动、移除更新、校验文件、打开文件夹、打开存档目录
- [x] 扫描：无 Title ID 的文件按文件名归类、`dlc-*`/`upd-*` 目录识别、更新/DLC 归到本体
- [ ] 引擎：现成的 `eden-cli.exe` 一启动就 0xC0000005 崩溃（`-v`/无参也崩），
      只有 Qt 的 `eden.exe` 能跑。要么等依赖恢复后重编 CLI，要么先用 Qt 二进制兜底
- [ ] 游戏库封面/标题：目前靠文件名与目录名，真正的 NACP 标题与封面仍需要引擎解析
- [ ] 手柄轮询、Vulkan 设备枚举：宿主返回空列表，需要接 SDL3 / 引擎构建
- [ ] 游戏内 applet：子窗口无法被 Flutter 覆盖，需原生小窗口
- [ ] 联机页、Android：都还是空壳/未开始

## 引擎查找顺序

`EdenFfi.enginePath` > `EDEN_ENGINE` 环境变量 > 前端同目录 > `runtime/<最大版本>/`。
启动器会把 `EDEN_ENGINE` 指到解包后的 `eden-cli.exe`。
