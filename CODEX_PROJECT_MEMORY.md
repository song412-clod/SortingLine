# SortingLine 项目记忆

## 项目与边界

- 项目：智能分拣线控制与仿真系统，个人独立完成的 HarmonyOS 期末大作业。
- 根目录：`D:\HarmonyOS_Projects\SortingLine`。
- ArkTS + ArkUI，Stage 模型，单 `entry` HAP；包名 `com.example.sortingline`。
- 固定 HarmonyOS SDK `5.0.5(17)`，target 与 compatible 相同，SDK 包版本 `5.0.5.165`。保留工程模型和依赖，不擅自升级。
- 五页面：运行总览、设备管理、分拣规则、统计与日志、仿真设置。
- 第一阶段方案：`docs/TECHNICAL_DESIGN.md`，用户已确认；M1—M4 已实现并完成各阶段记录的验证，M4 的横竖屏、真机与满载性能留待后续回归。需求说明书见 `docs/REQUIREMENTS.md`。

## 已确定的业务方案

- 设备/测量使用 Mock，分拣判断、运动、联锁与持久化实际执行；2D 等距 Canvas 场景由唯一业务状态驱动。
- 每件货物显示编号、识别颜色、重量、命中规则、计划出口与实际出口；颜色/重量源属性和测量值分离。
- 颜色/重量规则支持 ALL/ANY、多条件、数字小者优先；识别成功时锁定规则集版本与决策；默认去向为待处理区。
- 示例规则：红色且 >5000g → A；红色 → B；蓝色 → C；其余 → 待处理。
- 模拟堵塞、颜色传感器故障、分流机构故障；故障解除、报警确认、用户继续分开，多故障全部解除才可恢复。
- 首版沿用 ArkUI V1 状态管理；一个应用级 Controller 串行协调，纯规则/仿真逻辑与 UI、存储分离。
- 设计选用 ArkData RDB 保存规则、配置、结果、日志、故障与检查点，Preferences 仅保存界面偏好。
- 结果/事件/检查点同事务、唯一键避免重复计数；后台暂停，重启恢复为暂停或故障，不自动运行。

## 本机工具链与有效命令

- DevEco Studio `5.0.13.240`：`D:\DevEco Studio\DevEco Studio`。
- 内置 Node `18.20.1`；Hvigor 与 OHOS Plugin `5.17.6`；工程 modelVersion `5.0.5`。
- 测试依赖已安装：`@ohos/hypium 1.0.21`、`@ohos/hamock 1.0.0`；生产依赖为空。
- 页面入口：`entry/src/main/ets/entryability/EntryAbility.ets` 加载 `pages/Index`；路由表 `entry/src/main/resources/base/profile/main_pages.json`。
- 在根目录运行以下命令已成功生成未签名 HAP（2026-12-08，基线模板编译约 34 秒）。命令中的变量仅影响当前进程：

```powershell
$env:DEVECO_SDK_HOME = 'D:\DevEco Studio\DevEco Studio\sdk'
$env:JAVA_HOME = 'D:\DevEco Studio\DevEco Studio\jbr'
$env:PATH = 'D:\DevEco Studio\DevEco Studio\tools\node;D:\DevEco Studio\DevEco Studio\tools\ohpm\bin;' + $env:PATH
& 'D:\DevEco Studio\DevEco Studio\tools\node\node.exe' 'D:\DevEco Studio\DevEco Studio\tools\hvigor\bin\hvigorw.js' --mode module -p product=default -p module=entry@default -p buildMode=debug -p enableSignTask=false assembleHap --no-daemon
```

