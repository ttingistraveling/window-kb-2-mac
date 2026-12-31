# window-kb-2-mac

把 Windows 外接键盘用成 Mac 键盘。轻按左 Ctrl 切换中英文，用右侧数字小键盘控制鼠标，主键盘仍可打字。

| 模块 | 功能 | 作用范围 |
| --- | --- | --- |
| [Modifiers](scripts/modifiers.zsh) | 将 Win、Alt 和右 Ctrl 调整为 Mac 底排顺序 | 指定 USB 键盘型号 |
| [Function Keys](scripts/function_keys.py) | 用 F1–F12 控制亮度、音量和其他 Mac 功能 | 指定 USB 键盘型号 |
| [ExternalCtrlTap](ExternalCtrlTap/main.m) | 单独轻按左 Ctrl（≤ 250 毫秒）切换 ABC 和简体拼音，长按和组合键保留 Control | 指定 USB 键盘型号 |
| [NumPilot](NumPilot/main.m) | 八方向移动、加速、点击、拖动和滚动 | 所有发送相同小键盘键码的设备 |

## 小键盘鼠标

授权后默认为鼠标模式。在 **250 毫秒内连续按两次 Num Lock / Clear** 切换模式。单按、长按或两次之间按下其他普通键都不会切换。也可以直接从菜单栏切换。

| Num Lock 双按切换 | / 上滚 | * 下滚 | − 上滚（双按加速 / ⌘ 上一提问） |
| --- | --- | --- | --- |
| 7 ↖ | 8 ↑ | 9 ↗ | + 下滚（双按加速 / ⌘ 下一提问） |
| 4 ← | 5 左键 | 6 → | |
| 1 ↙ | 2 ↓ | 3 ↘ | Enter 双击 |
| 0 左键，按住拖动 | | . 右键 | |

轻按方向键微调，长按加速；250 毫秒内连续双按 `−` 或 `+`（点按或双按后按住）以 4 倍速快速翻页，按住 `⌘` 再按小键盘 `−` / `+` 可在 Antigravity、Codex、Orca 及各类桌面/网页 Agent 对话中自动跳转到上一个或下一个提问处。拖动时按住 0，用方向键移动，再松开 0。Esc 可以停止移动并释放拖动，当前应用也会收到 Esc。主键盘 Backspace 正常退格。请关闭系统自带的「鼠标键」以免冲突。

## 安装和运行

在 macOS 上使用 Xcode Command Line Tools 和 Python 3（用于检查和管理映射）。缺少开发工具时先运行 `xcode-select --install`。

```sh
git clone https://github.com/ttingistraveling/window-kb-2-mac.git
cd window-kb-2-mac
make test
make run
```

只需要小键盘功能时，可单独运行 `make NumPilot && open build/NumPilot.app`。若编译器与默认 SDK 不兼容，请用 `make SDKROOT="/path/to/compatible/MacOSX.sdk" test` 指定已安装的兼容 SDK。

在「系统设置 → 隐私与安全性」中为 ExternalCtrlTap 开启「输入监控」，为 NumPilot 开启「辅助功能」。系统输入源需包含 ABC 和简体拼音。程序使用本地临时签名，重新编译后可能需要重新授权。若出现同名条目，请退出旧版，移除旧授权，再添加当前 build 目录里的应用。避免同时运行多个副本。

**可选登录启动**　运行 `scripts/login.zsh enable` 将两个应用加入下次登录启动。请保留项目所在路径。运行 `scripts/login.zsh disable` 取消后续启动。此功能不自动改键。

## F1–F12 功能键

脚本从 Mac 内置键盘读取整排功能键配置，应用于指定的 USB 键盘。直接按 F 键即可触发。下表是本项目测试机的布局，实际功能随内置键盘和系统设置而定。

| 键位 | 功能 | 键位 | 功能 |
| --- | --- | --- | --- |
| F1 / F2 | 降低 / 提高亮度 | F7 / F8 / F9 | 上一首 / 播放或暂停 / 下一首 |
| F3 / F4 | 调度中心 / 聚焦搜索 | F10 | 静音 |
| F5 / F6 | 听写 / 勿扰模式 | F11 / F12 | 降低 / 提高音量 |

