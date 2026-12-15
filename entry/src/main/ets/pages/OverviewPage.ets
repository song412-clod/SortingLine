import { systemDateTime } from '@kit.BasicServicesKit';
import { InputValidator } from '../common/InputValidator';
import { ConveyorScene } from '../components/ConveyorScene';
import { Cargo } from '../models/Cargo';
import { DeviceFault } from '../models/DeviceFault';
import { CargoColor, CargoStage, CompareOperator, ConditionField, DecisionStatus, ExitId, LineStatus, MatchMode,
  MeasurementStatus } from '../models/Enums';
import { CommandType, LineCommand } from '../models/LineCommand';
import { SimulationState } from '../models/SimulationState';
import { SortingRule } from '../models/SortingRule';
import { StatisticsSnapshot } from '../models/Statistics';
import { AppRuntime, UiPreferencesSubscription } from '../services/AppRuntime';
import { OverviewHistory } from '../services/ControllerStorage';
import { ControllerSnapshot, SortingLineController, StateSubscription } from '../services/SortingLineController';
import { UiPreferences } from '../storage/PreferencesStore';

@Component
export struct OverviewPage {
  @State private showSceneLabels: boolean = true;
  @State private state: SimulationState = new SimulationState();
  @State private connected: boolean = false;
  @State private storageBlocked: boolean = false;
  @State private isBackground: boolean = false;
  @State private operationPending: boolean = false;
  @State private notice: string = '';
  @State private initializationError: string = '';
  @State private historyError: string = '';
  @State private historyLoaded: boolean = false;
  @State private selectedId: string = '';
  @State private selectedCargo: Cargo = new Cargo();
  @State private hasSelectedCargo: boolean = false;
  @State private selectedColor: CargoColor = CargoColor.RED;
  @State private weightText: string = '6';
  @State private speedText: string = '600';
  @State private recentResults: Cargo[] = [];
  @State private statistics: StatisticsSnapshot = new StatisticsSnapshot();
  @State private rulesReady: boolean = false;
  @State private rulesVersion: number = 0;
  @State private visibleRules: SortingRule[] = [];
  @State private omittedRuleCount: number = 0;
  @State private defaultExit: ExitId = ExitId.PENDING;

  private controller: SortingLineController | null = null;
  private subscription: StateSubscription | null = null;
  private preferencesSubscription: UiPreferencesSubscription | null = null;
  private generation: number = 0;
  private historyRequest: number = 0;
  private lastEventSequence: number = -1;
  private detailKey: string = '';
  private lastSpeed: number = -1;
  private lastDisplayMs: number = -1;
  private lastFaultKey: string = '';
  private lastStorageError: string = '';

  aboutToAppear(): void {
    const generation = ++this.generation;
    this.initializationError = '';
    this.operationPending = false;
    this.historyLoaded = false;
    this.rulesReady = false;
    this.preferencesSubscription = AppRuntime.subscribeUiPreferences((value: UiPreferences): void => {
      if (generation === this.generation) { this.showSceneLabels = value.showCargoLabels; }
    });
    AppRuntime.loadUiPreferences().then((value: UiPreferences): void => {
      if (generation === this.generation) { this.showSceneLabels = value.showCargoLabels; }
    }).catch((_error: Error): void => {
      // Keep the scene's default visible labels if preferences cannot be read.
    });
    AppRuntime.get().then((controller: SortingLineController): void => {
      if (generation !== this.generation) { return; }
      this.controller = controller;
      this.connected = true;
      this.subscription = controller.subscribe((snapshot: ControllerSnapshot): void => {
        if (generation !== this.generation) { return; }
        this.acceptSnapshot(snapshot, generation);
      });
    }).catch((error: Error): void => {
      if (generation !== this.generation) { return; }
      this.connected = false;
      this.initializationError = `初始化失败：${error.message}。请重新启动应用。`;
    });
  }

  aboutToDisappear(): void {
    this.generation++;
    this.historyRequest++;
    if (this.subscription !== null) { this.subscription.dispose(); this.subscription = null; }
    if (this.preferencesSubscription !== null) {
      this.preferencesSubscription.dispose();
      this.preferencesSubscription = null;
    }
    this.controller = null;
    this.connected = false;
    this.operationPending = false;
    this.lastEventSequence = -1;
    this.lastSpeed = -1;
    this.lastDisplayMs = -1;
    this.lastFaultKey = '';
    this.lastStorageError = '';
  }