- 构建产物：`entry/build/default/outputs/default/entry-default-unsigned.hap`；构建日志在 `.hvigor/outputs/build-logs/build.log`。
- 检查设备：`& 'D:\DevEco Studio\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe' list targets`。
- 本地纯逻辑测试可使用相同工具链和参数，将 `assembleHap` 换成 `test`，由 SDK Previewer 执行 Hypium，不需要已连接模拟器。实际结果在 `entry/.test/default/intermediates/test/coverage_data/test_result.txt`；需核对结果而非仅看构建成功。原模板的 1 条示例已实际通过，此结果不代表业务测试。
- API 17 模拟器调试链路已验证：本次目标为 `127.0.0.1:5555`，`x86_64`，系统版本字符串 `emulator 5.0.1.121(SP1DEVC00E120R4P11log)`。系统报告 API 为 17；连接标识可能随重启改变，每次使用前重新查询。
- 本模拟器可直接安装未签名 HAP，无需改工程签名配置。应用安装：`hdc -t <设备> install <entry-default-unsigned.hap>`；启动：`hdc -t <设备> shell aa start -a EntryAbility -b com.example.sortingline`。
- 设备测试复用 `entry/src/test` 逻辑测试并包含设备数据库测试，入口为 `entry/src/ohosTest/ets/test/List.test.ets`。同工具链构建 `-p module=entry@ohosTest ... assembleHap`，安装 `entry/build/default/outputs/ohosTest/entry-ohosTest-unsigned.hap`，执行 `hdc -t <设备> shell aa test -b com.example.sortingline -m entry_test -s unittest OpenHarmonyTestRunner -w 120`；Runner 由 Hvigor 生成，不修改生成文件。

## Git、验证与下一步

- 用户已明确授权：立即推送现有提交；后续每个开发模块编译及必要测试通过后自动 `git add`、`git commit`、`git push`，清晰说明修改和验证结果。推送至当前项目的 origin；合并、强推、发布另按用户明确指令执行。
- 已建立本地 Git 仓库，分支 `main`，远端 `origin` 为 `https://github.com/song412-clod/Sortingline.git`。用户明确指定提交姓名“宋毅”及其 GitHub 已验证 QQ 邮箱，身份仅配置当前仓库，读取方式为 `git config --local user.name/user.email`。
- 工程签名配置仍为空；API 17 模拟器已实际验证未签名 HAP 安装、EntryAbility 启动、模板点击反馈和进程重启。此结论不代表真机签名已配置。
- M1 已实现 models、InputValidator、RuleEngine 与默认规则；35 条 Hypium 业务测试在 API 17 SDK Previewer 实际全部通过，应用 ArkTS/HAP 编译通过。证据见 `docs/TEST_RECORDS.md`、`docs/test-evidence/m1-hypium-result.txt`。
- M1 的同一批 35 条测试已在 API 17 模拟器实际全部通过（35/35，失败/错误/忽略均 0，TestFinished-ResultCode 0）。证据见 `docs/test-evidence/m1-emulator-result.txt`，模板交互检查见 `m1-emulator-smoke.json`；这些历史结果只覆盖 M1。
- M2 已实现 `storage/`、`StorageService`、配置模型；M3 已接入应用级运行控制器；M4 已用运行总览替换模板并接入动态场景和真实操作。
- M2 累计 70 条测试在 API 17 模拟器全部通过（35 条 M1 + 10 条 codec + 23 条数据库 + 2 条恢复）；另外分两次进程执行 Seed/Verify，中间 force-stop，确认不同 PID 下恢复、旧规则决策、故障、位置、配置、偏好和计数正确。证据在 `docs/test-evidence/m2-*`。
- API 17 沙箱编译曾报 SDK 资源 DLL 加载失败（126），同一现有工具链在获准的沙箱外编译通过；不因此修改 SDK。数据库测试应取 `(await abilityDelegator.getCurrentTopAbility()).context`，getAppContext 在本机 RDB 返回 Illegal context。
- 规则采用 1—4 个扁平 ALL/ANY 条件，上限 50 条；有效优先级为 1—N 唯一排列。空规则集合法；未知/异常读数 BLOCKED，出口 NONE；无命中才 DEFAULT/PENDING。
- 条件校验用阈值及相邻整数克覆盖比较结果，检查规则是否可满足及被单条高优先级规则完全覆盖；覆盖只警告。规则决策为独立标量快照，规则编辑不影响已产生的决策。
- 工程基线 Commit：`60ca54a`，M1 Commit：`b1c6adf`。模块通过后按授权本地提交并推送 GitHub。
- 临时内容放根目录 `codex-work/`，完成后清理无用内容；不要提交构建缓存、依赖、IDE 个人配置或本地签名材料。

