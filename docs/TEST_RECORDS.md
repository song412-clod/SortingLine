# 测试记录

## M1：领域模型、输入校验与规则引擎

执行日期：2026-12-08。运行环境：本机 HarmonyOS 5.0.5 / API 17 SDK Previewer，Hypium 1.0.21。测试使用手工构造的测量对象，尚未接入设备、数据库和业务页面。

结果：**35 条，35 通过，0 失败，0 错误，0 忽略**。原始结果见 [m1-hypium-result.txt](test-evidence/m1-hypium-result.txt)。模板自带的字符串测试未计入本批业务用例。

| 类别 | 被测接口及 Mock 输入/前置条件 | 预期结果 | 实际结果 |
| --- | --- | --- | --- |
| 正常 | `RuleEngine.evaluate`，有效红色 6000g，默认规则 | 命中红色重货，A 出口 | MATCHED、heavy-red、A，通过 |
| 边界 | 红色 4999/5000/5001g | B/B/A | B/B/A，通过 |
| 正常 | 有效蓝色/其他颜色 | C/待处理区 | C/PENDING，通过 |
| 正常 | 停用优先级 1；或打乱数组顺序 | 停用后取规则 2；数组顺序不影响规则优先级 | 两项通过，输入数组未被排序修改 |
| 正常 | 红色优先于红色重货 | 后续重货进入 B，给出覆盖提示 | B、SHADOWED_RULE，提示不阻止保存，通过 |
| 正常 | 红色与 >5000g，ALL/ANY | 蓝色 6000g 分别不命中/命中 | PENDING/A，通过 |
| 边界 | EQ/NE/GT/GE/LT/LE，重量 5000/5001g | 各比较符严格遵循等值和开闭区间 | 全部通过 |
| 正常 | 空规则集 | 有效读数进入待处理区 | DEFAULT、PENDING，通过 |
| 异常 | 待测/无效读数；颜色 FAULT/重量 STALE | 阻断，不使用默认出口 | BLOCKED、NONE，通过 |
| 异常 | UNKNOWN 颜色；-1/0/小数/20001/NaN/Infinity 克 | 阻断 | 全部 BLOCKED，通过 |
| 异常 | 非法判定时间，测量时间晚于判定时间 | 阻断 | BLOCKED，通过 |
| 异常 | 空条件或超过四条件；重复 ID/优先级；无效名称/版本/出口 | 规则校验失败，求值不能放行 | 校验失败、NONE，通过 |
| 异常 | 颜色使用 GT；重量阈值 NaN | 校验失败 | 失败，通过 |
| 边界 | 红色且蓝色；重量 >5000 且 <5001；≤1 且 ≠1 | ALL 无法满足，阻止保存 | 校验失败，通过 |
| 正常 | 红色或蓝色；不可能重量条件 OR 红色 | ANY 中存在合法分支，允许保存 | 校验通过，通过 |
| 正常 | 决策后修改原规则名称、重量阈值和版本 | 旧决策保持版本/名称/摘要/出口，新测量按新版本 | 旧 A/版本 1，新 B/版本 2，通过 |
| 边界 | `weightFromKilograms`，0.001/20.000kg | 1/20000g | 精确整数，通过 |
| 正常 | 1.005/0.029/5.001kg | 1005/29/5001g，无浮点乘法误差 | 全部通过 |
| 异常 | 空文本、负数、超过三位小数、指数、Infinity、超范围 | 拒绝转换，给出信息 | 全部拒绝，通过 |
| 正常 | 两个 Cargo/SimulationState/Checkpoint 实例 | 不共享可变嵌套对象 | 互不影响，通过 |
| 异常 | 活动故障已确认；或已清除但未确认 | 两种状态均保持阻断 | isBlocking=true，通过 |

执行方式：从工程根目录使用项目记忆中记录的 SDK/Node/JBR 环境，运行 Hvigor：

```text
--mode module -p product=default -p module=entry@default -p buildMode=debug test --no-daemon
```

测试构建及执行退出码 0，耗时 `22 s 471 ms`；已读取结果文件和运行日志中的 `OHOS_REPORT_CODE: 0`，不以构建成功单独推定用例通过。

