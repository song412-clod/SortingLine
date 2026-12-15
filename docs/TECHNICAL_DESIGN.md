# 智能分拣线控制与仿真系统：第一阶段技术方案

状态：用户已确认。M1—M7 核心开发及竖屏验收已完成；2026-12-15 最终修复已落地，API 17 应用与设备测试 HAP 均编译通过，本地 Hypium 91/91，API 17 模拟器设备测试 125/125。最终 UI 复测覆盖规则重排与试算、界面偏好即时生效及强停恢复。细节和边界见 `docs/TEST_RECORDS.md`。本文中的模型和接口属于设计契约，实际落地以源码目录和测试记录为准。

当前进展（2026-12-15）：最终源码应用 HAP 与 `entry@ohosTest` HAP 均在固定 SDK 配置下编译通过，本地 Hypium 91/91；最终设备测试 HAP 在 API 17 模拟器运行 125/125，Failure/Error/Ignore 均为 0。规则页交互、偏好即时同步和两次强停恢复也已实际检查。第 2 节保留首次工程检查的历史结果；实际落地结构、接口与验证边界见本节末尾及第 16 节。

检查日期：2026-12-08。工程根目录：`D:\HarmonyOS_Projects\SortingLine`。

## 1. 目标与范围

本项目为个人独立完成的 HarmonyOS 期末大作业。使用 ArkTS + ArkUI，在本地模拟货物生成、传感器识别、规则判断、传送与分流、故障处理、统计和重启恢复。设备与测量数据来自 Mock；条件判断、状态转换、运动计算和数据保存实际执行。

固定五个主要页面：运行总览、设备管理、分拣规则、统计与日志、仿真设置。保留深蓝色工业风与 2D 等距分拣线。使用一个主输送带、一套识别工位、一套分流机构和 A/B/C/待处理区四条去向。首版为单线耦合驱动，暂停主线时支路一并停止。

必须完整实现的交互：

- 添加指定颜色、重量的货物，或按设定频率自动生成货物。
- 启动、暂停、停止、恢复、调速，切换自动/手动模式；设备操作受联锁约束。
- 每件货物显示编号、测得颜色、测得重量、命中规则、计划出口与实际到达出口。
- 用户编辑颜色/重量条件、ALL/ANY 多条件、优先级与启用状态；无规则命中进入待处理区。
- 模拟堵塞、颜色传感器故障、分流机构故障；产生报警、停止相关流程，解除与确认后允许手动恢复。
- 各出口数量、待处理数量、运行时间、事件与报警均由业务结果生成。
- 保存规则、配置、历史、活动故障与运行检查点，重启后恢复为暂停或故障状态。

首版边界：本地单机仿真，使用系统 Canvas 绘制，不引入真实 3D 引擎、云端后台、真实相机识别、PLC 通讯或新增生产依赖。后续扩展以独立接口接入，不作为本次交付前置条件。

## 2. 实际工程检查

### 2.1 环境与配置

| 项目 | 检查结果 | 依据 |
| --- | --- | --- |
| 工程根目录 | `D:\HarmonyOS_Projects\SortingLine` | 当前工作目录与工程文件 |
| DevEco Studio | `5.0.13.240` | 安装目录 `product-info.json` |
| SDK | HarmonyOS `5.0.5`，API `17`，Release，包版本 `5.0.5.165` | `sdk/default/sdk-pkg.json` 与 ETS 元数据 |
| SDK 位置 | `D:\DevEco Studio\DevEco Studio\sdk\default` | 本机安装与实际编译 |
| targetSdkVersion | `5.0.5(17)` | 根 `build-profile.json5` |
| compatibleSdkVersion | `5.0.5(17)` | 根 `build-profile.json5` |
| runtimeOS | `HarmonyOS` | 根 `build-profile.json5` |
| 工程模型 | Stage，单 `entry` HAP | `entry/build-profile.json5` 的 `stageMode` |
| 工程 modelVersion | `5.0.5` | `oh-package.json5`、`hvigor/hvigor-config.json5` |
| 本机构建工具 | Hvigor / Hvigor OHOS Plugin `5.17.6`，内置 Node `18.20.1` | 安装包元数据、实际命令 |
| 应用包名 | `com.example.sortingline` | `AppScope/app.json5` |
| 设备声明 | `phone`、`tablet`、`2in1` | `entry/src/main/module.json5` |
| 页面入口 | `EntryAbility` → `pages/Index`，`@Entry @Component @State` | Ability、页面注册表与源码 |
| 当前业务状态 | 默认 Hello World 页面，可点击修改文本 | `pages/Index.ets` |
| 生产依赖 | 根与 entry 均为空 | 两个 `oh-package.json5` |
| 测试依赖 | `@ohos/hypium 1.0.21`，`@ohos/hamock 1.0.0`，锁文件对应，本地已安装 | `oh-package-lock.json5`、`oh_modules/@ohos` |
| 严格配置 | `caseSensitiveCheck: true`、`useNormalizedOHMUrl: true` | 根构建配置 |
| 签名 | `signingConfigs` 为空 | 根构建配置与本次编译警告 |
| 设备连接 | `hdc list targets` 返回 `[Empty]` | 本次实际检查 |
| Git | 当前根目录及父目录未识别为 Git 仓库 | `git rev-parse`、`git status` |
| Git 身份 | 当前 `git config --get user.name/user.email` 均未返回值 | 本次实际检查；首次提交前需取得用户指定身份 |
| 项目指令与记忆 | 检查前未发现项目级 `AGENTS.md`、`CODEX_PROJECT_MEMORY.md` | 根目录、上级目录与源码目录检查 |

保留现有 SDK、Stage 模型、单 entry 结构、包名和依赖版本。`local.properties` 当前没有显式 SDK 路径，不据此判定 SDK 缺失；本次使用 IDE 内置工具链成功编译。没有单独的项目 `tsconfig.json`，ArkTS 由 Hvigor 和 SDK ETS 工具链处理，不添加通用 TypeScript 配置覆盖它。

内置 ETS 工具链中的 TypeScript 包标记为 `4.9.5-r4`，它不是可任意替换的独立 ArkTS 版本；本项目兼容性以 API 17 的 ETS 编译器实际检查为准。

### 2.2 现有目录结构

下面展开人工维护的源码与配置目录；IDE 元数据、依赖内容和编译缓存仅列目录，避免将生成物误认成业务模块。