## M2 存储约定与接续入口

- M3 已实现 Controller、固定步进仿真、工位流程、设备联锁与故障状态机，并调用 M2 仓储接口；M4 已接入总览与 Canvas；M5/M6 设备、规则、设置、统计和日志页面已完成并在 API 17 模拟器验收，不重建项目或替换 SDK。
- `Database` 每实例一个连接和串行队列；所有仓储共用该实例，禁止嵌套事务或在外部另开并行写连接。建表版本 1，`allowRebuild=false`，未知版本/损坏数据保留并报告。
- 实际表：schema_meta、rule_sets（整版本 JSON）、configuration（设备/仿真完整快照）、sessions、runtime_checkpoint、cargo_results、fault_records、run_logs。规则版本为最大版本，历史不覆盖；会话自增 ID 与序列组合生成货物 ID。
- `RuntimeTransition` 是原子保存接口：checkpoint/events/results/可选 configuration。检查点包含 configurationRevision；已有现场的配置变更必须走此接口。事件序列连续，结果与日志同事务，revision 重试一致才幂等；在途货物消失必须有终结结果，未处理故障不能直接移除。
- RDB 查询可能使用读连接；事务内保存新配置后，用已校验的配置快照校验检查点，不重新查询未提交配置。该行为、结果/日志/检查点整体回滚、配置回滚均已设备测试。
- 恢复返回 EMPTY/RESTORED/RECOVERY_REQUIRED，成功恢复后停止驱动、保持暂停/故障、清除旧传感器读数，保留已识别决策；原检查点不被覆盖。故障重建成 DeviceFault 实例，保留 isBlocking 方法。
- 下次先读模型和 `RuntimeRepository/StorageCodec/StorageService`。设备参数的 speedMmPerSec、minGapMm 和传感器配置须与检查点一致；M3 的工艺计时/识别/机构动作剩余量若新增字段，需同步 codec 和测试。
- 开始前检查 Git 工作区和模拟器连接，保留用户新增修改；模拟器可以关闭，下次测试前重新启动即可。
- M1 模拟器验证提交为 `25334f1`，M3 提交为 `53ece4d`；后续继续按模块验证并推送。
- 后续各模块验证通过后自动提交并推送的授权持续有效，无需重复询问。

## M3 控制器与验证

- `SortingLineController` 串行处理命令、固定 20ms 步进、现场保存和重试；普通运动约每 2 秒保存，关键事件和后台切换即时保存。保存失败会冻结业务，重试成功后保持暂停。
- `SimulationEngine` 与 `LineGeometry` 提供唯一业务位置、测量/规则决策、分流及完成结果；三类模拟故障须解除、确认并手动继续。M4 的 Canvas 应读取控制器快照，不能另起业务时钟。
- M2 检查点兼容缺失的 `processingRemainingMs`；重启恢复时未完成识别的货物重新计时，已锁定决策不重算。
- `AppRuntime` 的 RuntimeOwner 串行处理获取/释放，关闭失败时保留待重试的控制器，避免快速重建时并发连接。
- 2026-12-13：API 17 模拟器上应用和测试 HAP 均编译通过，设备测试 112/112 通过；隔离 RDB 验证了四种出口、事务失败回滚、重试和故障恢复。另用独立进程 25043/25383 验证重启恢复。见 `docs/TEST_RECORDS.md`。
- 测试使用专用名称的独立数据库，未清理模拟器上的 M3 临时测试数据库；它们不属于业务数据库。未配置签名，未签名包已在本机模拟器安装启动，真机签名尚未验证。

## M4 总览与场景接续

