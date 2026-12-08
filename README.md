# 智能分拣线控制与仿真系统

HarmonyOS 期末个人项目。使用 ArkTS + ArkUI，基于 HarmonyOS 5.0.5（API 17）Stage 单 entry 工程，模拟货物识别、规则判断、输送分流、设备故障、统计和本地恢复。

## 当前进度

- M0：工程分析、需求及技术设计完成，模板基线编译通过。
- M1：货物/设备/故障/现场数据模型、重量输入校验、规则引擎完成；35 条测试在 SDK Previewer 和 API 17 模拟器分别全部通过，应用与设备测试 HAP 编译通过。
- M2—M7：持久化、动态仿真、五个业务页面、故障交互、统计日志与交付材料待实现。

当前应用界面仍是工程模板；业务模块尚未接入页面，尚无业务运行截图和录屏。

API 17 模拟器已完成应用安装、启动、模板点击反馈与进程重启验证。设备测试入口在 `entry/src/ohosTest/ets/test/List.test.ets`，复用本地的三个业务测试套；完整结果见测试记录。

## 已实现的规则逻辑

- 颜色 EQ/NE、整数克重量 EQ/NE/GT/GE/LT/LE，ALL/ANY，1—4 个条件。
- 启用规则按优先级求值，第一条命中生效；无命中进入待处理区。
- 默认示例：红色且 >5000g → A；红色 → B；蓝色 → C；其余 → 待处理区。
- 无效/故障/过期测量阻断求值；规则校验拒绝矛盾条件、非法参数和重复优先级。
- 决策保存规则版本、名称与条件摘要，后续规则变更不改写既有决策。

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

各模块通过编译和必要测试后形成独立 Git Commit。后续补充真实界面截图、操作录屏、恢复验证及最终个人贡献证据。
