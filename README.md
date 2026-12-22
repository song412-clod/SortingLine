# 智能分拣线控制与仿真系统

HarmonyOS 期末个人项目，使用 ArkTS、ArkUI V1 与 HarmonyOS SDK 5.0.5（API 17），采用 Stage 单 entry 工程。项目面向手机竖屏，模拟货物检测、按规则分流、设备故障处理、运行统计和本地恢复。传感器数据为可控 Mock，规则判断、仿真状态转换、故障联锁及持久化由应用实际执行。

## 功能

- 运行总览：手动/自动上料、启动/暂停/继续/停止、调速；点击在途货物查看测量颜色、重量、规则决策、计划出口和实际出口。
- 2D 等距输送场景：Canvas 只读控制器现场快照，位置由路线和距离计算，不使用独立动画业务时钟。
- 设备管理：编辑设备参数、启停传感器，模拟输送带堵塞、颜色传感器和分流机构故障，并执行解除、报警确认和手动恢复。
- 分拣规则：配置优先级、颜色/重量条件、ALL/ANY、启停和出口；试算当前未保存草稿，不调用控制器、不写库、不计产量。
- 仿真设置：选择手动或自动上料，设置速度、上料间隔、最大在途数，以及场景工位/出口标签显示偏好。
- 统计与日志：展示持久化结果和近七日数据，按时间、事件、级别和货物编号查询日志。
- 本地恢复：RDB 保存规则版本、配置、检查点、结果、故障和日志；Preferences 保存界面偏好。重启后保持暂停或故障，不自动运行。

## 页面截图

![运行总览（API 17 模拟器竖屏）](docs/test-evidence/m7-overview.png)

![运行总览与分拣场景](docs/test-evidence/m4-overview.png)

![分拣规则摘要](docs/test-evidence/m4-rules.png)

![累计分拣记录](docs/test-evidence/m4-statistics.png)

![统计与日志](docs/test-evidence/m6-statistics.png)

![设备管理与故障模拟（API 17 模拟器）](docs/test-evidence/final-devices-faults.png)

![分拣规则与规则试算（红色 6kg 命中 A 出口）](docs/test-evidence/final-rules-trial.png)

![仿真设置与界面显示偏好](docs/test-evidence/final-simulation-settings.png)

![统计与日志筛选区](docs/test-evidence/final-statistics-log-filter.png)

## 真实应用操作录屏

[![播放智能分拣线操作演示（MP4，约 3 分 52 秒）](docs/test-evidence/m7-overview.png)](docs/demo/sortingline-demo.mp4)

视频在 API 17 模拟器上实际录制，配有中文青年男声讲解和操作字幕，展示规则草稿试算和优先级变化、真实货物移动及出口统计、三类设备故障处理、日志筛选，以及应用强制停止后的本地状态和界面偏好恢复。

## 开发环境

- DevEco Studio 5.0.13.240。
- HarmonyOS SDK 5.0.5（API 17，SDK 包 5.0.5.165）。
- Stage 单 `entry` HAP；ArkTS + ArkUI V1；生产依赖为零。
- 测试依赖：Hypium 1.0.21、Hamock 1.0.0。
- 已在 API 17 模拟器构建、安装并验证运行；真机安装尚未验证。真机运行需要在 DevEco Studio 配置自动签名并连接匹配设备。

## 构建、测试和运行

在 Windows PowerShell 的工程根目录执行。以下命令使用工程当前安装的 DevEco 工具链和 API 17 SDK，不修改 SDK 或工程模型：

```powershell
$env:DEVECO_SDK_HOME = 'D:\DevEco Studio\DevEco Studio\sdk'
$env:JAVA_HOME = 'D:\DevEco Studio\DevEco Studio\jbr'
$env:PATH = 'D:\DevEco Studio\DevEco Studio\tools\node;D:\DevEco Studio\DevEco Studio\tools\ohpm\bin;' + $env:PATH
$hvigor = 'D:\DevEco Studio\DevEco Studio\tools\hvigor\bin\hvigorw.js'
$node = 'D:\DevEco Studio\DevEco Studio\tools\node\node.exe'

# 编译并打包应用 HAP（默认未签名）
& $node $hvigor --mode module -p product=default -p module=entry@default -p buildMode=debug -p enableSignTask=false assembleHap --no-daemon

# SDK Previewer 本地 Hypium 测试
& $node $hvigor --mode module -p product=default -p module=entry@default -p buildMode=debug test --no-daemon

# 编译设备测试 HAP
& $node $hvigor --mode module -p product=default -p module=entry@ohosTest -p buildMode=debug -p enableSignTask=false assembleHap --no-daemon
```