```text
SortingLine/
├─ .hvigor/                         # 构建缓存、同步信息与日志
├─ .idea/                           # IDE 配置
├─ oh_modules/                      # 已安装 hypium、hamock，包含 .ohpm
├─ .clang-format
├─ .gitignore
├─ build-profile.json5
├─ code-linter.json5
├─ hvigorfile.ts
├─ local.properties
├─ oh-package.json5
├─ oh-package-lock.json5
├─ hvigor/
│  └─ hvigor-config.json5
├─ AppScope/
│  ├─ app.json5
│  └─ resources/base/
│     ├─ element/string.json
│     └─ media/{background.png, foreground.png, layered_image.json}
└─ entry/
   ├─ .gitignore
   ├─ build-profile.json5
   ├─ hvigorfile.ts
   ├─ obfuscation-rules.txt
   ├─ oh-package.json5
   └─ src/
      ├─ main/
      │  ├─ module.json5
      │  ├─ ets/
      │  │  ├─ entryability/EntryAbility.ets
      │  │  ├─ entrybackupability/EntryBackupAbility.ets
      │  │  └─ pages/Index.ets
      │  └─ resources/
      │     ├─ base/
      │     │  ├─ element/{color.json, float.json, string.json}
      │     │  ├─ media/{background.png, foreground.png, layered_image.json, startIcon.png}
      │     │  └─ profile/{main_pages.json, backup_config.json}
      │     ├─ dark/element/color.json
      │     └─ rawfile/
      ├─ mock/mock-config.json5
      ├─ test/{List.test.ets, LocalUnit.test.ets}
      └─ ohosTest/
         ├─ module.json5
         └─ ets/test/{List.test.ets, Ability.test.ets}
```

基线编译另生成 `entry/build/`。现有测试均为模板示例，不能视为分拣业务的测试证据。

### 2.3 本次验证结果

- 使用内置 Node、JBR、Hvigor，以 `default` 产品、`entry@default` 目标执行 `assembleHap`。
- `CompileArkTS`、资源编译、HAP 打包通过；终端结果 `BUILD SUCCESSFUL in 33 s 783 ms`，退出码 0。
- 输出：`entry/build/default/outputs/default/entry-default-unsigned.hap`，本次大小 120249 字节。
- 没有配置签名，签名任务跳过。未连接设备，因此未安装、未启动、未运行模板测试或业务测试。
- 本次业务源码、SDK 配置和依赖未修改；只新增本方案与项目记忆文档。

可复用的基线构建命令如下。环境变量仅在本次 PowerShell 进程内设置，不改系统环境或工程配置：

```powershell
$env:DEVECO_SDK_HOME = 'D:\DevEco Studio\DevEco Studio\sdk'
$env:JAVA_HOME = 'D:\DevEco Studio\DevEco Studio\jbr'
$env:PATH = 'D:\DevEco Studio\DevEco Studio\tools\node;D:\DevEco Studio\DevEco Studio\tools\ohpm\bin;' + $env:PATH
& 'D:\DevEco Studio\DevEco Studio\tools\node\node.exe' `
  'D:\DevEco Studio\DevEco Studio\tools\hvigor\bin\hvigorw.js' `
  --mode module -p product=default -p module=entry@default `
  -p buildMode=debug -p enableSignTask=false assembleHap --no-daemon
```

## 3. 兼容性与实现约束

| 能力 | 本机 API 17 声明核对 | 使用方式 |
| --- | --- | --- |
| ArkUI 布局、列表、输入、选择、按钮与滑块 | SDK 存在 Row/Column/Stack/List/Scroll/TextInput/Select/Toggle/Slider 等声明 | 基础组件组合，减少高级组件依赖 |
| 状态管理 V1 | 模板已使用 `@Component/@State`，ETS 工具链提供 `@Prop/@Observed/@ObjectLink` 等 | 首版沿用 V1，不混入 V2 装饰器 |
| Canvas 2D | `CanvasRenderingContext2D`、`Canvas.onReady` 有声明 | 自绘等距场景和轻量统计图 |
| UIContext | `getUIContext()`、`getRouter()` 有声明 | 从组件获取 UI 上下文；导航集中封装 |
| 帧回调 | `postFrameCallback(FrameCallback)`，`onFrame(frameTimeInNano)` 标注 since 12 | 可选渲染能力；M4 采用快照变化触发绘制，未注册独立帧回调 |
| 单调时钟 | `systemDateTime.getUptime(TimeType.ACTIVE, false)` 有声明，since 10/12 | 用毫秒推进仿真，不用系统日期计算运动 |
| 生命周期 | `UIAbility.onForeground/onBackground` 有声明 | 后台暂停并保存，前台重新校验 |
| RDB | `relationalStore.getRdbStore`、SQL、事务 API 有声明 | 保存业务数据、结果与检查点 |
| Preferences | `getPreferences(context, options)`、`flush(): Promise<void>` 有声明 | 仅保存界面偏好 |
| 日志与异常 | 当前工程已使用 `hilog`，BasicServicesKit 导出 `BusinessError` | 操作反馈、可定位错误与必要运行日志 |

上述结论表示所选接口存在于本机 API 17 的声明中；新增代码仍须逐模块编译和设备验证，不能用声明检查代替运行测试。平台 API 的重载与参数以本机具体声明为准。

ArkTS 编码约定：

- 使用显式类型、枚举、接口及带构造函数的领域类，初始化类字段，固定对象结构。
- 避免 `any/unknown`、动态添加属性、原型修改、复杂映射/条件类型及运行时反射。
- JSON 数据读取后逐字段校验并映射为实例，不通过类型断言假定数据合法，也不依赖 JSON 恢复类方法或观察装饰器。
- UI 使用有类型的状态快照。数组/嵌套对象变更通过替换快照或明确的观察对象触发刷新，不能只修改普通全局对象后期待界面自动更新。
- 不使用浏览器 DOM、`window.requestAnimationFrame`、HTML Canvas API 对象、Node 文件系统或第三方 Web 图表库作为 ArkTS 运行依赖。
- 所有导入路径大小写一致，沿用现有 Kit 导入形式。业务逻辑和存储层不持有 UI 组件实例。

## 4. 计划目录结构

下列为分阶段建立的目标目录，不在方案确认前批量创建业务空文件。

```text
SortingLine/
├─ AppScope/                                   # 现有应用级资源与配置
├─ hvigor/                                     # 现有构建配置
├─ build-profile.json5                         # 保留版本与模型
├─ oh-package.json5 / oh-package-lock.json5     # 保留依赖版本
├─ CODEX_PROJECT_MEMORY.md                     # 长期约定与有效命令
├─ README.md                                   # 后续：说明、截图、录屏与运行方式
├─ docs/
│  ├─ TECHNICAL_DESIGN.md                      # 本文
│  ├─ REQUIREMENTS.md                          # 后续：软件需求说明书
│  └─ TEST_RECORDS.md                          # 后续：实际输入、结果、证据与修复
├─ codex-work/                                 # 按需：临时日志、截图、脚本，用后清理
└─ entry/
   ├─ build-profile.json5 / hvigorfile.ts / oh-package.json5
   └─ src/
      ├─ main/
      │  ├─ module.json5
      │  ├─ ets/
      │  │  ├─ entryability/EntryAbility.ets
      │  │  ├─ entrybackupability/EntryBackupAbility.ets
      │  │  ├─ pages/
      │  │  │  ├─ Index.ets                    # 运行总览，保留现有入口
      │  │  │  ├─ DevicesPage.ets
      │  │  │  ├─ RulesPage.ets
      │  │  │  ├─ StatisticsPage.ets
      │  │  │  └─ SimulationSettingsPage.ets
      │  │  ├─ components/
      │  │  │  ├─ common/                     # 页面框架、导航、指标卡、报警条、空/错误态
      │  │  │  ├─ overview/                   # ConveyorScene、CargoInspector、RunControls
      │  │  │  ├─ devices/                    # 设备卡、参数表单
      │  │  │  ├─ rules/                      # 规则卡、条件编辑器、规则试算
      │  │  │  └─ statistics/                 # 趋势图、计数图、日志列表、筛选器
      │  │  ├─ models/
      │  │  │  ├─ Enums.ets
      │  │  │  ├─ Cargo.ets
      │  │  │  ├─ Sensor.ets
      │  │  │  ├─ Conveyor.ets
      │  │  │  ├─ Diverter.ets
      │  │  │  ├─ SortingRule.ets
      │  │  │  ├─ RuleDecision.ets
      │  │  │  ├─ DeviceFault.ets
      │  │  │  ├─ RunLog.ets
      │  │  │  ├─ SimulationState.ets
      │  │  │  └─ Statistics.ets
      │  │  ├─ services/
      │  │  │  ├─ SortingLineController.ets    # 应用级协调与命令串行化
      │  │  │  ├─ RuleEngine.ets               # 纯规则求值，不依赖 UI/数据库
      │  │  │  ├─ SimulationEngine.ets         # 运动与工位状态转换
      │  │  │  ├─ DeviceService.ets            # 设备参数校验与联锁
      │  │  │  ├─ FaultService.ets             # 注入/解除/确认、故障影响计算
      │  │  │  ├─ MockCargoSource.ets          # 业务内的可控数据源
      │  │  │  ├─ SensorSimulator.ets          # 模拟测量，与货物真实属性分离
      │  │  │  ├─ StatisticsService.ets
      │  │  │  └─ NavigationService.ets
      │  │  ├─ storage/
      │  │  │  ├─ Database.ets                 # 建表、版本迁移、串行事务
      │  │  │  ├─ RuleRepository.ets
      │  │  │  ├─ ConfigurationRepository.ets
      │  │  │  ├─ RuntimeRepository.ets        # 检查点与分拣事件原子提交
      │  │  │  ├─ LogRepository.ets
      │  │  │  └─ PreferencesStore.ets
      │  │  ├─ state/
      │  │  │  ├─ AppState.ets                # 低频业务状态快照与订阅
      │  │  │  └─ SceneState.ets              # 场景快照，避免整页逐帧重建
      │  │  ├─ rendering/
      │  │  │  ├─ ConveyorRenderer.ets
      │  │  │  ├─ RouteGeometry.ets
      │  │  │  └─ IsometricProjection.ets
      │  │  └─ common/                        # 常量、主题、格式化、校验、时钟接口
      │  └─ resources/
      │     ├─ base/element/                  # 文案、颜色、尺寸
      │     ├─ base/media/                    # 本地设备图标
      │     ├─ base/profile/main_pages.json    # 后续注册五个路由
      │     ├─ dark/element/
      │     └─ rawfile/                       # 按实际需要放静态资源
      ├─ test/                                # 规则、状态机、输入校验的纯逻辑测试
      ├─ ohosTest/ets/test/                    # 存储、生命周期和 UI 集成测试
      └─ mock/                                # 测试打桩配置；区别于应用内仿真数据源
