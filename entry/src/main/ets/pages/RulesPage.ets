import { CargoMeasurement } from '../models/Cargo';
import { CargoColor, CompareOperator, ConditionField, DecisionStatus, ExitId, MatchMode } from '../models/Enums';
import { CommandResult } from '../models/LineCommand';
import { RuleDecision } from '../models/RuleDecision';
import { RuleCondition, RuleSet, SortingRule } from '../models/SortingRule';
import { AppRuntime } from '../services/AppRuntime';
import { RuleDraftOperations } from '../services/RuleDraftOperations';
import { ControllerSnapshot, SortingLineController, StateSubscription } from '../services/SortingLineController';
import { RuleEngine } from '../services/RuleEngine';
import { ValidationIssue, ValidationResult, ValidationSeverity } from '../common/Validation';
import { InputValidator } from '../common/InputValidator';

function cloneRules(source: RuleSet): RuleSet {
  const result = new RuleSet();
  result.version = source.version;
  result.defaultExit = source.defaultExit;
  result.updatedAtMs = source.updatedAtMs;
  result.rules = source.rules.map((item: SortingRule): SortingRule => {
    const rule = new SortingRule();
    rule.id = item.id; rule.name = item.name; rule.enabled = item.enabled;
    rule.priority = item.priority; rule.matchMode = item.matchMode; rule.targetExit = item.targetExit;
    rule.conditions = item.conditions.map((sourceCondition: RuleCondition): RuleCondition => {
      const condition = new RuleCondition();
      condition.field = sourceCondition.field; condition.operator = sourceCondition.operator;
      condition.colorValue = sourceCondition.colorValue; condition.weightGrams = sourceCondition.weightGrams;
      return condition;
    });
    return rule;
  });
  // Older persisted versions may have a valid priority field but array order
  // from an earlier UI edit. Render them in the engine's priority order.
  RuleDraftOperations.orderByPriority(result.rules);
  return result;
}

@Component
export struct RulesPage {
  @State private draft: RuleSet = new RuleSet();
  @State private loaded: boolean = false;
  @State private saving: boolean = false;
  @State private notice: string = '';
  @State private issues: ValidationIssue[] = [];
  @State private trialColor: CargoColor = CargoColor.RED;
  @State private trialWeightText: string = '6';
  @State private trialReady: boolean = false;
  @State private trialMessage: string = '';
  @State private trialDecision: RuleDecision = new RuleDecision();

  private controller: SortingLineController | null = null;
  private subscription: StateSubscription | null = null;
  private generation: number = 0;
  private loadedVersion: number = -1;

  aboutToAppear(): void {
    const generation = ++this.generation;
    AppRuntime.get().then((controller: SortingLineController): void => {
      if (generation !== this.generation) { return; }
      this.controller = controller;
      this.subscription = controller.subscribe((snapshot: ControllerSnapshot): void => {
        if (generation !== this.generation || snapshot.rules.version === this.loadedVersion) { return; }
        this.draft = cloneRules(snapshot.rules);
        this.loadedVersion = snapshot.rules.version;
        this.loaded = true;
        this.issues = RuleEngine.validate(this.draft).issues;
      });
    }).catch((error: Error): void => { this.notice = `规则加载失败：${error.message}`; });
  }

  aboutToDisappear(): void {
    this.generation++;
    if (this.subscription !== null) { this.subscription.dispose(); this.subscription = null; }
    this.controller = null;
  }

  private updateRule(index: number, action: (rule: SortingRule) => void): void {
    const next = cloneRules(this.draft);
    action(next.rules[index]);
    this.draft = next;
    this.issues = RuleEngine.validate(next).issues;
    this.clearTrial();
  }

  private updateCondition(ruleIndex: number, conditionIndex: number, action: (condition: RuleCondition) => void): void {
    const next = cloneRules(this.draft);
    action(next.rules[ruleIndex].conditions[conditionIndex]);
    this.draft = next;
    this.issues = RuleEngine.validate(next).issues;
    this.clearTrial();
  }

  private moveRule(index: number, delta: number): void {
    const next = cloneRules(this.draft);
    if (!RuleDraftOperations.move(next.rules, index, delta)) { return; }
    this.draft = next;
    this.issues = RuleEngine.validate(next).issues;
    this.clearTrial();
  }

