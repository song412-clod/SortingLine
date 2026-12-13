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