独立执行应用 `assembleHap`，退出码 0，耗时 `15 s 46 ms`，ArkTS 和未签名 HAP 打包通过。原始构建日志由 Hvigor 保存在 `.hvigor/outputs/build-logs/build.log`；可复用测试报告在 `entry/.test/default/outputs/test/reports/index.html`。上述生成目录不提交 Git。

上述首次测试使用 SDK Previewer；同一批用例随后也在 API 17 模拟器执行，结果见下节。页面仍为工程模板，后续存储、动画和业务 UI 需要分别验证。

## M1 补充：API 17 模拟器验证

执行日期：2026-12-08。设备目标 `127.0.0.1:5555`，架构 `x86_64`，`const.ohos.apiversion` 返回 `17`。系统软件版本字符串为 `emulator 5.0.1.121(SP1DEVC00E120R4P11log)`；该字符串与工程 SDK 包版本不是同一字段，实际 API 兼容性以系统报告的 API 17 和实际安装运行为依据。

### 安装、启动与模板交互

- 未签名应用 HAP 安装返回 `install bundle successfully`。
- 启动 `com.example.sortingline/EntryAbility` 返回 `start ability successfully`，页面树确认加载 `pages/Index`。
- 自动读取 UI 节点 `HelloWorld`：初始为 `Hello World`；点击实际节点区域后变为 `Welcome`。
- 强制停止本应用进程后重新启动，页面重新显示 `Hello World`；日志确认重新执行 onCreate、onWindowStageCreate、onForeground，内容加载成功。
- 结构化结果：[m1-emulator-smoke.json](test-evidence/m1-emulator-smoke.json)。仅验证模板调试链路，不代表业务持久化测试。

### 业务用例在模拟器执行

设备测试入口导入同一套 DomainModels、InputValidator、RuleEngine 测试，不复制测试或替换业务实现。

使用现有工具链，以 `entry@ohosTest` 目标构建 HAP，ArkTS 及打包通过，`BUILD SUCCESSFUL in 16 s 936 ms`。安装测试 HAP 后执行：

```text
hdc -t 127.0.0.1:5555 shell aa test -b com.example.sortingline -m entry_test -s unittest OpenHarmonyTestRunner -w 30
```

实际输出：

```text
Tests run: 35, Failure: 0, Error: 0, Pass: 35, Ignore: 0
OHOS_REPORT_CODE: 0
TestFinished-ResultCode: 0
```

完整原始输出：[m1-emulator-result.txt](test-evidence/m1-emulator-result.txt)。未添加新业务依赖、未升级 SDK、未更改签名。测试生成物保留在已忽略的构建目录；模拟器上的本次临时页面树文件已清理。

## M2：本地存储、事务与重启恢复

执行日期：2026-12-10。环境：HarmonyOS SDK 5.0.5 / API 17，设备为 `127.0.0.1:5555` 的 API 17 模拟器，Hypium 1.0.21。

结果：**累计 70 条测试全部通过，0 失败、0 错误、0 忽略**。其中 M1 回归 35 条、存储数据校验 10 条、真实数据库与 Preferences 23 条、保存/恢复 2 条。原始设备输出见 [m2-emulator-result.txt](test-evidence/m2-emulator-result.txt)。

### 主要测试记录