  private acceptSnapshot(snapshot: ControllerSnapshot, generation: number): void {
    const next = snapshot.checkpoint.stateDto;
    const now = systemDateTime.getUptime(systemDateTime.TimeType.ACTIVE, false);
    const faultKey = next.faults.map((fault: DeviceFault): string =>
      `${fault.id}:${fault.active}:${fault.acknowledged}:${fault.message}`).join('|');
    const rulesChanged = !this.rulesReady || snapshot.rules.version !== this.rulesVersion;
    // Coalesce ordinary movement only. Safety and event transitions reach the
    // view immediately; the controller remains the sole source of positions.
    const important = this.lastDisplayMs < 0 || next.eventSequence !== this.lastEventSequence ||
      next.lineStatus !== this.state.lineStatus || next.pauseReason !== this.state.pauseReason ||
      next.conveyor.motion !== this.state.conveyor.motion ||
      next.conveyor.speedMmPerSec !== this.state.conveyor.speedMmPerSec ||
      next.cargos.length !== this.state.cargos.length || faultKey !== this.lastFaultKey ||
      snapshot.storageBlocked !== this.storageBlocked || snapshot.background !== this.isBackground ||
      snapshot.lastError !== this.lastStorageError || rulesChanged;
    if (!important && now - this.lastDisplayMs < 40) { return; }
    this.lastDisplayMs = now;
    this.lastFaultKey = faultKey;
    this.lastStorageError = snapshot.lastError;
    if (next.lineStatus !== this.state.lineStatus || snapshot.background !== this.isBackground) {
      this.notice = '';
    }
    this.state = next;
    this.storageBlocked = snapshot.storageBlocked;
    this.isBackground = snapshot.background;
    if (rulesChanged) {
      const activeRules = snapshot.rules.rules.filter((rule: SortingRule): boolean => rule.enabled)
        .sort((a: SortingRule, b: SortingRule): number => a.priority - b.priority);
      this.visibleRules = activeRules.slice(0, 3);
      this.omittedRuleCount = Math.max(0, activeRules.length - this.visibleRules.length);
      this.defaultExit = snapshot.rules.defaultExit;
      this.rulesVersion = snapshot.rules.version;
      this.rulesReady = true;
    }
    if (this.lastSpeed !== this.state.conveyor.speedMmPerSec) {
      this.lastSpeed = this.state.conveyor.speedMmPerSec;
      this.speedText = `${this.lastSpeed}`;
    }
    if (snapshot.storageBlocked && snapshot.lastError.length > 0) { this.notice = snapshot.lastError; }
    this.updateSelection();
    if (this.lastEventSequence !== this.state.eventSequence) {
      this.lastEventSequence = this.state.eventSequence;
      this.refreshHistory(generation);
    }
  }

  private refreshHistory(generation: number): void {
    const controller = this.controller;
    if (controller === null) { return; }
    const request = ++this.historyRequest;
    controller.loadOverview().then((history: OverviewHistory): void => {
      if (generation !== this.generation || request !== this.historyRequest) { return; }
      this.recentResults = history.recentResults;
      this.statistics = history.statistics;
      this.historyLoaded = true;
      this.historyError = '';
    }).catch((error: Error): void => {
      if (generation !== this.generation || request !== this.historyRequest) { return; }
      this.historyError = `历史数据读取失败：${error.message}`;
    });
  }

  private updateSelection(): void {
    let selected = this.state.cargos.find((cargo: Cargo): boolean => cargo.id === this.selectedId);
    if (selected === undefined && this.state.cargos.length > 0) { selected = this.state.cargos[0]; }
    if (selected === undefined) {
      this.selectedId = '';
      this.hasSelectedCargo = false;
      this.detailKey = '';
      return;
    }
    this.selectedId = selected.id;
    const key = `${selected.id}|${selected.stage}|${selected.measurement.status}|${selected.measurement.color}|` +
      `${selected.measurement.weightGrams}|${selected.decision.status}|${selected.decision.ruleNameSnapshot}|` +
      `${selected.decision.targetExit}|${selected.actualExit}`;
    if (key !== this.detailKey || !this.hasSelectedCargo) {
      this.selectedCargo = selected;
      this.hasSelectedCargo = true;
      this.detailKey = key;
    }
  }