- 入口 `pages/Index.ets` 现挂载总览、设备、规则、仿真设置四页；统计与日志页计划在 M6 实现。M5 页通过 AppRuntime 共享 Controller 并订阅快照。
- `ConveyorScene` 只读 `SimulationState`，通过 `LineGeometry.point` 投影 `routeId + distanceMm`，没有独立业务时钟；按投影深度绘制、同投影点击命中，隐藏时停绘，重新可见时画最新快照。
- 总览订阅 Controller，普通位移约 40ms 节流，事件/故障/后台/保存阻断即时更新；销毁时释放订阅，异步返回使用 generation 防护。API 17 的 Canvas 字体需用 `UIContext.vp2px` 换算后设置 px；自定义组件需显式高度。
- `SortingLineController.loadOverview()` 经串行队列读取 `OverviewHistory`；仓储 `recentCompleted(limit=10)` 仅返回已提交完成记录，限制 1—50，校验 payload 与索引字段一致，关闭 ResultSet。界面只随业务事件刷新历史，不每帧查库。
- 2026-12-13 应用最终 ArkTS/HAP 编译通过（12s415ms），设备测试累计 114/114，通过数、Failure/Error/Ignore 与结束码均核对。2026-12-14 补验规则摘要、时长暂停冻结、双货物点击、900mm/s 调速、完成计数与停止提示；另已验证在途现场重启恢复及后台回来暂停。
- UI 验证在模拟器业务数据库中保留了 5 条完成演示记录（A=4、C=1），没有清空数据库；结束时已停止、0 件在途，速度恢复为 600mm/s。证据见 `docs/test-evidence/m4-*` 和 `docs/TEST_RECORDS.md`。
- 超长 uitest 抓取/滚动曾触发现有 250ms 卡顿保护；已做显示节流和不可见 Canvas 停绘。未测量或承诺 32 件货物 30fps；横竖屏、宽屏和真机待后续验收。

## M5 设备/规则/仿真页面接续

- 新增 `DevicesPage`、`RulesPage`、`SimulationSettingsPage`；M6 新增 `StatisticsPage`，`Index` 导航现包含总览、设备、规则、统计、设置五页。
- `LineCommand.SET_CONFIGURATION` 校验后将设备和仿真参数与检查点通过既有 `RuntimeTransition` 原子提交；仅暂停/停止且分流机构空闲时可修改。速度 100—2000mm/s，最小间距 200—2000mm，分流 20—10000ms，上料间隔 500—10000ms，最大在途 1—32 且不得小于当前货物数。
- 2026-12-15 固定 API 17 工具链下应用和 ohosTest HAP 编译通过；本地 Hypium 82/82，API 17 模拟器设备测试 115/115（Failure/Error/Ignore 0）。新增配置测试覆盖运行时拒绝、边界校验、当前货物数约束和配置/检查点 revision 一致。
- API 17 模拟器 UI 已实际验证设备页三类故障的注入、解除、确认流程；规则保存生成版本 2；仿真速度和设备最小间距分别验证保存为 600mm/s、200mm。强制停止后重启，规则版本 2、参数、暂停状态和 0 件在途均恢复；设备页显示无活动故障。业务数据库未清空。
- README、技术方案和 `docs/TEST_RECORDS.md` 已记录 M5 设备验收。M6 统计与日志页面完成。M7：API 17 模拟器设备测试 117/117、本地 Hypium 83/83；32 件引擎压力用例报告 85ms，无货物丢失或重复；五页面竖屏操作检查完成。用户确认横屏不纳入验收。DevEco Profiler 未识别当前模拟器，应用 UI FPS 和真机签名/运行仍未验证。

## M6 统计与日志接续

