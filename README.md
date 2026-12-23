# Explorer Popup Fix · 资源管理器弹窗修复


Windows 11 上，展开资源管理器地址栏的建议列表后最小化窗口，再还原时，透明的弹窗有时仍会挡住文件列表。这个小工具自动隐藏与该现象吻合的弹窗，保留原窗口和全部标签页。

## 选择版本

| 版本 | 构建入口 | 本次实测 EXE 大小 |
| --- | --- | ---: |
| Rust | 仓库根目录运行 `cargo build --release --locked` | 7 KiB |
| [x64 汇编](asm/README.md) | 在 `asm/` 中运行 `.\build.ps1` | 5 KiB |

两版功能相同，共用托盘单实例标识和当前用户的启动项。切换版本前，请先退出正在运行的版本。查看[构建与性能对比](asm/BENCHMARK.md)或[逐轮数据](asm/measurements.csv)。

## 使用

编译后双击 `target\release\explorer-popup-fix.exe`。不需要管理员权限。通知区域会出现带对勾的窗口图标，鼠标悬停时显示“资源管理器弹窗修复”。如果没看到，展开任务栏的隐藏图标。

- 启动时检查一次可见窗口。再次运行会让现有实例重新检查。
- 之后每次还原资源管理器，工具会等待约 250 毫秒再检查一次。
- 右键点击托盘图标，选择“开机自启”。有勾表示已为当前程序路径登记登录启动，再点一次即可取消。
- 选择“退出弹窗修复”会结束本次运行，保留自启选择。若要彻底停用，请先取消“开机自启”，再退出。

只有切换自启时才会更改当前用户的 `HKCU\Software\Microsoft\Windows\CurrentVersion\Run` 下的 `ExplorerPopupFix` 值。启动项指向正在运行的 EXE。移动文件前请先取消自启，移到新位置后再开启。如果在 Windows 的“启动应用”中另外禁用了该程序，还需要在那里恢复允许启动。

如果文件列表仍被挡住，先把问题窗口放到最前面，选择“检查可见窗口”。也可以点地址栏空白处后按 `Esc`。手动检查时，其他窗口若盖住了检测点，工具会跳过该窗口。

## 判断依据与限制

程序用进程外的 `SetWinEventHook` 监听 `EVENT_SYSTEM_MINIMIZEEND`。平时阻塞在 Windows 消息循环中，没有定时轮询。它只检查 `CabinetWClass` 的同线程、同属主弹窗，跳过正在编辑的输入框。只有当 `Microsoft.UI.Content.PopupWindowSiteBridge` 从文件列表上方跨过列表中线，且列表交叠处确实命中这个弹窗时，才用 `ShowWindowAsync(SW_HIDE)` 隐藏它。没有向其他应用发送键盘输入。

这是对特定 Windows 界面问题的临时处理。判断依据是窗口位置、焦点和鼠标命中结果，无法直接读取 WinUI 内部状态。不同的 Windows 布局或更新可能影响识别。这个工具不处理文件系统卡顿或整个资源管理器无响应。

## 编译和验证

使用 64 位 Windows、Rust MSVC 工具链和 Visual Studio C++ 生成工具。在项目目录用 PowerShell 7 运行下面的命令。

```powershell
cargo test --locked
cargo build --release --locked
```

输出为 `target\release\explorer-popup-fix.exe`。若使用项目根目录的便携副本，先从托盘退出，再用新编译的文件替换根目录的同名文件。

在独立测试窗口打开地址栏建议，保持展开并最小化，然后从任务栏还原。检查原先被遮住的几行是否可选，再按 `F4` 确认建议仍能展开，按 `Esc` 收起。退出工具后可以做相同操作作为对照。