```

一个 entry 中按职责分层即可；当前体量不拆多个 HAP/HAR，不增加多模块构建负担。目录内文件按实际功能逐步建立。

### 4.1 当前实际源码结构

上方是最初的目标目录规划，当前工程按已实现体量采用以下结构，不额外拆分组件子目录：

```text
entry/src/main/ets/
├─ entryability/EntryAbility.ets
├─ pages/                         # Index、OverviewPage、DevicesPage、RulesPage、StatisticsPage、SimulationSettingsPage
├─ components/ConveyorScene.ets   # 由 SimulationState 驱动的 Canvas 场景
├─ models/                        # 货物、规则、设备、故障、现场、统计和日志模型
├─ services/                      # Controller、Runtime、规则/仿真引擎、设备/故障服务
├─ storage/                       # RDB、仓储、编解码与 PreferencesStore
└─ common/                        # 输入校验、限制、路线几何和通用校验
entry/src/test/                    # Hypium 纯逻辑与 Controller 测试
entry/src/ohosTest/ets/test/       # API 17 设备数据库、恢复与集成测试
```

## 5. 架构与数据流

```mermaid
flowchart TD
    UI[五个 ArkUI 页面与交互组件] -->|有类型的操作命令| C[SortingLineController 串行协调]
    C --> D[DeviceService / FaultService]
    C --> S[SimulationEngine 运动与工位状态机]
    M[MockCargoSource / SensorSimulator] --> S
    S -->|有效测量| R[RuleEngine 规则求值]
    R -->|锁定决策与版本| S
    C -->|检查点与业务事件| DB[Repository / RDB 事务]
    DB -->|初始化与恢复| C
    C --> ST[AppState / SceneState]
    ST -->|低频业务快照| UI
    ST --> V[Canvas 渲染器]
    DB --> Q[StatisticsService / 日志查询]
    Q --> UI
    P[Preferences 界面偏好] --> UI