- `StatisticsPage` 经 `SortingLineController.loadStatistics/queryLogs` 读取真实 RDB，按业务事件刷新；离开页面会解除订阅。
- `RuntimeRepository.statistics(nowMs)` 返回出口及终结状态总计、累计仿真时间、在途数和近 7 个本地日历日统计桶。设备 API 17 SQLite 的 `strftime(...,'localtime')` 按本地日期分组。
- `LogRepository.query` 按时间戳和 ID 倒序；游标条件向较早记录移动。支持时间、货物、会话、级别及类型筛选。Controller 入队前复制筛选对象，防止调用方后续修改影响排队查询。
- 统计页显示 A/B/C、待处理、失败、取消、在途、成功率、累计运行时间及每小时完成量；日志页按时间/事件类型/级别/货物编号筛选并加载更早记录。
- 2026-12-15：API 17 应用 HAP 编译通过，本地 Hypium 82/82；设备测试 116/116，包含七日桶和最新优先分页测试。模拟器已验证现有统计 A=4、B=0、C=1、完成 5，七日图 12 月 11 日 3 件、12 月 12 日 2 件；“分拣完成”过滤 5 条，“今天”过滤 13 条。证据见 `docs/test-evidence/m6-*`。

## M7 回归接续（2026-12-15）

- 增加 `SimulationEngine.test.ets` 32 件压力用例；确保 32 件均完成且 ID 唯一。API 17 设备报告用例耗时 85ms；这是引擎计算用例，不是场景 Canvas FPS。
- 清理后重新构建 ohosTest HAP，模拟器 117/117 通过，Failure/Error/Ignore 均 0，`TestFinished-ResultCode: 0`。本地 Hypium 83/83。
- 应用 HAP 编译通过，未签名；重新构建 HAP 位于标准输出目录。证据：`docs/test-evidence/m7-emulator-result.txt`、`m7-verification-summary.txt`、`m7-overview.png`。
- 用户决定项目按竖屏交付，横屏/宽屏不作为验收项。2026-12-15 电脑操作逐页打开运行总览、设备管理、分拣规则、统计与日志、仿真设置；统计页可滚动至运行日志并应用默认筛选。未触发会改写设备/规则/货物数据的控制。
- DevEco Profiler 的设备选择器显示没有 OpenHarmony/HarmonyOS 设备；HDC 当前只列出 API 17 模拟器 `127.0.0.1:5555`。RenderService 报告屏幕支持/活动刷新率 60Hz，但没有应用窗口帧率采样，不能据此声称 FPS 达标。真机签名和安装运行仍未验证。
- 报告文字、证据链接整理在 `docs/REPORT_MATERIALS.md`。M7 若要关闭全部原计划验收，仍需一台 Profiler 可识别设备做满载 UI 帧率测量，并配置签名后完成真机安装运行；未完成前保持标注为待验证。

## 最终修复后的设备复测（2026-12-15）

- 最新源码应用 HAP、ohosTest HAP 均按 SDK 5.0.5/API 17 构建；本地 Hypium 91/91。目标模拟器为 `127.0.0.1:5555`，最终设备回归 **125/125**、Failure/Error/Ignore 均为 0，结束码 0；单独存储恢复测试 26/26。完整证据：`docs/test-evidence/m8-final-device-test.txt`、`m8-storage-device-test.txt`。
- 模拟器 UI 复测：规则上移/下移与 1..N 次序同步；红色 6kg → 红色重货/A，蓝色 → 蓝色货物/C，黄色/其他 → 默认待处理。显示标签偏好关闭后即时隐藏，强停重启后保存，恢复原值“显示”并再次重启后保持开启。
- UI 检查末尾现场：应用暂停、0 件在途、无活动故障；统计读数 A=5、B=0、C=2、待处理=2、完成=7。没有清空业务数据库，没有上料。
- 复测 UI 自动操作曾误触两次“保存新版本”，本机规则版本由 2 增到 4。当前规则名称、条件、出口和顺序显示与原配置一致，产量未变；版本历史为不可覆盖记录，切勿为清理而继续保存或重置业务数据库。`docs/TEST_RECORDS.md` 已记录此情况。
- 最终截图已补齐 `final-devices-faults.png`、`final-rules-trial.png`、`final-simulation-settings.png`、`final-statistics-log-filter.png` 并在 README / 报告素材引用。真机签名运行及应用 FPS 仍未验证。