  private selectCargo(id: string): void {
    this.selectedId = id;
    this.updateSelection();
  }

  private async send(command: LineCommand): Promise<void> {
    const controller = this.controller;
    if (controller === null || this.operationPending) { return; }
    const generation = this.generation;
    this.operationPending = true;
    try {
      const result = await controller.execute(command);
      if (generation === this.generation) { this.notice = result.message; }
    } catch (error) {
      if (generation === this.generation) { this.notice = `操作失败：${(error as Error).message}`; }
    } finally {
      if (generation === this.generation) { this.operationPending = false; }
    }
  }

  private addCargo(): void {
    const weight = InputValidator.weightFromKilograms(this.weightText);
    if (!weight.valid) { this.notice = weight.message; return; }
    const command = new LineCommand(CommandType.ADD_CARGO);
    command.color = this.selectedColor;
    command.weightGrams = weight.grams;
    this.send(command);
  }

  private changeSpeed(): void {
    const value = this.speedText.trim();
    if (!/^\d+$/.test(value) || !InputValidator.isIntegerInRange(Number(value), 100, 2000)) {
      this.notice = '速度范围为 100—2000 mm/s';
      return;
    }
    const command = new LineCommand(CommandType.SET_SPEED);
    command.speedMmPerSec = Number(value);
    this.send(command);
  }

  private runCommand(): void {
    const command = this.state.lineStatus === LineStatus.RUNNING ? CommandType.PAUSE :
      this.state.lineStatus === LineStatus.PAUSED ? CommandType.RESUME : CommandType.START;
    this.send(new LineCommand(command));
  }

  private faultCommand(type: CommandType, faultId: string): void {
    const command = new LineCommand(type);
    command.faultId = faultId;
    this.send(command);
  }

  private runButtonLabel(): string {
    if (this.state.lineStatus === LineStatus.RUNNING) { return '暂停'; }
    if (this.state.lineStatus === LineStatus.PAUSED) { return '继续'; }
    return '启动';
  }

  private statusText(status: LineStatus): string {
    switch (status) {
      case LineStatus.IDLE: return '待启动';
      case LineStatus.RUNNING: return '运行中';
      case LineStatus.PAUSED: return '已暂停';
      case LineStatus.STOPPED: return '已停止';
      case LineStatus.FAULTED: return '故障停机';
      case LineStatus.RECOVERY_REQUIRED: return '需要恢复';
      default: return '加载中';
    }
  }

  private statusColor(): string {
    if (this.storageBlocked || this.state.lineStatus === LineStatus.FAULTED) { return '#F17A73'; }
    if (this.state.lineStatus === LineStatus.RUNNING) { return '#4DDAA9'; }
    return '#F0C56F';
  }

  private stageText(stage: CargoStage): string {
    switch (stage) {
      case CargoStage.QUEUED: return '等待输送';
      case CargoStage.CONVEYING: return '输送中';
      case CargoStage.READING: return '识别中';
      case CargoStage.IDENTIFIED: return '已识别';
      case CargoStage.DIVERTING: return '分流中';
      case CargoStage.EXITING: return '前往出口';
      case CargoStage.COMPLETED: return '已完成';
      case CargoStage.CANCELLED: return '已取消';
      default: return '异常';
    }
  }

  private colorText(color: CargoColor): string {
    switch (color) {
      case CargoColor.RED: return '红色';
      case CargoColor.BLUE: return '蓝色';
      case CargoColor.YELLOW: return '黄色';
      case CargoColor.OTHER: return '其他';
      default: return '待识别';
    }
  }

  private colorValue(color: CargoColor): string {
    switch (color) {
      case CargoColor.RED: return '#F07175';
      case CargoColor.BLUE: return '#5D9FFF';
      case CargoColor.YELLOW: return '#F1C567';
      case CargoColor.OTHER: return '#A6B4C9';
      default: return '#8695AA';
    }
  }