| 类别 | 被测接口及前置条件 | 预期结果 | 实际结果 |
| --- | --- | --- | --- |
| 正常 | 首次打开空测试数据库，随后关闭重开 | 初始化默认规则/配置一次，历史版本保留 | 通过 |
| 正常 | 保存规则版本 2，修改外部对象，再重新打开 | 新版本独立保存，版本 1 不变，外部修改不污染保存值 | 通过 |
| 异常 | 保存空条件规则或旧版本规则/配置 | 拒绝写入，原有效版本不变 | 通过 |
| 正常 | 配置改为速度 900mm/s、生成间隔 2000ms 后重开 | 保存值完整恢复 | 通过 |
| 正常 | 保存运行现场，货物距离 1234.5mm、决策版本 1、A 出口 | 恢复货物位置/决策，状态暂停、驱动停止 | 通过 |
| 异常 | 故障原因已清除但报警未确认 | 重建 DeviceFault 实例，isBlocking 为 true，恢复为故障态 | 通过 |
| 正常 | 完成货物结果、日志与检查点一起提交，重复提交相同请求 | 首次 true，重试 false；A 数量保持 1 | 通过 |
| 异常 | 数据库触发器在检查点写入时强制失败 | 结果和日志一起回滚，旧检查点保留；撤销故障后重试成功 | 通过 |
| 异常 | 配置与新检查点一起保存，检查点写入失败 | 配置 revision 和速度均回滚，旧现场仍能恢复 | 通过 |
| 边界 | 相同 revision 改写现场/事件；事件序列跳号 | 拒绝冲突请求，不部分写入 | 通过 |
| 异常 | 在途货物消失且没有终结结果，或删除未处理故障 | 拒绝保存，原现场保留 | 通过 |
| 正常 | 已有检查点时更新设备配置 | 独立保存被拒绝；配置与新检查点原子保存成功 | 通过 |
| 正常 | 在途货物使用规则版本 1，随后新建规则版本 2 | 旧决策仍引用版本 1，不被重新解释 | 通过 |
| 异常 | 检查点 JSON 损坏、引用历史规则缺失 | 返回 RECOVERY_REQUIRED，保留原数据 | 通过 |
| 异常 | 数据库 schema 改为未知版本 2 | 拒绝打开，不重建或降低版本 | 通过 |
| 异常 | 已有运行历史但配置和规则缺失 | 拒绝用默认值覆盖历史 | 通过 |
| 正常 | 重开数据库后创建新会话 | 数据库自增会话 ID 不复用 | 通过 |
| 正常 | 多页日志、按货物与时间范围筛选 | 分页无重复，筛选数量正确 | 通过 |
| 正常 | 保存界面偏好并清除 Preferences 缓存后重开 | 已 flush 的偏好恢复 | 通过 |
| 边界/异常 | 非法 JSON 根、缺字段、错误类型/枚举、颜色概率和重量范围异常 | 逐字段拒绝，不通过断言强行恢复 | 通过 |
| 正常 | 恢复 RUNNING 现场或未确认故障现场 | 分别进入 PAUSED/FAULTED，清除旧传感器读数，保留已有决策 | 通过 |

### 独立进程恢复验证

除整套测试外，单独执行 `M2RestartSeed`，保存配置、一个完成结果、一个在途货物、活动故障、规则历史和界面偏好；强制停止应用，再单独执行 `M2RestartVerify`。两个测试分别报告 PID，确认恢复发生在另一个进程中。

- 保存进程：`13629`；恢复进程：`13801`；中间 `aa force-stop` 返回成功。
- 两次均为 1/1 通过，`TestFinished-ResultCode: 0`。
- 恢复后保留 1234.5mm 货物位置、版本 1 的 A 出口决策和故障，当前有效规则已是版本 2；驱动停止，进入 FAULTED。
- 速度 900mm/s、生成间隔 2500ms、界面偏好恢复；历史完成数为 1，重试后仍为 1。
- 测试只操作专用测试数据库和偏好，验证后清理，不删除生产数据库。

证据：[保存输出](test-evidence/m2-restart-seed.txt)、[恢复输出](test-evidence/m2-restart-verify.txt)、[进程记录](test-evidence/m2-restart-process.json)。

### 编译、启动与修复记录

- 设备测试 HAP 的 ArkTS 编译及打包通过，最后一次耗时 `26 s 56 ms`。
- 应用 HAP 的 ArkTS 编译及打包通过，耗时 `28 s 333 ms`；安装、启动成功。真实 EntryAbility 存储初始化日志为 `Storage initialized: EMPTY`，见 [启动日志](test-evidence/m2-app-startup.log)。
- 本次沙箱环境加载 SDK 资源 DLL 报错 126，使用同一安装目录的 SDK 工具链在获准的沙箱外执行成功，没有修改 SDK。
- 首轮设备测试使用 ApplicationContext 导致 Illegal context，改用当前顶层 UIAbility 的 Context 后通过。
- 配置事务内重新查询可能读取不到尚未提交的新配置，改用已经校验、即将写入的配置快照校验同事务检查点；后续配置和检查点一致性、失败回滚用例均通过。
- Hypium 的结束码曾在存在 Error 时仍为 0，所以最终验收同时核对 `Failure: 0`、`Error: 0`、实际通过数量与结束码，不仅检查命令退出码。