  private addRule(): void {
    if (this.draft.rules.length >= 50) { this.notice = '规则数量已达到 50 条上限'; return; }
    const next = cloneRules(this.draft);
    const rule = new SortingRule();
    rule.id = `rule-${Date.now()}`;
    rule.name = '新分拣规则';
    rule.priority = next.rules.length + 1;
    rule.conditions = [RuleCondition.color(CargoColor.YELLOW)];
    rule.targetExit = ExitId.PENDING;
    next.rules.push(rule);
    this.draft = next;
    this.issues = RuleEngine.validate(next).issues;
    this.clearTrial();
    this.notice = '已添加规则草稿';
  }

  private removeRule(index: number): void {
    const next = cloneRules(this.draft);
    if (!RuleDraftOperations.remove(next.rules, index)) { return; }
    this.draft = next;
    this.issues = RuleEngine.validate(next).issues;
    this.clearTrial();
  }

  private addCondition(ruleIndex: number): void {
    const next = cloneRules(this.draft);
    const conditions = next.rules[ruleIndex].conditions;
    if (conditions.length >= 4) { this.notice = '每条规则最多 4 个条件'; return; }
    conditions.push(RuleCondition.weight(CompareOperator.GT, 5000));
    this.draft = next;
    this.issues = RuleEngine.validate(next).issues;
    this.clearTrial();
  }

  private removeCondition(ruleIndex: number, conditionIndex: number): void {
    const next = cloneRules(this.draft);
    if (next.rules[ruleIndex].conditions.length <= 1) { return; }
    next.rules[ruleIndex].conditions.splice(conditionIndex, 1);
    this.draft = next;
    this.issues = RuleEngine.validate(next).issues;
    this.clearTrial();
  }

  private nextExit(exit: ExitId): ExitId {
    if (exit === ExitId.A) { return ExitId.B; }
    if (exit === ExitId.B) { return ExitId.C; }
    if (exit === ExitId.C) { return ExitId.PENDING; }
    return ExitId.A;
  }

  private exitLabel(exit: ExitId): string { return exit === ExitId.PENDING ? '待处理区' : `${exit} 出口`; }

  private cycleCondition(ruleIndex: number, conditionIndex: number): void {
    this.updateCondition(ruleIndex, conditionIndex, (condition: RuleCondition): void => {
      if (condition.field === ConditionField.COLOR) {
        condition.field = ConditionField.WEIGHT;
        condition.operator = CompareOperator.GT;
        condition.weightGrams = 5000;
      } else {
        condition.field = ConditionField.COLOR;
        condition.operator = CompareOperator.EQ;
        condition.colorValue = CargoColor.RED;
      }
    });
  }

  private cycleOperator(ruleIndex: number, conditionIndex: number): void {
    this.updateCondition(ruleIndex, conditionIndex, (condition: RuleCondition): void => {
      if (condition.field === ConditionField.COLOR) {
        condition.operator = condition.operator === CompareOperator.EQ ? CompareOperator.NE : CompareOperator.EQ;
      } else {
        const values: CompareOperator[] = [CompareOperator.EQ, CompareOperator.NE, CompareOperator.GT,
          CompareOperator.GE, CompareOperator.LT, CompareOperator.LE];
        const current = values.indexOf(condition.operator);
        condition.operator = values[(current + 1) % values.length];
      }
    });
  }

  private cycleColor(ruleIndex: number, conditionIndex: number): void {
    this.updateCondition(ruleIndex, conditionIndex, (condition: RuleCondition): void => {
      const values: CargoColor[] = [CargoColor.RED, CargoColor.BLUE, CargoColor.YELLOW, CargoColor.OTHER];
      const current = values.indexOf(condition.colorValue);
      condition.colorValue = values[(current + 1) % values.length];
    });
  }

  private colorLabel(color: CargoColor): string {
    if (color === CargoColor.RED) { return '红色'; }
    if (color === CargoColor.BLUE) { return '蓝色'; }
    if (color === CargoColor.YELLOW) { return '黄色'; }
    return '其他';
  }

  private async save(): Promise<void> {
    const controller = this.controller;
    const validation: ValidationResult = RuleEngine.validate(this.draft);
    this.issues = validation.issues;
    if (!validation.isValid) { this.notice = '规则存在错误，请根据提示修正'; return; }
    if (controller === null || this.saving) { return; }
    const next = cloneRules(this.draft);
    next.version = this.loadedVersion + 1;
    next.updatedAtMs = Date.now();
    this.saving = true;
    try {
      const result: CommandResult = await controller.saveRules(next);
      this.notice = result.message;
      if (result.accepted) {
        this.loadedVersion = next.version;
        this.draft = cloneRules(next);
        this.clearTrial();
      }
    } catch (error) { this.notice = `保存失败：${(error as Error).message}`; }
    finally { this.saving = false; }
  }