应用 HAP 位于 `entry/build/default/outputs/default/entry-default-unsigned.hap`；设备测试 HAP 位于 `entry/build/default/outputs/ohosTest/entry-ohosTest-unsigned.hap`。模拟器已启动时，可查询 HDC 设备并安装、启动应用：

```powershell
$hdc = 'D:\DevEco Studio\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe'
& $hdc list targets
& $hdc -t 127.0.0.1:5555 install entry/build/default/outputs/default/entry-default-unsigned.hap
& $hdc -t 127.0.0.1:5555 shell aa start -a EntryAbility -b com.example.sortingline
```

运行设备的 HDC 标识可能改变，应将示例中的 `127.0.0.1:5555` 替换为 `hdc list targets` 的实际结果。测试 HAP 安装后运行设备测试：

```powershell
& $hdc -t 127.0.0.1:5555 install entry/build/default/outputs/ohosTest/entry-ohosTest-unsigned.hap
& $hdc -t 127.0.0.1:5555 shell aa test -b com.example.sortingline -m entry_test -s unittest OpenHarmonyTestRunner -w 120
```

纯逻辑结果可在 `entry/.test/default/intermediates/test/coverage_data/test_result.txt` 查看。设备存储、界面交互和跨进程恢复应使用 API 17 模拟器或设备核验。DevEco Studio 中也可打开工程根目录，选 API 17 模拟器，运行 `entry`。

## 已有验证

- 最新源码：`entry@default` 应用 HAP 与 `entry@ohosTest` 设备测试 HAP 均在 HarmonyOS SDK 5.0.5（API 17）配置下编译、打包通过；本地 Hypium 91/91，Failure/Error/Ignore 均为 0。测试结果位于 `entry/.test/default/intermediates/test/coverage_data/test_result.txt`。
- 最终修复后的设备测试 HAP 已在 API 17 模拟器运行，**125/125 通过**，Failure/Error/Ignore 均为 0，结束码为 0；完整输出见 [最终设备测试记录](docs/test-evidence/m8-final-device-test.txt)。独立存储回归为 26/26，见 [存储测试记录](docs/test-evidence/m8-storage-device-test.txt)。
- 模拟器已实测规则上移/下移及优先级连续排列；规则试算中红色 6kg 命中“红色重货”并预计 A 出口，蓝色命中 C，黄色与其他颜色走默认待处理。试算未上料，统计读数保持 7 件完成、2 件待处理、0 件在途。
- `showCargoLabels` 从开启切为关闭后，总览场景文字标签即时隐藏；强制停止并重启后偏好保持，恢复为原来的开启状态后再重启也正确恢复。应用复测结束时仍为暂停、0 件在途、无活动故障。
- M7 基线的 32 件货物业务引擎用例全部完成且 ID 唯一；该结果不是最终修复后的设备 UI 或 Canvas 帧率测试。
- 五个竖屏页面均已打开检查；横屏/平板多栏布局不属于当前交付范围。
- 上述 85ms 是引擎测试用例时长，不是 Canvas FPS。当前没有应用窗口帧率采样；真机签名与运行也未验证。
- 模拟器 UI 自动检查曾误触规则保存按钮两次，导致本机业务数据库规则版本号由 2 增至 4；现存规则内容、条件、出口和顺序与原配置一致。该情况及其对业务数据的影响已在 [测试记录](docs/TEST_RECORDS.md) 中说明。
- 本次最终修复、测试时间与设备验证边界见 `docs/TEST_RECORDS.md` 最新记录。

## 项目文档

- [需求说明书](docs/REQUIREMENTS.md)
- [技术方案与实际架构](docs/TECHNICAL_DESIGN.md)
- [测试记录与证据](docs/TEST_RECORDS.md)
- [个人报告素材](docs/REPORT_MATERIALS.md)

主要源码位于 `entry/src/main/ets/` 下的 `pages/`、`components/`、`models/`、`services/`、`storage/` 与 `common/`；纯逻辑测试位于 `entry/src/test/`，设备集成测试位于 `entry/src/ohosTest/ets/test/`。