M2 实现仓储和恢复服务，应用启动已接入真实存储。运行控制器、后台自动暂停、周期检查点、恢复按钮及业务页面属于 M3/M4，当前仍显示模板页面；本次结果不代表这些后续交互已完成。

## M3：仿真控制器与数据库联调（2026-12-13）

- 环境：DevEco Studio 5.0.13.240，HarmonyOS SDK 5.0.5（API 17）；模拟器 `127.0.0.1:5555`，系统报告 API 17。
- 应用 `entry@default` 和设备测试 `entry@ohosTest` 的 ArkTS/HAP 编译分别通过；工程未配置签名，本机模拟器安装未签名 HAP 成功。
- 模拟器运行设备测试共 **112 项**：通过 112，Failure 0，Error 0，Ignore 0，`TestFinished-ResultCode: 0`。完整输出见 [设备测试结果](test-evidence/m3-emulator-result.txt)。
- 应用安装与启动成功，日志显示 `Controller ready: IDLE`，见 [启动日志](test-evidence/m3-app-startup.log)。界面仍为模板，尚不能通过页面操作仿真。

| 场景 | 实际验证 |
| --- | --- |
| 真实 RDB 分拣 | 红色重货、红色、蓝色及其他颜色分别到达 A/B/C/待处理；核对测量值、规则、出口、完成日志和统计，继续运行后计数不重复 |
| 故障与恢复 | 故障锁定货物位置；重开数据库后保留已识别决策及活动故障，解除并确认后手动继续，货物完成一次 |
| 写入失败 | 测试数据库通过触发器注入写入失败；事务回滚，控制器冻结；移除触发器并重试后保持暂停，再继续完成 |
| 中断识别 | 重启后清除旧传感器读数和未完成采样计时，重新开始完整采样 |
| 分流机构 | 动作过程中故障冻结，解除并确认后重新计时、手动恢复；支路被占时保持等待直到间距足够 |
| 生命周期 | 关闭保存失败时保留可重试控制器；快速重建串行等待前一控制器关闭 |

单独运行 `M3RestartSeed` 后强制停止应用，再运行 `M3RestartVerify`：保存进程 PID 为 **25043**，恢复进程 PID 为 **25383**，两次均为 1/1 通过。恢复后核对故障、在途货物和已有结果，继续完成后 A、B 出口各计数一次。证据见 [保存输出](test-evidence/m3-restart-seed.txt) 和 [恢复输出](test-evidence/m3-restart-verify.txt)。

联调使用独立名称的测试数据库和测试 Preferences，未修改业务数据库；本次未清理模拟器上的 M3 临时测试数据库。业务页面、动画、真机签名及真机运行仍待后续验证。

## M4：运行总览与等距分拣场景（2026-12-13—2026-12-14）

环境保持 DevEco Studio 5.0.13.240、HarmonyOS SDK 5.0.5（API 17）、ArkUI V1 和 Stage 单 entry。设备为 API 17 模拟器 `127.0.0.1:5555`，未新增生产依赖或更换 SDK。

### 编译与设备业务测试

- 应用与设备测试 HAP 的 ArkTS 编译和打包均通过。最终应用构建于 2026-12-13 15:19:43 完成，`BUILD SUCCESSFUL in 12 s 415 ms`；未配置签名，未签名 HAP 在本机模拟器安装与启动成功。构建记录见 [m4-build-verification.json](test-evidence/m4-build-verification.json)。
- 设备测试累计 **114 项全部通过**，Failure 0、Error 0、Ignore 0、`TestFinished-ResultCode: 0`。完整原始输出见 [m4-emulator-result.txt](test-evidence/m4-emulator-result.txt)。
- 在 M3 的 112 项基础上，新增两项真实 RDB 最近完成查询测试，覆盖空列表、倒序和数量限制、重开数据库、取消记录排除、非法限制及损坏记录拒绝；控制器集成测试增加 `loadOverview()` 的最近记录和累计统计断言。
- 上述设备测试之后仅调整总览 UI 的时长、规则摘要、notice 及 Canvas 可见性；最终应用已重新编译，并于 2026-12-14 补验实际 UI，未将编译成功替代业务验证。