  private clearTrial(): void {
    this.trialReady = false;
    this.trialMessage = '';
  }

  private runTrial(): void {
    const parsed = InputValidator.weightFromKilograms(this.trialWeightText);
    if (!parsed.valid) {
      this.trialReady = false;
      this.trialMessage = parsed.message;
      return;
    }
    const nowMs = Date.now();
    const measurement = CargoMeasurement.valid(this.trialColor, parsed.grams, nowMs);
    // Evaluate the current draft directly. This path has no controller or storage dependency.
    this.trialDecision = RuleEngine.evaluate(measurement, this.draft, nowMs);
    this.trialReady = true;
    this.trialMessage = '';
  }

  private trialStatusLabel(): string {
    if (this.trialDecision.status === DecisionStatus.MATCHED) { return '命中规则'; }
    if (this.trialDecision.status === DecisionStatus.DEFAULT) { return '默认待处理'; }
    return '规则无效阻断';
  }

  private trialExitLabel(): string {
    return this.trialDecision.targetExit === ExitId.NONE ? '无出口（已阻断）' : this.exitLabel(this.trialDecision.targetExit);
  }

  private formatCondition(condition: RuleCondition): string {
    const field = condition.field === ConditionField.COLOR ? '颜色' : '重量';
    const operator = condition.operator === CompareOperator.EQ ? '=' : condition.operator === CompareOperator.NE ? '≠' :
      condition.operator === CompareOperator.GT ? '>' : condition.operator === CompareOperator.GE ? '≥' :
        condition.operator === CompareOperator.LT ? '<' : '≤';
    const value = condition.field === ConditionField.COLOR ? this.colorLabel(condition.colorValue) :
      `${condition.weightGrams}g`;
    return `${field} ${operator} ${value}`;
  }

