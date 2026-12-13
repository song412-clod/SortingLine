# 智能分拣线控制与仿真系统

HarmonyOS 期末个人项目。使用 ArkTS + ArkUI，基于 HarmonyOS 5.0.5（API 17）Stage 单 entry 工程，模拟货物识别、规则判断、输送分流、设备故障、统计和本地恢复。

## 当前进度

- M0：工程分析、需求及技术设计完成，模板基线编译通过。
- M1：货物/设备/故障/现场数据模型、重量输入校验、规则引擎完成；35 条测试在 SDK Previewer 和 API 17 模拟器分别全部通过，应用与设备测试 HAP 编译通过。
- M2：RDB 初始化、版本检查、规则/配置仓储、事务检查点、日志分页、统计读取、界面偏好与恢复服务完成；累计 70 条设备测试全部通过，另验证跨进程恢复。
- M3：运行控制器、固定步进仿真、传感器识别、设备故障联锁及数据库联调完成；累计 112 条设备测试通过，另验证跨进程恢复。
- M4—M7：等距动画、五个业务页面、故障交互、统计图表与交付材料待实现。

当前应用界面仍是工程模板；应用启动已初始化并持有运行控制器，但页面尚未接入业务操作和分拣动画，尚无分拣场景运行截图和录屏。

API 17 模拟器已完成应用安装、启动、模板点击反馈与进程重启验证。设备测试入口在 `entry/src/ohosTest/ets/test/List.test.ets`，复用本地逻辑测试并运行设备数据库测试；完整结果见测试记录。

## 已实现的规则逻辑

- 颜色 EQ/NE、整数克重量 EQ/NE/GT/GE/LT/LE，ALL/ANY，1—4 个条件。
- 启用规则按优先级求值，第一条命中生效；无命中进入待处理区。
- 默认示例：红色且 >5000g → A；红色 → B；蓝色 → C；其余 → 待处理区。
- 无效/故障/过期测量阻断求值；规则校验拒绝矛盾条件、非法参数和重复优先级。
- 决策保存规则版本、名称与条件摘要，后续规则变更不改写既有决策。

## 本地保存与恢复

- 业务数据使用系统 ArkData RDB，界面偏好使用 Preferences；生产数据库为 `sorting_line.db`。
- 规则版本不可覆盖；已有现场时，设备/仿真配置必须与新检查点原子保存。
- 货物终结结果、日志、故障、运行检查点在同一事务保存；写入失败回滚，重试不会重复计数。
- JSON 逐字段校验并重建领域实例；不支持的数据库版本和损坏数据被保留并报告。
- 恢复后保持暂停或故障，关闭驱动、清除过期传感器读数，保留已锁定的货物决策。
- M3 货物识别、规则决策、分流放行及完成记录由业务状态机驱动；运行状态、结果和事件按仓储事务保存。
- 后台、故障和保存失败时冻结业务；恢复或保存重试成功后需要手动继续。
- M2 设备测试使用独立测试数据库；跨进程验证分两次启动执行，分别保存和恢复，检查完成后清理测试数据。

## 开发环境与运行

- DevEco Studio 5.0.13.240，HarmonyOS SDK 5.0.5 / API 17。
- 单 `entry` Stage 工程，生产依赖为空；Hypium 1.0.21、Hamock 1.0.0 用于测试。
- 使用 DevEco Studio 打开项目根目录并同步依赖，选择 API 17 或兼容运行设备后运行 entry。设备安装调试需配置相应本地签名。
- 本机可重复使用的完整编译命令记录于 `CODEX_PROJECT_MEMORY.md`；测试使用相同 Hvigor 参数，将 `assembleHap` 替换为 `test`。
- 测试结果：`entry/.test/default/intermediates/test/coverage_data/test_result.txt`。

## 文档与源码

- [需求说明书](docs/REQUIREMENTS.md)
- [技术方案与阶段计划](docs/TECHNICAL_DESIGN.md)
- [实际测试记录](docs/TEST_RECORDS.md)
- 领域模型：`entry/src/main/ets/models/`
- 规则引擎：`entry/src/main/ets/services/RuleEngine.ets`
- 输入校验：`entry/src/main/ets/common/InputValidator.ets`
- 单元测试：`entry/src/test/`
- 存储服务与仓储：`entry/src/main/ets/services/StorageService.ets`、`entry/src/main/ets/storage/`
- 数据库与跨进程测试：`entry/src/ohosTest/ets/test/Storage.test.ets`、`RestartRecovery.test.ets`

各模块通过编译和必要测试后形成独立 Git Commit。后续补充真实界面截图、操作录屏、恢复验证及最终个人贡献证据。