  private exitText(exit: ExitId): string {
    if (exit === ExitId.NONE) { return '尚未到达'; }
    if (exit === ExitId.PENDING) { return '待处理区'; }
    return `${exit} 出口`;
  }

  private ruleText(cargo: Cargo): string {
    if (cargo.decision.status === DecisionStatus.DEFAULT) { return '默认规则'; }
    if (cargo.decision.status === DecisionStatus.MATCHED) { return cargo.decision.ruleNameSnapshot; }
    if (cargo.decision.status === DecisionStatus.BLOCKED) { return '识别异常'; }
    return '待判断';
  }

  private plannedExit(cargo: Cargo): string {
    return cargo.decision.targetExit === ExitId.NONE ? '待判断' : this.exitText(cargo.decision.targetExit);
  }

  private measuredColor(cargo: Cargo): string {
    return cargo.measurement.status === MeasurementStatus.VALID ? this.colorText(cargo.measurement.color) : '待识别';
  }

  private measuredWeight(cargo: Cargo): string {
    return cargo.measurement.status === MeasurementStatus.VALID ? `${cargo.measurement.weightGrams / 1000} kg` : '待识别';
  }

  private operatorText(operator: CompareOperator): string {
    switch (operator) {
      case CompareOperator.EQ: return '=';
      case CompareOperator.NE: return '≠';
      case CompareOperator.GT: return '>';
      case CompareOperator.GE: return '≥';
      case CompareOperator.LT: return '<';
      case CompareOperator.LE: return '≤';
      default: return '?';
    }
  }

  private conditionText(rule: SortingRule): string {
    const parts: string[] = [];
    for (let i = 0; i < rule.conditions.length; i++) {
      const condition = rule.conditions[i];
      const operator = this.operatorText(condition.operator);
      if (condition.field === ConditionField.COLOR) {
        parts.push(`颜色 ${operator} ${this.colorText(condition.colorValue)}`);
      } else {
        parts.push(`重量 ${operator} ${condition.weightGrams / 1000} kg`);
      }
    }
    return parts.join(rule.matchMode === MatchMode.ALL ? ' 且 ' : ' 或 ');
  }

  private durationText(milliseconds: number): string {
    const totalSeconds = Math.floor(milliseconds / 1000);
    const hours = Math.floor(totalSeconds / 3600);
    const minutes = Math.floor((totalSeconds % 3600) / 60);
    const seconds = totalSeconds % 60;
    return `${hours < 10 ? '0' : ''}${hours}:${minutes < 10 ? '0' : ''}${minutes}:` +
      `${seconds < 10 ? '0' : ''}${seconds}`;
  }