在项目根目录运行以下命令。只有 `apply` 会应用映射，`show` 只读检查。

```sh
python3 -B scripts/function_keys.py show
python3 -B scripts/function_keys.py apply
```

需要在登录和重新连接键盘时自动恢复，可运行 `make function-watch && scripts/function_login.zsh enable`。这项设置从下次登录生效，独立于两个应用的登录项。后台程序仅监听设备连接通知。程序、脚本副本和运行日志位于 `~/Library/Application Support/WindowKBFunctionKeys`。升级副本时先禁用再启用。

要恢复普通 F 键，先运行 `scripts/function_login.zsh disable` 并重新登录以停止后台程序，再运行 `python3 -B scripts/function_keys.py clear`。若从未启用自动恢复，直接执行清除命令即可。

功能键脚本保留其他临时键位。若已有不同的 F 键配置、内置键盘缺少完整配置或匹配的外接键盘数量不等于一，脚本会停止。修饰键的 `apply` 和 `clear` 也会保留独立的功能键映射。使用其他型号时，同步修改 `scripts/function_keys.py` 和 `scripts/function_watch.m` 中的 VendorID、ProductID，再重新构建和安装。

## 外接键盘映射

| 实体键 | 左 Ctrl | Fn | Win | 左 Alt | 空格 | 右 Alt | 右 Ctrl |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 功能 | Control | 原硬件功能 | ⌥ | ⌘ | 空格 | ⌘ | ⌥ |

默认匹配 USB VID `0x1C4F`、PID `0x0063`（十进制 7247 和 99）。其他键盘请先用 `hidutil list` 查找型号，修改 `scripts/modifiers.zsh` 和 `ExternalCtrlTap/main.m` 的 VendorID、ProductID，再重新编译。ExternalCtrlTap 会匹配同型号的多把键盘。修饰键脚本要求只连接一把目标键盘。

### Alt + Tab 无法切换应用时

先运行 `scripts/modifiers.zsh doctor`。它只读取当前 USB 键盘上生效的系统修饰键和临时映射。两层都交换 Alt 和 Win 时，第二次交换会抵消第一次，左 Alt + Tab 最终可能变成 Option + Tab。

| 诊断结果 | 操作 |
| --- | --- |
| 只有一层与项目一致 | 保持现状。再次执行 `apply` 会跳过写入。 |
| 两层都与项目一致 | 运行 `scripts/modifiers.zsh clear` 清除临时层，保留系统设置。 |
| 两层都为空 | 运行 `scripts/modifiers.zsh apply` 应用临时映射。重连或重启后先重新诊断。 |
| 存在不同映射 | 脚本会停止写入。检查系统设置里的修饰键和 `scripts/modifiers.zsh show` 输出，先备份自定义配置。 |
| 设备数量或映射信息无法确认 | 检查连接、设备型号和系统是否支持 `hidutil list --ndjson` 及 `hidutil dump services -f xml`。 |

`show` 只显示临时层（UserKeyMapping）。`doctor` 同时检查系统层（HIDKeyboardModifierMappingPairs）。脚本不修改系统长期设置。仅当临时层中除 F1–F12 以外的映射完整匹配项目配置且系统层无冲突时，`clear` 才会清除临时映射。修改后再运行 `doctor`，用左 Alt + Tab 和右 Alt + Tab 分别验证应用切换。

## 隐私、验证与退出

- ExternalCtrlTap 通过 IOKit 读取匹配的键盘事件。NumPilot 通过系统事件接口识别键码、拦截小键盘操作并发送鼠标事件。两个应用均不保存键入内容，不联网。运行状态写入各自的 `~/Library/Application Support/<应用名>/status`。
- `make test` 检查签名、轻按与组合键、点击次数、滚动方向和修饰键配置。测试不修改键盘设置。实际权限、物理按键和重连行为需在目标 Mac 上验证。
- 通过菜单栏退出 NumPilot，通过「活动监视器」退出 ExternalCtrlTap。卸载前可取消登录启动、移除授权，再删除构建的应用。如使用了修饰键脚本，请按需恢复原映射。