  build() {
    Scroll() {
      Column({ space: 14 }) {
        Column({ space: 5 }) {
          Text('分拣规则').fontSize(24).fontWeight(FontWeight.Bold).fontColor('#F2F7FF');
          Text(`编辑规则版本 ${this.loadedVersion}，保存后生成新版本`).fontSize(12).fontColor('#8197B5');
        }.width('100%').alignItems(HorizontalAlign.Start);

        if (this.loaded) {
          ForEach(this.draft.rules, (rule: SortingRule, index: number) => {
            Column({ space: 10 }) {
              Row({ space: 8 }) {
                Text(`优先级 ${rule.priority}`).fontSize(12).fontColor('#8CC3FF');
                TextInput({ text: rule.name, placeholder: '规则名称' }).id(`rules-name-${rule.id}`)
                  .fontColor('#F0F5FF').placeholderColor('#687F9B').backgroundColor('#1C2D45')
                  .layoutWeight(1).onChange((value: string): void => {
                    this.updateRule(index, (item: SortingRule): void => { item.name = value; });
                  });
              }.width('100%');
              Row({ space: 7 }) {
                Button(rule.enabled ? '已启用' : '已停用').height(34).layoutWeight(1)
                  .backgroundColor(rule.enabled ? '#1F594B' : '#36465B')
                  .onClick((): void => { this.updateRule(index, (item: SortingRule): void => { item.enabled = !item.enabled; }); });
                Button(rule.matchMode === MatchMode.ALL ? '条件全部满足' : '满足任一条件').height(34).layoutWeight(1)
                  .backgroundColor('#2B4562')
                  .onClick((): void => { this.updateRule(index, (item: SortingRule): void => {
                    item.matchMode = item.matchMode === MatchMode.ALL ? MatchMode.ANY : MatchMode.ALL;
                  }); });
                Button('出口：' + this.exitLabel(rule.targetExit)).height(34).layoutWeight(1).backgroundColor('#2B4562')
                  .onClick((): void => { this.updateRule(index, (item: SortingRule): void => {
                    item.targetExit = this.nextExit(item.targetExit);
                  }); });
              }.width('100%');
              ForEach(rule.conditions, (condition: RuleCondition, conditionIndex: number) => {
                Row({ space: 6 }) {
                  Button(condition.field === ConditionField.COLOR ? '颜色条件' : '重量条件').height(34).fontSize(11)
                    .backgroundColor('#293E54').onClick((): void => { this.cycleCondition(index, conditionIndex); });
                  Button(condition.operator === CompareOperator.EQ ? '=' : condition.operator === CompareOperator.NE ? '≠' :
                    condition.operator === CompareOperator.GT ? '>' : condition.operator === CompareOperator.GE ? '≥' :
                      condition.operator === CompareOperator.LT ? '<' : '≤').height(34).width(48)
                    .backgroundColor('#293E54').onClick((): void => { this.cycleOperator(index, conditionIndex); });
                  if (condition.field === ConditionField.COLOR) {
                    Button(this.colorLabel(condition.colorValue)).height(34).layoutWeight(1).backgroundColor('#293E54')
                      .onClick((): void => { this.cycleColor(index, conditionIndex); });
                  } else {
                    TextInput({ text: `${condition.weightGrams}`, placeholder: '克' }).id(`rules-weight-${rule.id}-${conditionIndex}`)
                      .type(InputType.Number).fontColor('#F0F5FF').placeholderColor('#687F9B').backgroundColor('#1C2D45')
                      .layoutWeight(1).onChange((value: string): void => {
                        const grams = RuleDraftOperations.parseWeightInput(value);
                        if (grams !== null) {
                          this.updateCondition(index, conditionIndex, (item: RuleCondition): void => { item.weightGrams = grams; });
                        }
                      });
                  }
                  Button('−').height(34).width(42).backgroundColor('#4B343B')
                    .enabled(rule.conditions.length > 1).onClick((): void => { this.removeCondition(index, conditionIndex); });
                }.width('100%');
              }, (_condition: RuleCondition, conditionIndex: number) => `${rule.id}-condition-${conditionIndex}`);
              Row({ space: 8 }) {
                Button('添加条件').layoutWeight(1).height(34).backgroundColor('#2B5F91')
                  .enabled(rule.conditions.length < 4).onClick((): void => { this.addCondition(index); });
                Button('优先级上移').layoutWeight(1).height(34).backgroundColor('#293E54')
                  .enabled(index > 0).onClick((): void => { this.moveRule(index, -1); });
                Button('下移').layoutWeight(1).height(34).backgroundColor('#293E54')
                  .enabled(index < this.draft.rules.length - 1).onClick((): void => { this.moveRule(index, 1); });
                Button('删除').height(34).backgroundColor('#5A3538')
                  .onClick((): void => { this.removeRule(index); });
              }.width('100%');
              Text(rule.conditions.map((condition: RuleCondition): string => this.formatCondition(condition)).join(
                rule.matchMode === MatchMode.ALL ? ' 且 ' : ' 或 '))
                .fontSize(11).fontColor('#91A6C1').width('100%');
            }.width('100%').padding(14).backgroundColor('#14243A').borderRadius(13);
          }, (rule: SortingRule, index: number) => `${rule.id}-${index}`);

          Button('添加规则').id('rules-add').width('100%').height(42).backgroundColor('#2B4562')
            .enabled(this.draft.rules.length < 50).onClick((): void => { this.addRule(); });
          Text('未命中规则时进入待处理区。保存会创建不可覆盖的新规则版本，已经识别的货物保留原决策。')
            .fontSize(11).fontColor('#8197B5').width('100%');
          ForEach(this.issues, (issue: ValidationIssue) => {
            Text(issue.message).id(`rules-issue-${issue.code}-${issue.field}`)
              .fontSize(11).fontColor(issue.severity === ValidationSeverity.ERROR ? '#FF9D95' : '#F0C56F')
              .width('100%').padding({ left: 10, right: 10, top: 7, bottom: 7 }).backgroundColor('#332F35').borderRadius(8);
          }, (issue: ValidationIssue) => `${issue.code}-${issue.field}`);
          Button(this.saving ? '保存中…' : '保存新版本').id('rules-save').width('100%').height(46)
            .backgroundColor('#2B6E9F').enabled(this.loaded && !this.saving)
            .onClick((): void => { this.save(); });

          Column({ space: 11 }) {
            Text('规则试算').fontSize(17).fontWeight(FontWeight.Bold).fontColor('#EDF4FF');
            Text('使用当前页面草稿即时计算，不保存、不计入产量，也不影响在途货物。')
              .fontSize(11).fontColor('#91A6C1').width('100%');
            Row({ space: 7 }) {
              Button('红').id('rules-trial-color-red').layoutWeight(1).height(36)
                .fontColor(this.trialColor === CargoColor.RED ? '#FFFFFF' : '#AFBED2')
                .backgroundColor(this.trialColor === CargoColor.RED ? '#A54849' : '#1C2D45')
                .onClick((): void => { this.trialColor = CargoColor.RED; this.clearTrial(); });
              Button('蓝').id('rules-trial-color-blue').layoutWeight(1).height(36)
                .fontColor(this.trialColor === CargoColor.BLUE ? '#FFFFFF' : '#AFBED2')
                .backgroundColor(this.trialColor === CargoColor.BLUE ? '#326D9A' : '#1C2D45')
                .onClick((): void => { this.trialColor = CargoColor.BLUE; this.clearTrial(); });
              Button('黄').id('rules-trial-color-yellow').layoutWeight(1).height(36)
                .fontColor(this.trialColor === CargoColor.YELLOW ? '#FFFFFF' : '#AFBED2')
                .backgroundColor(this.trialColor === CargoColor.YELLOW ? '#927333' : '#1C2D45')
                .onClick((): void => { this.trialColor = CargoColor.YELLOW; this.clearTrial(); });
              Button('其他').id('rules-trial-color-other').layoutWeight(1).height(36)
                .fontColor(this.trialColor === CargoColor.OTHER ? '#FFFFFF' : '#AFBED2')
                .backgroundColor(this.trialColor === CargoColor.OTHER ? '#556776' : '#1C2D45')
                .onClick((): void => { this.trialColor = CargoColor.OTHER; this.clearTrial(); });
            }.width('100%');
            Row({ space: 8 }) {
              Text('测试重量').fontSize(12).fontColor('#91A6C1');
              TextInput({ text: this.trialWeightText, placeholder: '0.001—20' }).id('rules-trial-weight')
                .type(InputType.NUMBER_DECIMAL).fontColor('#F0F5FF').placeholderColor('#687F9B').backgroundColor('#1C2D45')
                .layoutWeight(1)
                .onChange((value: string): void => { this.trialWeightText = value; this.clearTrial(); });
              Text('kg').fontSize(11).fontColor('#91A6C1');
            }.width('100%');
            Button('试算当前规则').id('rules-trial-run').width('100%').height(42).backgroundColor('#315D7B')
              .enabled(this.loaded).onClick((): void => { this.runTrial(); });
            if (this.trialMessage.length > 0) {
              Text(this.trialMessage).id('rules-trial-error').fontSize(12).fontColor('#FFB1A9').width('100%');
            }
            if (this.trialReady) {
              Column({ space: 7 }) {
                Row() {
                  Text('判定状态').fontSize(11).fontColor('#91A6C1'); Blank();
                  Text(this.trialStatusLabel()).id('rules-trial-status').fontSize(13).fontColor('#8CC3FF');
                }.width('100%');
                Row() {
                  Text('命中规则').fontSize(11).fontColor('#91A6C1'); Blank();
                  Text(this.trialDecision.ruleNameSnapshot.length > 0 ? this.trialDecision.ruleNameSnapshot : '无')
                    .id('rules-trial-rule').fontSize(13).fontColor('#EDF4FF');
                }.width('100%');
                Text(`条件/原因：${this.trialDecision.conditionSummary || this.trialDecision.reason}`)
                  .id('rules-trial-reason').fontSize(12).fontColor('#B7CBE4').width('100%');
                Row() {
                  Text('预计出口').fontSize(11).fontColor('#91A6C1'); Blank();
                  Text(this.trialExitLabel()).id('rules-trial-exit').fontSize(13).fontColor('#71DDBD');
                }.width('100%');
              }.width('100%').padding(12).backgroundColor('#1B2D43').borderRadius(9);
            }
          }.width('100%').padding(16).backgroundColor('#14243A').borderRadius(13);
        }
        if (this.notice.length > 0) { Text(this.notice).id('rules-notice').fontSize(12).fontColor('#B7CBE4').width('100%'); }
      }.width('100%').constraintSize({ maxWidth: 720 }).padding({ left: 16, right: 16, top: 16, bottom: 24 });
    }.width('100%').height('100%').backgroundColor('#091626').scrollBar(BarState.Off);
  }
}