### 模拟器实际交互

下表来自真实点击、页面树和截图；结构化结果见 [m4-ui-verification.json](test-evidence/m4-ui-verification.json)。

| 场景 | 实际结果 |
| --- | --- |
| 红色重货上料与识别 | 添加红色 6kg 后在途数为 1，场景出现货物；识别详情显示编号、红色、6kg、红色重货、计划 A，实际出口仍为尚未到达 |
| 在途现场重启恢复 | `session-1-3` 在识别后强制停止并重启，保留同一货物及决策，状态为暂停；手动继续后完成，A 累计由 2 增至 3 |
| 后台暂停 | 进入 Home 后返回应用，显示已暂停和“应用进入后台，等待手动继续”，没有自动恢复运行 |
| Canvas 可见性 | 场景滚出屏幕后再滚回，能绘制最新现场；位置继续来自控制器快照 |
| 规则摘要 | 显示版本 1、三条规则的优先级/名称/实际条件/A、B、C 出口，以及未命中进入待处理区 |
| 时长与暂停 | 暂停期间时长保持 00:04:43；继续运行后增加，UI 明确标注仿真运行时长 |
| 双货物点击 | 蓝色 `session-1-4` 已识别并计划去 C；添加红色 `session-1-5` 后在途数 2，点击入口红色货物，详情切换为该编号、等待输送、待识别和待判断 |
| 调速与完成 | 页面输入并设置 900mm/s，当前速度与操作提示同步；继续运行约 10 秒后两件完成，在途数 0，A 累计由 3 增至 4，C 由 0 增至 1 |
| 停止与提示 | 完成后点击停止，显示已停止、启动按钮和“用户停止，保留现场”；旧启动提示被替换 |
| 最近记录 | 累计与最近完成记录读取真实数据库，展示货物编号、测量颜色/重量、命中规则和实际出口 |

真实截图：[运行总览与双货物](test-evidence/m4-overview.png)、[规则摘要](test-evidence/m4-rules.png)、[累计与最近完成](test-evidence/m4-statistics.png)。

UI 验证产生的完成演示记录保留在模拟器业务数据库，共 5 条（A=4、C=1）。结束时已通过同一表单将速度恢复为 600mm/s，状态已停止、0 件在途。未清空业务数据库；真实 RDB 自动测试继续使用专用测试数据库。

## M5：设备、规则与仿真设置

执行日期：2026-12-15。工程仍使用 HarmonyOS SDK 5.0.5 / API 17、ArkTS 与 Stage 单 entry；未更改 SDK、模型或依赖。

实现范围：`DevicesPage` 编辑最小货物间距和分流动作时间、开关传感器、注入/解除传送带堵塞、颜色传感器及分流机构故障并确认报警；`RulesPage` 编辑规则名称、启用状态、优先级、ALL/ANY、多条件和出口，校验后保存新版本；`SimulationSettingsPage` 设置手动/自动上料、自动生成、速度、间隔和最大在途数量。Controller 以 `SET_CONFIGURATION` 校验并原子保存设备/仿真配置与检查点。

| 验证项 | 实际结果 |
| --- | --- |
| 应用 HAP ArkTS 编译及打包 | 通过，API 17 当前工程配置，未签名 HAP |
| 本地 Hypium 业务测试 | 82/82 通过，0 失败、0 错误、0 忽略；报告见 `entry/.test/default/intermediates/test/coverage_data/test_result.txt` |
| 新增配置控制器测试 | 覆盖运行中拒绝修改、参数越界、最大在途数小于现有货物数拒绝、有效配置与检查点 revision 同步保存，通过 |
| 既有故障、联锁和规则版本测试 | 多故障解除/确认后手动继续、传感器禁用启动联锁、规则更新不改写已有货物决策均在上述 82 条测试中通过 |
| 设备测试 HAP ArkTS 编译及打包 | 通过；测试模块本身尚未在设备运行 |
| API 17 模拟器设备测试 | 115/115 通过，Failure 0、Error 0、Ignore 0，`TestFinished-ResultCode: 0`；完整输出见 [m5-emulator-result.txt](test-evidence/m5-emulator-result.txt) |
| 规则版本与重启恢复 | 新规则集保存为版本 2；强制停止并重启应用后，页面仍显示版本 2。总览恢复为暂停、0 件在途、600 mm/s |
| 仿真与设备配置恢复 | 重启后仿真页显示 600 mm/s，设备页显示最小间距 200 mm、分流动作 300 ms；设备页显示无活动故障 |
| 故障页面闭环 | 模拟器 UI 实际操作传送带堵塞、颜色传感器和分流机构故障，逐项注入、解除原因并确认报警；页面最终显示无活动故障 |

