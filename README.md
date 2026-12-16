# Pyvis 见微

**把 Python 的执行过程画出来。**

Pyvis 是一款面向 Python 初学者和教学演示的图形化编辑器。你可以编写和运行代码，逐步观察变量如何变化、条件走了哪条分支、函数如何调用和返回。

**v0.1.4 预览版** · [下载安装包](https://github.com/elviass/pyvis/releases/tag/v0.1.4) · [本版更新](docs/releases/v0.1.4.md)

![Pyvis 桌面版界面预览](docs/desktop-preview.png)

## 获取 Pyvis

各平台均内置 Python，运行示例无需另外安装解释器。

| 平台 | 下载 | 安装方式 |
| --- | --- | --- |
| Windows x64 | [MSI 安装包](https://github.com/elviass/pyvis/releases/download/v0.1.4/Pyvis-0.1.4-win-x64.msi) · [便携 ZIP](https://github.com/elviass/pyvis/releases/download/v0.1.4/Pyvis-0.1.4-win-x64-portable.zip) | 运行 MSI，或完整解压 ZIP 后打开 `pyvis_editor.exe`。 |
| macOS 12 及以上 | [DMG](https://github.com/elviass/pyvis/releases/download/v0.1.4/Pyvis-0.1.4-macos.dmg) | 打开磁盘映像，将 Pyvis 拖入「应用程序」。 |
| Android 7.0 及以上 | [APK](https://github.com/elviass/pyvis/releases/download/v0.1.4/Pyvis-0.1.4-android.apk) | 支持 arm64-v8a 和 x86_64。若已安装调试签名版，请先备份文稿，再卸载旧版并安装此 APK。 |

Windows MSI 使用自签测试证书，附件 `windows-test.cer` 是供测试者核对签名的公开证书。macOS 使用 ad-hoc 签名，首次打开时系统可能提示无法验证开发者。

## 第一次使用

1. 启动 Pyvis，在欢迎页点 **打开示例**，打开 `逐行运算.py`。
2. 点工具栏的 **运行**，在下方控制台查看结果 `50`。
3. 选择 **运行 → 演示运行**，点 **下一步** 走到第 4 行。试着预测 `total >= 50` 的结果，再点一次 **下一步**。在代码概览中点 **查看本行节点**，对照源码看程序走了哪条分支。
4. 结束演示，把第 2 行的 `count = 3` 改成 `count = 2`，再演示一次。对比两次运行，看看折扣为什么变了。

| 数量 | 总价 | 满 50 元？ | 折扣 | 控制台输出 |
| --- | --- | --- | --- | --- |
| 3 件 | 20 × 3 = 60 元 | 是，执行第 5 行 | 10 元 | `50` |
| 2 件 | 20 × 2 = 40 元 | 否，执行第 7 行 | 0 元 | `40` |

[查看全部内置示例](examples/)，还有共享列表、对象、递归和多文件调用。

## 主要功能

- **直接运行和逐步演示**。查看控制台输出，按步骤观察实际值、对象引用和调用栈。
- **代码概览和节点图**。查看条件、循环、函数和数据之间的关系，并定位到对应源码。点 **暂停跟随** 可以自由浏览代码概览，点 **定位当前步** 回到执行位置。安卓在节点图页点 **编译节点图** 生成画布，修改代码后会提示重新编译。
- **编辑和项目管理**。支持 Python 补全、运行前检查、查找替换、新建脚本，以及通过顶部项目菜单打开最近项目。
- **保存和打开执行记录**。回看某次运行时的代码和变量变化，无需再次运行程序。

安卓版欢迎页底部的 **触控操作** 提供编辑、运行和节点图手势说明。iOS 目前处于宿主工程阶段。

## 查看日志与诊断

打开 **设置 → 日志与诊断**，查看本次启动后的运行记录。运行中会显示开始时间，结束后会补充结束时间和耗时。**只看异常** 会隐藏正常完成和手动停止的记录。

在 **时间与编码 → 日志时区** 中，可以按城市、时区名称或 UTC 偏移搜索。默认跟随系统。选择后可先预览运行历史，点 **应用** 保存设置，再导出日志。

| 记录项 | 显示示例 |
| --- | --- |
| 开始时间 | `2026-12-17 09:30:15.123 UTC+08:00` |
| 结束时间 | `2026-12-17 09:30:16.456 UTC+08:00` |
| 运行耗时 | `1333 毫秒` |

时间旁的 UTC 偏移按事件发生时的时区规则计算。更换显示时区不会改变耗时。演示运行的耗时包含运行前检查和等待操作的时间。

### 导出诊断日志

点 **导出日志** 生成 ZIP。文件名包含日期、时间和 UTC 偏移。导出范围为最近 7 天内最多 5 次会话，界面筛选不影响导出内容。包内文本文件均使用 UTF-8 编码。

- `summary.txt` 按所选时区显示导出时间和运行记录。可以先在这里找到出错的会话和运行编号。
- `normal.jsonl` 保留原始 UTC 时间戳，末尾的 `Z` 表示 UTC。按同一会话的运行编号查找对应事件。
- `deep.jsonl` 用于排查执行步骤和进程通信。先勾选 **开启深度日志** 并点 **应用**，再重现问题。关闭并应用后，后续导出会省略此文件。
- `manifest.json` 标明文本编码、原始日志时区、摘要时区设置以及导出时的 UTC 偏移。

日志使用文件编号和行号定位执行事件。需要回看源代码、输入输出和变量值时，请用 **保存执行记录**。分享执行记录前请检查其中的私人信息。

## 从源码构建

构建需要 Flutter 和 Python 3.12 及以上，以及相应平台的构建工具。首次构建需要下载依赖和内置运行环境。

推送 `v0.1.4` 这类版本标签会启动 `Publish Pyvis release`。工作流从标签读取版本号，并用该提交的 Git 历史提交数作为统一构建号，临时写入构建机上的 `client/pubspec.yaml`。三个平台都构建成功后，工作流自动生成发布说明，并将安装包上传到 GitHub Releases。请在上一版之后的新提交上打发布标签，让构建号随发布递增。手动从分支运行单平台工作流时使用该分支的 `pubspec.yaml` 版本，安装包可从该次运行的构建产物下载。

**Android**（Android SDK / NDK）

```sh
cd client
flutter pub get
flutter build apk --release --target-platform android-arm64,android-x64
```

产物位于 `client/build/app/outputs/flutter-apk/app-release.apk`。
本地构建默认使用 Android 调试签名。正式分发请运行 GitHub Actions 的 `Android signed APK` 工作流，并从 `Pyvis-Android` 构建产物下载已验证签名的 APK。已有调试签名版本的设备需要先备份文稿，再卸载旧版才能安装正式签名版本。

**macOS**（Xcode）

```sh
./tools/build_macos.sh
```

应用位于 `client/build/macos/Build/Products/Release/Pyvis.app`，磁盘映像位于 `client/build/macos/packages/Pyvis.dmg`。也可以运行 GitHub Actions 的 `macOS DMG` 工作流，从 `Pyvis-macOS` 构建产物下载。测试包使用 ad-hoc 签名，下载后首次打开时可能需要在「系统设置 → 隐私与安全性」确认。开发模式可在仓库根目录运行 [run_desktop.sh](tools/run_desktop.sh)。

**Windows x64**（Visual Studio C++ 桌面构建工具、WiX 6）

构建 MSI 需安装 WiX 6.0.2，并运行 `wix extension add -g WixToolset.UI.wixext/6.0.2`。在仓库根目录用 PowerShell 运行 `./tools/build_windows.ps1`，默认生成 MSI 和便携 ZIP。可用 `-Format MSI` 或 `-Format Portable` 只构建其中一种。两种包均内置 CPython，产物位于 `client/build/windows/packages/`。MSI 安装向导可选择为当前用户或所有用户安装、修改安装目录，以及是否创建桌面快捷方式。两种范围均添加开始菜单入口，为所有用户安装需要管理员权限。重新安装旧版 0.1.1 MSI 时，选择与原安装相同的范围可就地更新。GitHub Actions 的 `Pyvis-Windows-x64` 构建产物也提供两个文件。[Windows 打包脚本](tools/build_windows.ps1)

## 开发资料

Windows 的 Actions 产物 `Pyvis-Windows-x64` 包含自签测试 MSI、公开证书 `windows-test.cer` 和便携 ZIP。测试者确认来源及证书指纹后，可以在 Windows 证书管理器信任该测试证书。便携 ZIP 和公开证书都不包含私钥。

- [Flutter 客户端](client/)包含编辑器、节点画布和平台工程。[Python 内核](runtime/pyvis_runtime/)负责执行记录和代码分析。
- [Flutter 测试](client/test/)和[内核与画布测试](tests/)覆盖基础工作流。测试截图输出到 `client/build/test-artifacts/`。
- [执行与回放协议](docs/architecture.md)、[节点图开发记录](docs/comfy-handoff.md)和[功能验收记录](docs/basic-acceptance.md)记录实现与验证细节。

## 许可证

Pyvis 自有源代码采用 [MIT 许可证](LICENSE)。随项目提供的第三方代码、图标、字体和模型适用各自的许可。相关声明见[界面资源与模型](client/assets/NOTICE.md)、[节点图渲染器](client/assets/graph/vendor/NOTICE.md)和 [Python 组件](runtime/pyvis_runtime/vendor/NOTICE.md)。