  build() {
    Scroll() {
      Column({ space: 14 }) {
        Row() {
          Column({ space: 5 }) {
            Text('智能分拣线').fontSize(24).fontWeight(FontWeight.Bold).fontColor('#F2F7FF');
            Text('SORTING LINE  /  运行总览').fontSize(10).fontColor('#8197B5').letterSpacing(1);
          }.alignItems(HorizontalAlign.Start);
          Blank();
          Text(this.connected ? this.statusText(this.state.lineStatus) :
            (this.initializationError.length > 0 ? '连接失败' : '连接中'))
            .id('overview-status')
            .fontSize(12).fontColor(this.statusColor())
            .padding({ left: 11, right: 11, top: 6, bottom: 6 })
            .backgroundColor('#1E3447').borderRadius(20);
        }.width('100%').margin({ top: 8, bottom: 2 });

        if (this.initializationError.length > 0) {
          Text(this.initializationError).id('overview-init-error').fontSize(13).fontColor('#FFB1A9')
            .width('100%').padding(12).backgroundColor('#4A2933').borderRadius(10);
        }
        if (this.state.pauseReason.length > 0 || this.storageBlocked) {
          Row({ space: 8 }) {
            Text(this.storageBlocked ? '保存异常' : '现场状态')
              .fontSize(12).fontWeight(FontWeight.Medium).fontColor('#FFCB86');
            Text(this.storageBlocked ? '现场已冻结，请重试保存' : this.state.pauseReason)
              .fontSize(12).fontColor('#E5D4BC').layoutWeight(1);
          }.width('100%').padding(12).backgroundColor('#393329').borderRadius(10);
        }
        if (this.storageBlocked) {
          Button('重试保存').id('overview-retry-save').fontSize(13).height(38)
            .backgroundColor('#CB783A').enabled(!this.operationPending && this.connected)
            .onClick((): void => { this.send(new LineCommand(CommandType.RETRY_SAVE)); });
        }
        if (this.notice.length > 0) {
          Text(this.notice).id('overview-notice').fontSize(12).fontColor('#B7CBE4')
            .width('100%').padding({ left: 3, right: 3 });
        }

        ForEach(this.state.faults.filter((fault: DeviceFault): boolean => fault.active || !fault.acknowledged),
          (fault: DeviceFault) => {
            Column({ space: 10 }) {
              Row() {
                Text(fault.message).fontSize(14).fontWeight(FontWeight.Medium).fontColor('#FFD3CB');
                Blank();
                Text(fault.active ? '原因未解除' : '等待确认').fontSize(11).fontColor('#F3B59F');
              }.width('100%');
              Row({ space: 8 }) {
                if (fault.active) {
                  Button('解除原因').id(`overview-clear-${fault.id}`).fontSize(12).height(34)
                    .backgroundColor('#914D49').enabled(this.connected && !this.operationPending && !this.storageBlocked)
                    .onClick((): void => { this.faultCommand(CommandType.CLEAR_FAULT, fault.id); });
                }
                if (!fault.acknowledged) {
                  Button('确认报警').id(`overview-ack-${fault.id}`).fontSize(12).height(34)
                    .backgroundColor('#59414B').enabled(this.connected && !this.operationPending && !this.storageBlocked)
                    .onClick((): void => { this.faultCommand(CommandType.ACKNOWLEDGE_FAULT, fault.id); });
                }
              }.width('100%');
            }.width('100%').padding(14).backgroundColor('#492A33').borderRadius(12);
          }, (fault: DeviceFault): string => `${fault.id}-${fault.active}-${fault.acknowledged}`);

        Column() {
          Row() {
            Text('分拣线现场').fontSize(17).fontWeight(FontWeight.Bold).fontColor('#EDF4FF');
            Blank();
            Text(`${this.state.cargos.length} 件在途`).id('overview-active-count')
              .fontSize(11).fontColor('#8398B4');
          }.width('100%').margin({ bottom: 14 });
          ConveyorScene({ state: this.state, selectedCargoId: this.selectedId,
            showLabels: this.showSceneLabels,
            onCargoSelected: (id: string): void => { this.selectCargo(id); } })
            .id('overview-conveyor-scene').height(240);
          Text('点击货物查看识别详情 · 场景位置与现场同步')
            .fontSize(11).fontColor('#849AB6').width('100%').margin({ top: 8 });
        }.width('100%').padding(16).backgroundColor('#14243A').borderRadius(16);

        Column() {
          Row() {
            Text('运行控制').fontSize(17).fontWeight(FontWeight.Bold).fontColor('#EDF4FF');
            Blank();
            Text(`当前 ${this.state.conveyor.speedMmPerSec} mm/s`).id('overview-speed-current')
              .fontSize(11).fontColor('#8398B4');
          }.width('100%').margin({ bottom: 14 });
          Row() {
            Text('仿真运行时长').fontSize(12).fontColor('#91A6C1');
            Blank();
            Text(this.durationText(this.state.elapsedRunMs)).id('overview-run-duration')
              .fontSize(14).fontWeight(FontWeight.Medium).fontColor('#D7E8FC');
          }.width('100%').margin({ bottom: 12 });
          Row({ space: 10 }) {
            Button(this.runButtonLabel()).id('overview-run')
              .fontSize(15).fontWeight(FontWeight.Medium).height(44).layoutWeight(1)
              .backgroundColor(this.state.lineStatus === LineStatus.RUNNING ? '#D89D3C' : '#2B78E4')
              .enabled(this.connected && !this.operationPending && !this.storageBlocked && !this.isBackground &&
                this.state.lineStatus !== LineStatus.FAULTED)
              .onClick((): void => { this.runCommand(); });
            Button('停止').id('overview-stop')
              .fontSize(15).height(44).layoutWeight(1).fontColor('#D5E2F5').backgroundColor('#263B56')
              .enabled(this.connected && !this.operationPending && !this.storageBlocked &&
                this.state.lineStatus !== LineStatus.FAULTED && this.state.lineStatus !== LineStatus.STOPPED)
              .onClick((): void => { this.send(new LineCommand(CommandType.STOP)); });
          }.width('100%');
          Row({ space: 9 }) {
            Text('速度').fontSize(13).fontColor('#B7C7DC');
            TextInput({ text: this.speedText, placeholder: '100—2000' }).id('overview-speed-input')
              .type(InputType.Number).fontSize(13).fontColor('#F0F5FF').placeholderColor('#687F9B')
              .backgroundColor('#1C2D45').height(38).layoutWeight(1)
              .onChange((value: string): void => { this.speedText = value; });
            Text('mm/s').fontSize(12).fontColor('#8FA4BE');
            Button('设置').id('overview-set-speed').fontSize(12).height(38).backgroundColor('#29486D')
              .enabled(this.connected && !this.operationPending && !this.storageBlocked)
              .onClick((): void => { this.changeSpeed(); });
          }.width('100%').margin({ top: 12 });
        }.width('100%').padding(16).backgroundColor('#14243A').borderRadius(16);

        Column() {
          Row() {
            Text('手动上料').fontSize(17).fontWeight(FontWeight.Bold).fontColor('#EDF4FF');
            Blank();
            Text('选择颜色并输入重量').fontSize(11).fontColor('#8398B4');
          }.width('100%').margin({ bottom: 14 });
          Row({ space: 7 }) {
            Button('红色').id('overview-color-RED').fontSize(12)
              .fontColor(this.selectedColor === CargoColor.RED ? '#FFFFFF' : '#AFBED2')
              .backgroundColor(this.selectedColor === CargoColor.RED ? this.colorValue(CargoColor.RED) : '#1C2D45')
              .height(34).layoutWeight(1).onClick((): void => { this.selectedColor = CargoColor.RED; });
            Button('蓝色').id('overview-color-BLUE').fontSize(12)
              .fontColor(this.selectedColor === CargoColor.BLUE ? '#FFFFFF' : '#AFBED2')
              .backgroundColor(this.selectedColor === CargoColor.BLUE ? this.colorValue(CargoColor.BLUE) : '#1C2D45')
              .height(34).layoutWeight(1).onClick((): void => { this.selectedColor = CargoColor.BLUE; });
            Button('黄色').id('overview-color-YELLOW').fontSize(12)
              .fontColor(this.selectedColor === CargoColor.YELLOW ? '#FFFFFF' : '#AFBED2')
              .backgroundColor(this.selectedColor === CargoColor.YELLOW ? this.colorValue(CargoColor.YELLOW) : '#1C2D45')
              .height(34).layoutWeight(1).onClick((): void => { this.selectedColor = CargoColor.YELLOW; });
            Button('其他').id('overview-color-OTHER').fontSize(12)
              .fontColor(this.selectedColor === CargoColor.OTHER ? '#FFFFFF' : '#AFBED2')
              .backgroundColor(this.selectedColor === CargoColor.OTHER ? this.colorValue(CargoColor.OTHER) : '#1C2D45')
              .height(34).layoutWeight(1).onClick((): void => { this.selectedColor = CargoColor.OTHER; });
          }.width('100%');
          Row({ space: 9 }) {
            TextInput({ text: this.weightText, placeholder: '0.001—20' }).id('overview-weight')
              .fontSize(13).fontColor('#F0F5FF').placeholderColor('#687F9B')
              .backgroundColor('#1C2D45').height(40).layoutWeight(1)
              .onChange((value: string): void => { this.weightText = value; });
            Text('kg').fontSize(12).fontColor('#8FA4BE');
            Button('添加货物').id('overview-add-cargo').fontSize(13).height(40).backgroundColor('#2B78E4')
              .enabled(this.connected && !this.operationPending && !this.storageBlocked)
              .onClick((): void => { this.addCargo(); });
          }.width('100%').margin({ top: 12 });
        }.width('100%').padding(16).backgroundColor('#14243A').borderRadius(16);

        Column() {
          Row() {
            Text('货物识别').fontSize(17).fontWeight(FontWeight.Bold).fontColor('#EDF4FF');
            Blank();
            Text(this.hasSelectedCargo ? this.stageText(this.selectedCargo.stage) : '等待货物')
              .id('overview-cargo-stage').fontSize(11).fontColor('#8398B4');
          }.width('100%').margin({ bottom: 14 });
          if (this.hasSelectedCargo) {
            Row() {
              Text('货物编号').fontSize(12).fontColor('#8FA4BE'); Blank();
              Text(this.selectedCargo.id).id('overview-cargo-id').fontSize(13).fontColor('#EDF4FF')
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis });
            }.width('100%').padding({ top: 6, bottom: 6 });
            Row() {
              Text('识别颜色').fontSize(12).fontColor('#8FA4BE'); Blank();
              Text(this.measuredColor(this.selectedCargo)).id('overview-cargo-color')
                .fontSize(13).fontColor('#EDF4FF');
            }.width('100%').padding({ top: 6, bottom: 6 });
            Row() {
              Text('测量重量').fontSize(12).fontColor('#8FA4BE'); Blank();
              Text(this.measuredWeight(this.selectedCargo)).id('overview-cargo-weight')
                .fontSize(13).fontColor('#EDF4FF');
            }.width('100%').padding({ top: 6, bottom: 6 });
            Row() {
              Text('命中规则').fontSize(12).fontColor('#8FA4BE'); Blank();
              Text(this.ruleText(this.selectedCargo)).id('overview-cargo-rule').fontSize(13).fontColor('#EDF4FF')
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis });
            }.width('100%').padding({ top: 6, bottom: 6 });
            Row() {
              Text('计划出口').fontSize(12).fontColor('#8FA4BE'); Blank();
              Text(this.plannedExit(this.selectedCargo)).id('overview-cargo-target').fontSize(13).fontColor('#EDF4FF');
            }.width('100%').padding({ top: 6, bottom: 6 });
            Row() {
              Text('实际出口').fontSize(12).fontColor('#8FA4BE'); Blank();
              Text(this.exitText(this.selectedCargo.actualExit)).id('overview-cargo-actual')
                .fontSize(13).fontColor('#EDF4FF');
            }.width('100%').padding({ top: 6, bottom: 6 });
          } else {
            Text('添加货物后可查看识别结果').fontSize(13).fontColor('#8FA4BE').width('100%').padding({ top: 8, bottom: 8 });
          }
        }.width('100%').padding(16).backgroundColor('#14243A').borderRadius(16);

        Column() {
          Row() {
            Text('当前分拣规则').fontSize(17).fontWeight(FontWeight.Bold).fontColor('#EDF4FF');
            Blank();
            Text(this.rulesReady ? `版本 ${this.rulesVersion}` : '加载中')
              .id('overview-rule-version').fontSize(11).fontColor('#8398B4');
          }.width('100%').margin({ bottom: 12 });
          if (this.rulesReady) {
            if (this.visibleRules.length === 0) {
              Text('暂无启用规则').fontSize(12).fontColor('#91A6C1').width('100%')
                .padding({ top: 6, bottom: 6 });
            } else {
              ForEach(this.visibleRules, (rule: SortingRule) => {
                Column({ space: 5 }) {
                  Row({ space: 9 }) {
                    Text(`${rule.priority}`).fontSize(11).fontColor('#8CC3FF')
                      .width(24).textAlign(TextAlign.Center).padding({ top: 4, bottom: 4 })
                      .backgroundColor('#1C3657').borderRadius(6);
                    Text(rule.name).fontSize(12).fontColor('#D7E4F5').layoutWeight(1)
                      .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis });
                    Text(this.exitText(rule.targetExit)).fontSize(12).fontColor('#A9C5E9');
                  }.width('100%');
                  Text(this.conditionText(rule)).id(`overview-rule-condition-${rule.id}`)
                    .fontSize(11).fontColor('#91A6C1').width('100%').maxLines(4)
                    .textOverflow({ overflow: TextOverflow.Ellipsis });
                }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: 6, bottom: 6 });
              }, (rule: SortingRule): string => `${this.rulesVersion}-${rule.id}`);
              if (this.omittedRuleCount > 0) {
                Text(`另有 ${this.omittedRuleCount} 条启用规则`).fontSize(11).fontColor('#8095AF')
                  .width('100%').margin({ top: 6 });
              }
            }
            Text(`默认 · 未命中 → ${this.exitText(this.defaultExit)}`).id('overview-default-rule')
              .fontSize(12).fontColor('#D8B987').width('100%').margin({ top: 10 });
          }
        }.width('100%').padding(16).backgroundColor('#14243A').borderRadius(16);

        Column() {
          Row() {
            Text('累计分拣').fontSize(17).fontWeight(FontWeight.Bold).fontColor('#EDF4FF');
            Blank();
            Text('已保存记录').fontSize(11).fontColor('#8398B4');
          }.width('100%').margin({ bottom: 14 });
          Row() {
            Column({ space: 4 }) {
              Text(this.historyLoaded ? `${this.statistics.completedA}` : '—').id('overview-stat-A')
                .fontSize(17).fontWeight(FontWeight.Bold).fontColor('#54D9C5');
              Text('A 出口').fontSize(10).fontColor('#91A6C1');
            }.layoutWeight(1).alignItems(HorizontalAlign.Start);
            Column({ space: 4 }) {
              Text(this.historyLoaded ? `${this.statistics.completedB}` : '—').id('overview-stat-B')
                .fontSize(17).fontWeight(FontWeight.Bold).fontColor('#65A9FF');
              Text('B 出口').fontSize(10).fontColor('#91A6C1');
            }.layoutWeight(1).alignItems(HorizontalAlign.Start);
            Column({ space: 4 }) {
              Text(this.historyLoaded ? `${this.statistics.completedC}` : '—').id('overview-stat-C')
                .fontSize(17).fontWeight(FontWeight.Bold).fontColor('#BD9AF6');
              Text('C 出口').fontSize(10).fontColor('#91A6C1');
            }.layoutWeight(1).alignItems(HorizontalAlign.Start);
            Column({ space: 4 }) {
              Text(this.historyLoaded ? `${this.statistics.pendingCount}` : '—').id('overview-stat-PENDING')
                .fontSize(17).fontWeight(FontWeight.Bold).fontColor('#E6B768');
              Text('待处理').fontSize(10).fontColor('#91A6C1');
            }.layoutWeight(1).alignItems(HorizontalAlign.Start);
          }.width('100%');
          if (this.historyError.length > 0) {
            Text(this.historyError).fontSize(11).fontColor('#FFB1A9').width('100%').margin({ top: 10 });
          }
          if (this.recentResults.length > 0) {
            Text('最近完成').fontSize(12).fontColor('#91A6C1').width('100%').margin({ top: 16, bottom: 5 });
            ForEach(this.recentResults, (cargo: Cargo) => {
              Column({ space: 5 }) {
                Row() {
                  Text(cargo.id).fontSize(12).fontColor('#D7E4F5').layoutWeight(1);
                  Text(this.exitText(cargo.actualExit)).fontSize(12).fontColor('#71DDBD');
                }.width('100%');
                Text(`${this.measuredColor(cargo)}  ·  ${this.measuredWeight(cargo)}  ·  ${this.ruleText(cargo)}`)
                  .fontSize(11).fontColor('#9FB3CC').width('100%').maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis });
              }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: 8, bottom: 8 });
            }, (cargo: Cargo): string => cargo.id);
          } else if (this.historyLoaded) {
            Text('暂无完成记录').fontSize(12).fontColor('#8095AF').width('100%').margin({ top: 14 });
          } else if (this.historyError.length === 0) {
            Text('正在读取历史记录…').fontSize(12).fontColor('#8095AF').width('100%').margin({ top: 14 });
          }
        }.width('100%').padding(16).backgroundColor('#14243A').borderRadius(16);
      }
      .width('100%').constraintSize({ maxWidth: 720 }).padding({ left: 16, right: 16, top: 14, bottom: 28 });
    }
    .width('100%').height('100%').backgroundColor('#091626').scrollBar(BarState.Off);
  }
}