M5 的应用 HAP、设备测试 HAP 和本地 Hypium 均通过；设备测试使用独立测试数据。UI 表单保存、故障页面闭环和规则版本/设备配置的进程重启恢复已在 API 17 模拟器实际验证；没有清理或修改模拟器业务数据库。模拟器业务现场保持暂停，速度 600 mm/s，最小间距 200 mm，0 件在途，无活动故障。

### 修复与剩余验证

- 模拟器曾发现带普通值参数的 `@Builder` 导致在途数/统计不随快照刷新，相关动态内容已改用页面直接绑定，并实际复测在途数和累计更新。
- Canvas 自定义组件显式设置高度；字体使用当前 API 17 的 `UIContext.vp2px` 换算，实际截图可读。
- 长时间 `uitest` 抓取或滚动曾触发控制器既有的 250ms 卡顿保护；已对普通显示快照约 40ms 节流，Canvas 不可见时停绘。短时连续运行已观察为运行中，尚未测量满载帧率，不能据此声称 32 件货物达到 30fps。
- 横竖屏切换、宽屏多列布局、真机签名与运行仍待后续阶段。模拟器故障页面流程已验证；32 件满载帧率尚未测量。

## M6：统计与日志（2026-12-15）

实现范围：新增 `StatisticsPage` 并接入五项底部导航。页面读取真实 RDB 数据，展示 A/B/C、待处理、失败、取消、在途、累计工艺运行时间、分拣成功率和吞吐；近 7 天按本地日历日聚合终结结果。日志支持时间范围、事件类型、级别和货物编号筛选，默认按最新时间倒序，并可用游标加载更早记录。页面只在进入、用户刷新或业务事件提交后查询，离开时释放 Controller 订阅。

| 验证项 | 实际结果 |
| --- | --- |
| 应用 HAP ArkTS 编译及打包 | HarmonyOS SDK 5.0.5 / API 17 编译通过，未签名 HAP；安装并在 API 17 模拟器启动成功 |
| 本地 Hypium | 82/82 通过，Failure 0、Error 0、Ignore 0 |
| 设备测试 HAP | ArkTS 编译及打包通过 |
| API 17 模拟器设备测试 | 116/116 通过，Failure 0、Error 0、Ignore 0，`TestFinished-ResultCode: 0`；原始输出见 [m6-emulator-result.txt](test-evidence/m6-emulator-result.txt) |
| 新增 RDB 测试 | 验证按设备本地日历日生成七个时间桶及当日结果计数；日志分页验证最新优先、连续游标不重复/不遗漏 |
| 累计指标和七日图 | 模拟器读取现有业务记录，显示 A=4、B=0、C=1、待处理=0、完成=5、失败=0、取消=0、在途=0；图表显示 2026-12-11 为 3 件、2026-12-12 为 2 件 |
| 日志 UI 筛选 | 选择“分拣完成”后列表为 5 条；选择“今天”后列表为 13 条；最新事件排在前面 |

模拟器业务数据库仅执行读取，没有清空或新增货物。截图见 [M6 统计与日志页面](test-evidence/m6-statistics.png)。日志级别与货物编号筛选已接入 UI 和仓储查询；本轮 UI 手动验证覆盖时间和事件类型筛选，数据库设备测试覆盖字段筛选及分页。

## M7：全流程回归与压力验证（核心验收完成，设备限制项待补，2026-12-15）