```

单一可信状态由 Controller 管理。页面只发命令和订阅快照，不能直接改设备对象、位置或数据库；渲染器只读场景状态，不决定识别、出料和计数。规则引擎为同步纯逻辑；平台时钟与存储通过接口注入，方便 Mock 测试。

一次货物的完整流转：

1. 手动表单或自动数据源生成真实属性，校验编号、颜色、重量与队列容量。
2. 入口满足最小间距后放行；仿真引擎更新主线位置。
3. 到识别工位后停留至测量完成；测量失败时停止流程并报警，不用真实属性冒充识别结果。
4. 有效识别完成时，读取当前有效规则集，求值并锁定规则版本、条件摘要和计划出口。
5. 经过分流工位，校验机构健康与占用状态；机构完成切换后货物进入对应支路。
6. 到达出口才产生一次终结事件，记录实际出口，在同一事务保存结果、日志与新检查点。
7. 事务提交后发布成功状态，刷新统计；货物离开场景但历史可查询。

分拣线状态：`IDLE → RUNNING → PAUSED / STOPPED / FAULTED`。初始化另有 `LOADING`，数据恢复失败进入 `RECOVERY_REQUIRED` 并禁止启动。

- `pause` 冻结运动和工艺计时，保留货物及决策。
- `stop` 关闭驱动与自动生成，保留现场；不静默删除在途货物。
- `start/resume` 均检查传感器、机构、未处理故障和存储状态。
- `FAULTED` 的故障解除并确认后转 `PAUSED`，仍需用户点击继续。
- 切换模式仅允许在暂停/停止且机构不执行动作时完成；手动模式仍执行联锁。
- 显式清空在途货物要二次确认，记录取消原因，取消不计成功分拣。

## 6. 核心数据模型

下表是字段契约，编码时转为显式 ArkTS 枚举、接口和领域类。时间戳为毫秒，重量为整数克，世界位置为毫米；UI 可换算为 kg、m/s。

| 模型 | 关键字段 | 业务约束 |
| --- | --- | --- |
| `Cargo` | `id: string`、`sequence: number`、`sourceColor: CargoColor`、`sourceWeightGrams: number`、`measurement: CargoMeasurement`、`decision: RuleDecision`、`stage: CargoStage`、`routeId: RouteId`、`distanceMm: number`、`createdAtMs: number`、`completedAtMs: number`、`actualExit: ExitId` | 编号全局唯一；未识别、未决策、未完成均有显式状态，不能假造结果 |
| `CargoMeasurement` | `status: MeasurementStatus`、`color: CargoColor`、`weightGrams: number`、`colorQuality/weightQuality: DataQuality`、`measuredAtMs: number` | `PENDING/VALID/INVALID`；无有效读数时不运行正常分拣规则 |
| `SortingRule` | `id/name`、`enabled: boolean`、`priority: number`、`matchMode: ALL/ANY`、`conditions: RuleCondition[]`、`targetExit: ExitId` | 小数字优先；保存时归一为唯一连续优先级；1—4 个扁平条件 |
| `RuleCondition` | `field: COLOR/WEIGHT`、`operator: CompareOperator`、`colorValue: CargoColor`、`weightGrams: number` | 固定结构，字段与运算符组合需校验；颜色仅等于/不等于，重量支持六种比较 |
| `RuleSet` | `version: number`、`rules: SortingRule[]`、`defaultExit: PENDING`、`updatedAtMs: number` | 规则集版本递增；默认待处理分支不可删除或停用 |
| `RuleDecision` | `status`、`ruleId`、`ruleNameSnapshot`、`ruleSetVersion`、`conditionSummary`、`targetExit`、`isDefault`、`reason`、`decidedAtMs` | 保留可解释的历史快照；规则后续修改/删除不改变在途决策 |
| `Sensor` | `id/name`、`type: PRESENCE/COLOR/WEIGHT`、`health: DeviceHealth`、`enabled`、`responseMs`、`lastReading: SensorReading` | 模拟读数携带质量和货物编号；重启后历史读数不视为新测量 |
| `SensorReading` | `cargoId`、`status`、`color`、`weightGrams`、`timestampMs` | 固定 DTO，按传感器类型解释对应字段 |
| `Conveyor` | `id`、`health`、`motion: STOPPED/RUNNING/PAUSED`、`speedMmPerSec`、`minGapMm`、`activeCargoCount` | 速度、间距校验；位置与数量由引擎计算，不允许 UI 直接写 |
| `Diverter` | `id`、`health`、`phase: IDLE/SWITCHING/HOLDING`、`currentExit`、`targetExit`、`occupiedCargoId`、`switchRemainingMs` | 同时服务一件货物；机构未到位不放行 |
| `DeviceFault` | `id`、`type`、`deviceId`、`severity`、`affectedScope`、`active`、`acknowledged`、`raisedAtMs`、`clearedAtMs`、`resolvedAtMs`、`message` | 故障原因解除与报警确认分开；全部阻断条件消失才可恢复 |
| `RunLog` | `id`、`eventSequence`、`timestampMs`、`level`、`type`、`sessionId`、`cargoId`、`deviceId`、`faultId`、`message` | 识别、决策、到达出口、操作、故障产生/解除/确认分别记录 |
| `SimulationConfig` | `mode`、`autoGenerate`、`generationIntervalMs`、`colorDistribution`、`weightMinGrams/weightMaxGrams`、`randomSeed`、`maxActiveCargo` | 固定种子可复现；概率、区间、容量和生成频率校验 |
| `SimulationState` | `sessionId`、`lineStatus`、`pauseReason`、`elapsedRunMs`、`cargos`、`devices`、`faults`、`generatorState`、`eventSequence`、`revision` | 业务层唯一现场状态；UI 使用副本 |
| `RuntimeCheckpoint` | `schemaVersion`、`sessionId`、`stateRevision`、`lastEventSequence`、`savedAtMs`、`stateDto` | 序列、终结事件与状态必须一致；支持幂等恢复 |
| `StatisticsSnapshot` | `completedA/B/C`、`pendingCount`、`failedCount`、`cancelledCount`、`activeCount`、`runDurationMs`、`timeBuckets` | 终结记录为统计依据，恢复/重绘不增加数量 |

建议首版参数：货重 `1—20000g`，输送速度 `100—2000mm/s`，默认 `600mm/s`；最小净间距 `200mm`，货物绘制长度对应 `120mm`；自动生成间隔 `500—10000ms`，默认 `1500ms`；在途上限 `32`。这些是本项目的仿真参数范围，并非真实工业设备指标。

数据枚举明确区分 `UNKNOWN`（未测得）和 `OTHER`（有效的其他颜色），区分 `NONE`（未到达）和 `PENDING`（实际到达待处理区）。

货物编号由数据库分配的会话 ID 与会话内持久化序列组成。生成器种子、序列和货物现场随检查点一起保存，避免重启后与已有结果冲突。设备配置与运行态分开，恢复时使用最新有效配置和经过校验的动作现场。

## 7. 规则引擎

求值输入只允许使用有效的识别值，不直接读取 `sourceColor/sourceWeightGrams`。默认流程为：校验读数 → 获取启用规则 → 按优先级升序 → 求值第一条命中的规则 → 输出决策；无命中输出待处理区。

| 优先级 | 条件 | 出口 |
| --- | --- | --- |
| 1 | 红色 AND 重量 > 5000g | A |
| 2 | 红色 | B |
| 3 | 蓝色 | C |
| 默认 | 没有匹配规则 | 待处理区 |

- 红色 6000g 进入 A；红色 5000g、4999g 进入 B；蓝色进入 C；有效的其他颜色无命中进入待处理区。
- 同一规则支持 ALL（全部成立）或 ANY（任一成立），不支持任意代码表达式和嵌套条件树。
- 重量支持 `EQ/NE/GT/GE/LT/LE`，先将 UI kg 输入校验并转换为整数克，明确小数精度。
- 编辑器排序保存后重排优先级。导入/存储数据出现重复优先级时判为配置非法，要求修复，不能依赖不稳定排序。
- 空条件、非法重量、无效出口、矛盾的 ALL 条件阻止保存；宽泛高优先级规则遮挡后续规则时给出提示。
- 规则试算面板输入颜色和重量，展示命中规则、解释及结果；试算不移动货物，不写实际产量。
- 规则改动形成新版本并原子发布，仅影响后续完成识别的货物。已有决策的货物继续使用其版本；如需重新分拣，必须走显式操作并记录。

## 8. 2D 等距动画与真实状态

### 8.1 世界坐标与路线

每件货物保存 `routeId + distanceMm`，路网描述主线、识别点、分流点、A/B/C/待处理支路及长度。渲染器将沿线距离插值为世界平面点，再投影为屏幕点：

```text
screenX = originX + (worldX - worldY) × scale × cos(30°)
screenY = originY + (worldX + worldY) × scale × sin(30°) - worldZ × scale
```

设备底座、输送带、货物顶面/侧面采用 Canvas 多边形绘制。按世界深度排序，防止货物覆盖关系颠倒。点击通过同一投影下的货物区域命中，选择后展示识别与分拣详情；按钮与报警反馈由正常 ArkUI 组件提供。

### 8.2 时间推进

- 应用级 Controller 持有唯一仿真时钟，业务固定步长建议 `20ms`；单调时钟测量实际经过时间，定时器仅用于唤醒。
- 时间差累积后执行固定步进；每次步进约束最小间距与工位占用。跨越工位使用区间检测，不能靠坐标相等触发。
- 识别或分流工位未完成时，当前货物等待，后车按间距停止；不会穿透或直接越过机构。
- 长时间卡顿（首版阈值建议 250ms）暂停并提示，避免大量补帧让货物瞬移；阈值通过实际设备验证调整。
- M4 的 Canvas 随控制器快照变化重绘，不注册独立业务定时器或帧回调，也不在两个业务快照间推测工位结果。
- 页面切换时业务 Controller 保留，切出总览只停止场景重绘；切入后台则暂停业务、冻结工艺时间并保存。
- 页面销毁时释放状态订阅，已发起的异步查询通过 generation 标记失效。Canvas 不可见时跳过绘制，重新可见时绘制最新快照；后台暂停由应用级 Controller 处理。
- M4 对普通运动快照约 40ms 节流，故障、保存阻断和业务事件立即刷新；历史数据仅随事件读取。最多 32 件货物、30fps 为后续性能验证目标，当前未验证或承诺达到。

暂停、故障、调速、旋转屏幕都读取同一现场状态。旋转仅重新计算投影与布局，不重置货物进度，也不重复产生识别/完成事件。

当前已验证手机纵屏的真实业务操作、滚动隐藏后恢复绘制和应用后台/重启恢复；M7 又逐页检查了五个竖屏页面。用户确定本项目按竖屏交付，横屏与宽屏不纳入本次验收。

## 9. 设备联锁与故障恢复

| 故障 | 首版处理 | 恢复条件 |
| --- | --- | --- |
| 传送带堵塞 | 单线耦合驱动全部停止，冻结货物位置，暂停自动上料，报警一次 | 清除堵塞原因、确认报警、联锁检查通过、手动继续 |
| 颜色传感器故障 | 停止上料与主线；未完成测量标为无效，禁止借用源属性或默认分拣 | 传感器恢复，确认报警；继续后对未成功测量货物重新采样 |
| 分流机构故障 | 主线及支路停止；保留货物占用与计划出口，禁止假定机构到位或增加产量 | 故障清除、机构自检/重新到位、确认报警、手动继续 |
| 非法称重/读数 | 进入数据异常报警并保持货物，阻止普通规则求值 | 数据源修复并重新识别 |
| 存储写入失败 | 暂停业务，保留尚未提交的状态与事件，显示重试入口 | 提交成功且状态一致后允许继续 |

故障活动状态和报警确认状态独立。确认报警不能消除故障；解除原因不能绕过报警确认。多个故障同时存在时，不能因解除其中一个而误恢复。暂停运行的时间不计入识别、机构切换、生成间隔等工艺倒计时。

注入故障应可复现，同一活动故障不反复每帧写日志。恢复重复调用保持幂等，已完成的分拣不重复计数。恢复过程和限制原因在 UI 中可见。

## 10. 五个页面

| 页面 | 功能与数据 | 必须验证的交互 |
| --- | --- | --- |
| 运行总览 `Index` | 顶部运行/报警状态；速度、累计量、运行时间；等距分拣线；选中货物详情；启停/暂停/继续；规则摘要 | 添加货物后真实移动、识别、分流；停止后冻结；故障阻止启动；未到出口显示“待到达” |
| 设备管理 `DevicesPage` | 输送带、在位/颜色/重量传感器、分流机构卡片；健康与动作状态；速度、延时等参数；联锁解释 | 改速影响运动；非法参数被拒绝；设备关闭时启动受限；机构占用不可强行切换 |
| 分拣规则 `RulesPage` | 规则列表、条件表单、ALL/ANY、出口选择、启用开关、上移/下移优先级、默认区提示、规则试算 | 多条件优先级正确；保存后影响后续识别；取消编辑不污染有效规则 |
| 统计与日志 `StatisticsPage` | A/B/C/待处理计数、成功率、吞吐、实际时间桶曲线；按时间/级别/货物筛选；故障产生/处理历史 | 完成时才计数；筛选正确；分页加载；重启/切页不重复累加；无数据时显示空态 |
| 仿真设置 `SimulationSettingsPage` | 手动生成指定货物；自动频率、颜色分布、重量范围、随机种子、数量上限；故障注入与解除 | 生成受容量和间距限制；参数校验；三种故障可复现；显式清空有确认与日志 |

布局方案：宽屏（建议可用宽度 ≥ 840vp）采用左侧导航、中央场景、右侧详情；中屏用紧凑导航与两列；窄屏用底部五项导航与单列滚动。断点是应用布局参数，使用现有 `onAreaChange` 可实现，实际尺寸需模拟器验证。

五个页面在 `main_pages.json` 中注册，保留 `pages/Index` 为入口。首版导航集中使用 UIContext router；顶级切页用替换当前路由避免无限压栈，编辑表单用页面内弹窗，不增加主要页面。应用级运行状态不依赖某个路由页的生命周期。

统计口径：进入 A/B/C 才是成功分拣；到待处理区单列；取消单列；失败只在明确终结失败时计入。成功率 = 成功数 /（成功数 + 待处理数 + 终结失败数），分母为 0 显示“暂无数据”。不将按同一规则计算出的结果称为识别准确率；真正准确率需要独立的标注真值与误差测试。

## 11. 模块接口

接口以类型契约为设计，不在本阶段生成实现。

| 模块/方法 | 输入 | 输出与约束 |
| --- | --- | --- |
| `Controller.initialize(context)` | `common.UIAbilityContext` | `Promise<InitializationResult>`；完成数据库、恢复和订阅后允许操作 |
| `Controller.execute(command)` | 显式 `LineCommand`，如 START/PAUSE/RESUME/STOP/SET_SPEED | `Promise<CommandResult>`；返回接受/拒绝与原因；所有修改进入同一串行队列 |
| `Controller.subscribe(listener)` | 有类型状态监听函数 | 返回可释放订阅对象；立即获得当前快照 |
| `RuleEngine.validate(ruleSet)` | `RuleSet` | `ValidationResult`，包含字段问题和规则冲突 |
| `RuleEngine.evaluate(measurement, ruleSet)` | 有效测量、不可变版本规则集 | `RuleDecision`；同步纯函数，相同输入结果相同 |
| `SimulationEngine.step(state, deltaMs)` | 当前状态、固定步长 | `SimulationStepResult`，包含下一状态与待提交领域事件 |
| `MockCargoSource.next(config, generatorState)` | 配置、种子和序列 | `CargoDraft + nextGeneratorState`；测试可固定结果 |
| `SensorSimulator.sample(cargo, sensorStates)` | 源属性、传感器配置/健康状态 | `CargoMeasurement`；失败输出明确质量状态 |
| `DeviceService.validateAction(action, state)` | 设备命令、现场状态 | `CommandResult`，包含联锁拒绝原因 |
| `FaultService.inject/clear/acknowledge(...)` | 故障类型/设备/故障 ID | 故障状态转换与领域事件；重复操作不重复生成记录 |
| `RuleRepository.saveVersion(ruleSet)` | 已校验新规则集 | `Promise<RuleSet>`；事务提交后发布有效版本 |
| `RuntimeRepository.commitTransition(checkpoint, events)` | 下一检查点、事件列表 | `Promise<void>`；一个事务提交，事件有唯一键，重试幂等 |
| `RuntimeRepository.restore()` | 数据库当前版本 | `Promise<RestoreResult>`；返回可恢复状态或明确问题 |
| `LogRepository.query(filter, cursor, limit)` | 时间/类型/关联 ID、分页游标 | `Promise<LogPage>`；索引查询，关闭 ResultSet |
| `StatisticsService.query(range)` | 时间范围与会话筛选 | `Promise<StatisticsSnapshot>`；基于已提交终结记录聚合 |
| `PreferencesStore.load/save(...)` | 界面偏好 | Promise；保存成功须等待 `flush()` |
| `ConveyorRenderer.draw(scene, viewport)` | 只读快照、视口 | 绘制画面，不写业务状态 |

领域模块只调用本项目接口；数据库 Context 在初始化时注入，不在每个页面内重复获取实例。异步错误统一映射为有类型结果并保留内部错误日志，界面展示可操作原因。

## 12. 本地持久化与恢复

### 12.1 存储选择

使用系统 `@kit.ArkData`：RDB 保存所有影响业务一致性的数据；Preferences 只保存界面偏好。相比将所有内容塞入一个 Preferences JSON，RDB 更适合检索日志、按时间统计和事务保证。

建议数据库 `sorting_line.db`，首版 schema version = 1。表按实际实现细化：

| 表 | 内容 |
| --- | --- |
| `schema_meta` | 数据版本与迁移记录 |
| `rule_sets` | 不可变版本规则集 JSON，最大版本为当前有效版本；保留历史供在途决策核查 |
| `configuration` | 单条带 revision 的配置快照，包含设备参数与仿真配置，避免分别保存造成版本不一致 |
| `sessions` | 数据库自增会话编号、创建时间、工艺运行时间；会话编号参与货物唯一 ID |
| `cargo_results` | 终结货物与测量、决策快照、实际出口；`cargo_id` 唯一 |
| `fault_records` | 故障产生、解除、确认及当前活动状态 |
| `run_logs` | 有序业务事件，`session_id + event_sequence` 唯一 |
| `runtime_checkpoint` | 当前现场 DTO、schemaVersion、revision、lastEventSequence |

按时间、会话、货物 ID、事件类型建必要索引，日志列表分页读取，避免每帧查询；统计曲线从已提交结果聚合。首版 UI 每页建议 50 条；本次课程规模先验证 10000 条记录的分页，不在无提示情况下自动删除历史。

### 12.2 写入与一致性

- 规则、配置在用户保存后立即提交，成功后再更新有效状态；失败保留编辑内容并提示重试。
- 识别决策、分流等关键工位转换写入事件和检查点。货物终结结果、相关日志、终结后的检查点必须处于同一数据库事务。
- 无关键事件的运动只在内存推进，建议每 2 秒保存一次位置检查点；暂停、停止、故障、后台时优先保存。
- 关键状态提交期间暂缓下一次业务步进，不允许 UI 显示已完成但数据库仍未确认。
- 提交等待期间冻结工艺计时，完成后重设时钟采样基准，不把数据库等待时间补算成位移；状态转换仍按串行顺序处理。
- 会影响在途行为的配置变更，将配置、对应事件和更新后的检查点一起提交；界面偏好不参与此事务。
- 全部业务写入走单一串行队列。使用本机已存在的 `beginTransaction/commit/rollBack` 与 SQL Promise 重载，在事务结束前不插入其他写操作。
- 保存失败回滚，不更新已提交 revision，不丢弃待提交事件；暂停并允许幂等重试。事务成功后才对外发布完成事件与统计变更。
- 每件货物结果使用唯一键，事件使用唯一序列；相同恢复/重试不会增加第二条完成记录。
- M2 设备验证发现：RDB 事务中的查询可能使用读连接，无法读到本事务尚未提交的新配置。配置更新事务使用已校验的写入快照核查新检查点，提交后再正常查询；该路径和写入失败回滚均有设备用例覆盖。

### 12.3 启动恢复

1. 进入加载态，打开数据库并检查 schema；未知高版本或损坏数据进入可解释的恢复错误态，不自动清空覆盖。
2. 读取有效规则版本、配置、活动故障和最新已提交检查点。
3. 校验字段、枚举、位置范围、引用规则版本、货物唯一性与事件序列，重建领域实例。
4. 已识别货物保留原决策与计划出口；未完成测量的货物恢复为待采样，历史传感器读数不冒充新数据。
5. 从已提交结果重建统计；在途货物不因重启变成已完成。
6. 存在未解除故障则进入 `FAULTED`；否则在途现场进入 `PAUSED`，等待用户继续，不自动启动设备。
7. 重新建立单调时钟基准；不补算关闭应用或后台时长，不让货物跳过工位。

强制杀进程最多损失最近一次周期检查点之后的非关键位移（目标不超过约 2 秒）；关键决策、故障与终结结果以事务保存，不承诺逐帧断电零丢失。正常暂停、后台、退出前尽量保存，但不依赖 `onDestroy` 一定被调用。

模板中的 `EntryBackupAbility` 是系统备份扩展，不能代替本项目的重启恢复；首版保留其配置，业务恢复由 Repository 和 EntryAbility 初始化流程完成。

## 13. 分阶段开发、验证与 Git 计划

用户已确认技术方案。每个模块完成后先验证，再提交该模块；用户已进一步授权立即推送现有提交，后续模块通过后自动执行 `git add`、`git commit` 和 `git push`，推送至当前项目 origin。

| 阶段 | 交付内容 | 必要验收 | 计划 Commit |
| --- | --- | --- | --- |
| M0（本阶段） | 工程检查、基线构建、完整设计与项目记忆 | 读取配置；原模板 ArkTS/HAP 编译 | 本阶段不初始化/提交代码，待方案确认 |
| M1 | 初始化本地 Git、保留模板基线；业务编码前形成软件需求说明书；领域模型、输入校验、规则引擎 | 编译通过；颜色、重量边界、多条件、优先级、默认与非法输入测试实际运行 | `chore: 建立工程基线与开发文档`；`feat: 实现分拣模型与规则引擎` |
| M2 | 数据库、配置与规则仓储、事务检查点 | 编译；设备上验证保存/重启、回滚、重复提交、损坏 DTO 处理 | `feat: 实现本地存储与运行恢复` |
| M3 | Controller、设备联锁、货物生成与仿真状态机 | 编译；固定时钟测试、工位事件一次性、间距、暂停/调速/停止 | `feat: 实现分拣仿真与设备联锁` |
| M4 | Canvas 场景与运行总览 | 编译；设备操作、位置一致性、切页/横竖屏、生命周期订阅清理 | `feat: 实现动态分拣总览与等距场景` |
| M5 | 设备管理、规则编辑、仿真设置、故障闭环 | 编译；各表单保存生效、规则版本隔离、三类故障与多故障恢复 | `feat: 完成设备规则与故障交互` |
| M6 | 统计与日志、分页筛选、真实图表 | 编译；计数一致性、幂等恢复、空态/异常态、分页与时间筛选 | `feat: 实现运行统计与日志查询` |
| M7 | 全流程联调、性能与重启回归、按实现核对需求说明书、README/报告素材 | 完整编译与业务测试；真实运行录屏；正常/边界/异常证据 | `test: 完成分拣系统回归与交付文档` |

提交规则：

- 首次建立仓库前读取 `.gitignore` 并排除构建缓存、依赖、IDE 个人配置、临时目录和本地签名材料；保留必要源码、资源、锁文件和文档。
- Git 提交身份已按用户明确提供的姓名和已验证邮箱配置在当前仓库，后续沿用，不修改全局身份。
- 先提交模板/文档基线，后按模块形成可核查的实际贡献。使用明确路径 `git add <本模块文件>`，检查暂存差异后提交，不自动夹带无关修改。
- 单元测试、设备测试、编译分别记录。编译通过不代表业务测试通过；必要测试未运行或失败时不将模块标为验收通过，不提交“通过”记录。
- 存储、生命周期与 UI 模块需要模拟器/设备。若无法运行必要测试，说明具体阻碍并保持模块待验收。
- 每次提交后报告简短哈希、验证命令与结果，并在模块通过后推送 GitHub。合并、强推和发布仍需用户明确要求。

### 13.1 最小业务测试矩阵

| 类别 | 输入/前置条件 | 预期结果 |
| --- | --- | --- |
| 正常 | 红色 6000g，示例规则全部启用 | 锁定优先级 1，实际到达 A，计数一次 |
| 边界 | 红色 4999/5000/5001g | 分别 B/B/A |
| 正常 | 蓝色；有效其他颜色 | 分别 C/待处理 |
| 多条件 | ALL 与 ANY 使用相同两条件 | 按全部/任一成立得到不同结果 |
| 优先级 | 多规则同时命中；修改排序 | 仅采用最高优先级，排序影响后续识别 |
| 异常 | 重量为负、NaN、超范围、规则条件为空 | 阻止保存/生成，明确错误 |
| 异常 | 颜色传感器故障但源属性已知 | 不使用源属性完成识别，不默认放行 |
| 故障 | 堵塞/机构故障，解除其中一个，另一个仍活动 | 位置冻结，仍禁止继续 |
| 恢复 | 全部故障解除并确认 | 回到暂停，点击继续后恢复，计数无重复 |
| 状态 | 反复暂停、继续、停止、调速与切页 | 位置/时间一致，无重复计时器/订阅 |
| 版本 | 货物决策完成后修改/删除命中规则 | 在途结果保持原决策，新货采用新版本 |
| 持久化 | 保存规则与配置后关闭重开 | 恢复配置、在途检查点、历史及活动故障 |
| 幂等 | 完成事务后重启，再重复提交同一事件 | 结果和日志不重复，统计一致 |
| 存储异常 | 注入写入失败、无效 DTO 或未知 schema | 暂停/拒绝恢复，保留原数据，不静默重置 |
| 容量 | 满 32 件、入口无间距、生成过快 | 拒绝/延迟放行，有可见反馈，不重叠 |

这些是待实现的测试计划，不是已执行结果。最终测试记录必须填写实际结果及可核查日志/截图。

## 14. 风险与处理

| 风险 | 处理与验收条件 |
| --- | --- |
| SDK 声明存在但重载/ArkTS 限制导致新增代码编译失败 | 沿用现有模型与 V1 状态管理，分模块使用本机编译器检查；不通过升级 SDK 回避 |
| 设备目标可能随模拟器重启变化 | M1—M4 已在 API 17 模拟器验证；每次设备检查前重新运行 hdc list targets |
| 签名配置为空 | 设备调试阶段使用 DevEco 的本地签名流程；不将证书、密码写入源码或提交 |
| Git 提交或推送夹带无关内容 | 已建立仓库和本地身份；沿用用户授权，在模块验证后显式暂存相关路径并推送 |
| 动画与业务逻辑漂移 | 固定步进、单一状态、渲染只读；用同一货物 ID 对照场景、识别详情、日志与统计 |
| 页面退出留下定时器/帧回调 | Controller 与页面渲染分别管理生命周期，失效标记与解除订阅验证 |
| 在途货物受规则热更新影响 | 识别成功时锁定版本与条件摘要；历史和在途决策不重新解释 |
| 故障解除误启动或传感器失效被当成默认分拣 | 解除/确认/继续三步；无效读数阻断；多个故障合并校验 |
| 崩溃后重复计数/部分写入 | 终结结果、事件与检查点同一事务，唯一键与幂等重试 |
| Canvas 绘制复杂、手机布局拥挤 | 先画清楚设备/路线与状态，再增加光影；窄屏单列，帧数据与业务面板分离 |
| 统计指标缺乏依据 | 以到达事件计算，不放预设曲线；未建立独立真值前使用“分拣成功率” |
| 独立开发范围过大 | 保留单线、五页面与扁平规则；逐模块验收，完整业务优先于复杂特效 |

## 15. 整体验收演示

保存示例规则 → 手动生成红色 6000g、红色 5000g、蓝色和其他颜色货物 → 启动并观察识别信息、A/B/C/待处理分流 → 调速与暂停/继续 → 运行中修改规则并验证新旧货物版本差异 → 注入三种设备故障并分别解除、确认、恢复 → 查看真实统计与日志 → 关闭重启并核对配置、历史、故障和在途暂停恢复。

这一流程通过后，再整理真实运行截图、录屏、需求文档与个人 Git 提交证据，用于期末报告；不将效果图或模拟测试预期作为实际运行结果。

## 16. M2 已落地的接口和接入边界

- `StorageService.open(context, databaseName?)` 初始化数据库、默认配置/规则并提供 `rules/configurations/runtime/logs` 仓储及 `recovery` 结果。默认数据只在完全空库建立；已有历史但配置缺失时拒绝用默认数据覆盖。
- `RuleRepository.load/loadVersion/saveVersion` 保留不可变历史；保存版本必须为当前最大版本加一。
- `ConfigurationRepository.load/save` 保存带 revision 的完整配置；已有检查点时通过 `RuntimeTransition.configuration` 与新现场一起保存。
- `RuntimeRepository.beginSession` 创建持久化自增会话 ID；`commitTransition(RuntimeTransition)` 事务保存检查点、事件、终结货物和可选配置，返回 true 表示新提交，false 表示完全相同的幂等重试。
- `RuntimeTransition` 包含 `checkpoint/events/results/configuration`。检查点增加 `configurationRevision`；现场 revision、事件序列、配置引用必须一致。
- `RuntimeRepository.restore` 返回 EMPTY、RESTORED 或 RECOVERY_REQUIRED，恢复不修改保存的原始检查点。错误数据不自动清空；成功恢复时重建对象方法并归一为暂停/故障和停止驱动。
- `RuntimeRepository.statistics` 读取按出口/终结状态聚合的计数、工艺时间和近 7 个本地日历日的结果时间桶；`LogRepository.query` 提供时间、货物、会话、级别、类型筛选及最新优先复合游标分页。
- `PreferencesStore` 保存界面偏好并等待 flush。建表版本为 1，禁用数据库自动重建；未来迁移必须显式实现并测试，不降低或重置未知版本。
- `EntryAbility` 已调用真实存储初始化并记录结果；仿真运行状态、后台暂停、两秒周期保存和用户恢复操作将在 M3 Controller/M4 页面接入，M2 没有假造这些未实现行为。
- 模拟器数据库测试使用当前顶层 UIAbility 的 Context；ApplicationContext 不作为本机 RDB 设备测试上下文。

### 16.1 M3 已落地的控制接口

- `SortingLineController.execute` 串行处理启停、上料、模式与速度、设备故障等命令；`snapshot/subscribe` 向后续页面提供隔离的现场快照。
- `SimulationEngine.step` 使用 20ms 固定步长更新货物、识别和分流状态；识别及终结事件经 `RuntimeTransition` 与检查点原子保存。
- `setBackground` 暂停并保存现场；写入失败冻结运行并保留待重试事务。`RuntimeOwner` 串行管理控制器创建和关闭。
- 恢复时未决策货物清除旧测量和采样计时，已锁定的规则决策保留。M3 验证结果见 `docs/TEST_RECORDS.md`；页面与 Canvas 由 M4 开始接入。

### 16.2 M4 已落地的总览与渲染接口

- `pages/Index.ets` 保留原入口，挂载五个页面。页面通过 `AppRuntime.get()` 获取应用级控制器，订阅隔离快照，销毁时退订；不会在页面内重复建立存储连接。
- `ConveyorScene` 接收 `state: SimulationState`、`selectedCargoId: string` 与 `onCargoSelected(id)`。主线、识别工位、分流和四条支路共用 `LineGeometry.point`，货物位置由真实路线与距离决定；Canvas 只负责投影、绘制和点击命中。
- 总览命令调用现有 `execute(LineCommand)`，覆盖启停、暂停/继续、上料、速度及保存重试；已有故障提供解除原因和报警确认按钮。M5 的设备页补充了故障注入、原因解除、报警确认和设备参数操作。
- 货物详情使用测量与决策快照，分别显示计划出口和实际出口。未识别、未命中、尚未到达等状态明确区分；完成后由最近记录展示真实到达结果。
- `RuntimeRepository.recentCompleted(limit = 10): Promise<Cargo[]>` 只查已提交完成结果，按完成时间与货物 ID 倒序，限制 1—50 条并校验记录字段一致性；取消或在途货物不会进入最近完成列表。
- `ControllerStorage.loadOverview()` 返回 `OverviewHistory`（`recentResults`、`statistics`）；`SortingLineController.loadOverview()` 在现有串行队列内调用。页面在事件序列变化时查询历史，普通位置变化不查询数据库。
- 规则摘要从当前真实规则版本提取前三条启用规则，显示优先级、名称、ALL/ANY 条件和出口，额外启用规则显示数量；默认出口独立显示。运行时长读取 `elapsedRunMs`，表示仿真工艺时间。
- 当前为最大宽度 720vp 的竖屏单列滚动布局；M7 已逐页检查总览、设备、规则、统计与日志、仿真设置五页，横屏/宽屏不属于本次交付范围。真机签名/运行尚未验证，32 件货物 UI 帧率也未测得；完整验证与证据见 `docs/TEST_RECORDS.md`。

### 16.3 M5 已落地的设备、规则与仿真页面

- `DevicesPage`、`RulesPage`、`SimulationSettingsPage` 均通过 `AppRuntime.get()` 使用同一应用级 Controller，订阅页面快照并在离开时释放订阅。
- 设备页支持编辑最小间距与分流动作时间、启停传感器及三类故障的注入/原因解除/报警确认。故障解除、报警确认和手动继续仍是分离操作，Controller 负责联锁。
- 规则页先复制规则集作为草稿，由 `RuleEngine.validate` 校验后调用 `saveRules` 写入新版本；优先级移动同步调整数组顺序并重排为 1..N。试算直接对草稿调用纯逻辑 `RuleEngine.evaluate`，不经 Controller 或存储。
- 设置页编辑模式、自动上料、速度、生成间隔和最大在途量；设备/仿真数值共用 `SET_CONFIGURATION`，由 Controller 校验后和现场检查点原子保存。修改仅允许在暂停/停止且分流机构空闲时执行。
- `AppRuntime` 统一管理页面共用的 `PreferencesStore` 实例，提供读取、保存和订阅通知；设置页保存 `showCargoLabels`，总览将其传入 `ConveyorScene`，控制工位/出口标签显隐。
- API 17 模拟器 UI、真实数据库联调和设备重启恢复于 2026-12-15 实际验收；本地 Hypium 82/82，设备测试 115/115。详细记录见 `docs/TEST_RECORDS.md`。

### 16.4 M6 已落地的统计与日志页面

- `StatisticsPage` 通过 `AppRuntime` 取得同一 Controller；在页面可见期间订阅事件序列，事件提交后刷新统计和当前日志筛选，退出页面时释放订阅。分页与筛选查询经 Controller 串行队列进入共享 RDB。
- 累计指标来自 `cargo_results` 与 `sessions`，展示 A/B/C、待处理、失败、取消、在途数量、分拣成功率、累计运行时长和按运行时长折算的吞吐。取消记录不计入成功率分母。
- 七日图按设备本地日历日汇总已完成分拣、待处理、失败和取消记录。查询仅聚合近七天的终结结果，不读取在途货物作为产量。
- 日志支持时间范围、事件类型、级别及货物编号筛选；列表按时间倒序显示，使用时间戳与日志 ID 组成游标加载较早记录。Controller 复制筛选参数后再排队，避免 UI 后续编辑改变正在执行的查询条件。
- API 17 模拟器已核对累计结果 A=4、B=0、C=1、完成总数 5；七日图显示 12 月 11 日 3 件、12 月 12 日 2 件；实际筛选分拣完成事件及今天的日志均正确更新列表。设备测试 116/116 通过。

### 16.5 最终修复与验证边界（2026-12-15）

- 实际源码落地在 `entry/src/main/ets/`：`pages/` 含 `Index` 页面入口以及运行总览、设备管理、分拣规则、统计与日志、仿真设置五个业务页面；`components/ConveyorScene.ets` 实现输送场景；另有 `models/`、`services/`、`storage/`、`common/`。早期规划目录仅作为方案，不代表当前源码位置。
- 规则草稿复制时按持久化优先级排序，移动和删除操作同时维护数组顺序及连续优先级；重量输入忽略空白值，试算重量使用 API 17 声明的 `InputType.NUMBER_DECIMAL`，并由 `InputValidator.weightFromKilograms` 校验。
- 规则试算只以同一时间戳构造测量并调用 `RuleEngine.evaluate`；结果状态、规则名、条件摘要/原因和预计出口在页面显示。代码路径不调用 Controller 或仓储。
- `ConveyorScene.showLabels` 只控制工位与出口文字，开关前后工位图形保持一致。仿真设置页的 `showCargoLabels` 经 AppRuntime 管理的 PreferencesStore 保存，Overview 订阅并传入场景。模拟器实测关闭后总览标签即时隐藏，强制停止/重启后仍保持关闭；再恢复为原值开启并再次重启后保持开启。
- 最新应用 HAP 和设备测试 HAP 均编译通过；本地 Hypium 91/91，最终 API 17 模拟器设备测试 125/125，Failure/Error/Ignore 均为 0。UI 检查实际覆盖规则上移/下移、红/蓝命中和黄/其他默认待处理试算。详情见 `docs/TEST_RECORDS.md`。
