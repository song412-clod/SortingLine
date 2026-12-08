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

本阶段没有真机/模拟器安装运行记录；页面仍为工程模板。SDK Previewer 纯逻辑测试不能代替后续存储、生命周期、动画和 UI 的设备验证。