工程仍使用 DevEco Studio 5.0.13.240、HarmonyOS SDK 5.0.5（API 17）、ArkTS 和 Stage 单 entry。M7 本轮没有更改 SDK、工程模型或生产依赖。

| 验证项 | 实际结果 |
| --- | --- |
| 应用 HAP ArkTS 编译及打包 | 通过，未签名 HAP；日志提示当前工程没有配置 signingConfigs |
| 本地 Hypium | 83/83 通过，Failure 0、Error 0、Ignore 0 |
| API 17 模拟器设备测试 | 117/117 通过，Failure 0、Error 0、Ignore 0，`TestFinished-ResultCode: 0`；完整输出见 [M7 模拟器回归结果](test-evidence/m7-emulator-result.txt) |
| 最大在途数量业务压力 | 新增 `max_capacity_32_cargo_stress_completes_without_loss_or_duplicates`；32 件货物经 400 步内完成，结果数量及唯一编号均为 32；API 17 模拟器测试报告该用例耗时 85ms |
| 竖屏运行总览 | 通过模拟器屏幕截图确认页面可见、内容可滚动、底部五项导航保持显示；截图见 [M7 竖屏运行总览](test-evidence/m7-overview.png) |
| 五页面竖屏操作检查 | 通过电脑控制在 API 17 模拟器逐页打开运行总览、设备管理、分拣规则、统计与日志、仿真设置；底部导航可用，统计页可滚动到日志区并执行默认筛选；未触发会改写设备/规则/货物数据的控制 |
| 横屏/宽屏布局 | 用户确认项目按竖屏交付，横屏/宽屏不纳入验收。旋转检查曾显示竖屏内容侧转，之后已恢复竖屏；未做横屏布局修复 |
| 32 件货物 UI 渲染帧率 | 未测量。85ms 是 `SimulationEngine.step` 业务压力用例的测试耗时，不代表 Canvas 帧率或 UI 响应时延。DevEco Profiler 设备选择器显示没有 OpenHarmony/HarmonyOS 设备；设备侧 RenderService 只报告屏幕活动刷新率 60Hz，没有应用窗口帧率采样，因此不以刷新率代替应用 FPS |
| 真机签名与运行 | 未验证；`hdc list targets -v` 仅发现 `127.0.0.1:5555` 模拟器，当前工程没有 `signingConfigs` |

本轮先前执行的 116 项回归和 M7 新增用例被 Hvigor 增量构建缓存分开；执行 `clean` 并重新构建测试 HAP 后，再在模拟器验证完整 117 项，最终结果以 117/117 报告为准。清理仅删除可再生构建产物，没有触碰模拟器业务数据库。

五页竖屏检查已完成，横屏/宽屏按用户决定排除。报告文字与已有截图索引已整理至 [个人报告素材](REPORT_MATERIALS.md)。M7 仍有两项未完成的设备级验证：使用可被 Profiler 识别的设备测量 32 件货物 UI 帧率，以及在配置签名后进行真机安装运行；本机当前只有 API 17 模拟器，故不能把这两项记为通过。

## 最终修复：规则试算、偏好接入与文档对齐（2026-12-15）

工程继续使用 DevEco Studio 5.0.13.240、HarmonyOS SDK 5.0.5（API 17）、ArkUI V1、Stage 单 entry 和零新增生产依赖。未修改工程模型或签名配置。

### 实现与回归覆盖

- `RulesPage` 的规则草稿按已保存优先级排序；上移/下移交换数组位置并将优先级重排为 1..N。删除也重排剩余规则。重量输入为空或仅空格时不解析成 0。
- 规则试算允许选择红、蓝、黄、其他颜色并输入 kg 重量；输入使用 API 17 的 `InputType.NUMBER_DECIMAL`，由 `InputValidator.weightFromKilograms` 验证。计算使用页面当前未保存草稿直接调用纯逻辑 `RuleEngine.evaluate`，显示状态、命中规则、条件摘要或原因以及预计出口，不写数据库、不计产量。
- 新增/扩展的 `RuleDraftOperations` 测试覆盖空白和合法/非法重量、上移、下移、旧数组乱序恢复、移动后删除的优先级连续性、无效边界，以及命中/默认/阻断试算。最终本地 Hypium **91/91 通过，Failure 0、Error 0、Ignore 0**；完整输出见 `entry/.test/default/intermediates/test/coverage_data/test_result.txt`。
- API 17 SDK 声明确认十进制键盘类型为 `InputType.NUMBER_DECIMAL`（SDK ETS 声明 `since 11`）；最终 ArkTS 编译接受该 API。
- `AppRuntime` 复用 EntryAbility 的 `UIAbilityContext` 并共享 PreferencesStore；设置页 Toggle 保存 `showCargoLabels`，总览订阅后将偏好传给 `ConveyorScene`。场景开关只显示或隐藏工位/出口标签文字，不重复绘制或移除工位图形。PreferencesStore 设备测试覆盖 flush 后移除缓存再打开恢复；本轮模拟器 UI 复测确认标签即时联动，强制停止并重启后偏好仍恢复。最终结束时恢复了原偏好值“显示”。
- 桌面应用名称与 Ability 标签为“智能分拣线”。已统一优化设备管理、分拣规则、仿真设置、统计日志四个页面全部 `TextInput` 的亮色字体与深色底色对比度，并在 API 17 模拟器重新安装后刷新四张最终 UI 截图；同时清理了开发过程临时文档。README、需求说明、技术方案与本记录已对齐竖屏边界、试算能力及最新验证数量（应用 HAP 构建通过、本地 Hypium 91/91 通过）。

### 最终源码构建结果与限制

| 验证项 | 实际结果 |
| --- | --- |
| `entry@default` 应用 HAP | ArkTS 编译、HAP 打包成功；SDK 5.0.5 / API 17；产物未签名 |
| 本地 Hypium | **91/91 通过**，Failure 0、Error 0、Ignore 0 |
| `entry@ohosTest` 设备测试 HAP | ArkTS 编译、HAP 打包成功，包含更新的规则编辑测试 |
| 最终设备测试执行 | API 17 模拟器 `127.0.0.1:5555` 上 125/125 通过，Failure 0、Error 0、Ignore 0，`TestFinished-ResultCode: 0`；完整结果见 [m8-final-device-test.txt](test-evidence/m8-final-device-test.txt) |
| 规则优先级 UI | 实际点击上移和下移后，卡片顺序同步交换，显示优先级连续为 1..N；再将草稿恢复原顺序，没有因移动主动保存规则 |
| 规则试算 UI | 红色 6kg 命中“红色重货”并预计 A 出口；蓝色 6kg 命中“蓝色货物”并预计 C 出口；黄色和其他 6kg 显示默认待处理、无命中规则并预计待处理区。过程未上料；复测中统计读数为 A=5、B=0、C=2、待处理=2、完成=7、在途=0 |
| Preferences UI 与进程重启 | 原值为显示；切换关闭后总览标签即时隐藏，强制停止并重启后仍关闭。切回原值显示后再次强停重启仍为开启；运行总览保持暂停、0 件在途 |
| 统计与日志页面 | 读取统计和近 7 天图表正常；日志筛选区域及现有事件列表可见。复测前后观察到累计数保持 7 件完成、2 件待处理、0 件在途 |
| 模拟器业务数据边界 | 未清空数据库，未注入故障、未上料；试算自身没有增加产量。UI 自动操作期间误触“保存新版本”两次，规则版本由 2 增至 4；当前页面显示的规则名称、条件、出口和顺序与原配置一致，业务产量未变。该额外版本历史无法通过应用界面删除，后续不应为清理而再写入规则版本 |

最终设备测试 HAP 已在 API 17 模拟器安装并运行，完整设备回归 125/125 通过。设备测试原始日志与单独存储回归日志分别见 [最终设备测试](test-evidence/m8-final-device-test.txt) 和 [存储测试](test-evidence/m8-storage-device-test.txt)。最终 UI 截图见 README 和报告素材。模拟器业务数据库未清空；最终现场保持暂停、0 件在途、无活动故障，界面偏好恢复到原值“显示”。误触产生的规则版本 3、4 已在上表如实记录，当前规则内容与次序仍显示为原配置。M7 的 UI FPS 与真机签名/运行限制仍未验证。
