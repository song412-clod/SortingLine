import { InputValidator } from '../common/InputValidator';
import { CommandType, LineCommand } from '../models/LineCommand';
import { RunMode, LineStatus } from '../models/Enums';
import { ConfigurationSnapshot } from '../models/Configuration';
import { SimulationState } from '../models/SimulationState';
import { AppRuntime, UiPreferencesSubscription } from '../services/AppRuntime';
import { UiPreferences } from '../storage/PreferencesStore';
import { ControllerSnapshot, SortingLineController, StateSubscription } from '../services/SortingLineController';

@Component
export struct SimulationSettingsPage {
  @State private config: ConfigurationSnapshot = new ConfigurationSnapshot();
  @State private state: SimulationState = new SimulationState();
  @State private connected: boolean = false;
  @State private busy: boolean = false;
  @State private notice: string = '';
  @State private speedText: string = '600';
  @State private intervalText: string = '1500';
  @State private maxCargoText: string = '32';
  @State private uiPreferences: UiPreferences = new UiPreferences();
  @State private preferencesReady: boolean = false;
  @State private preferencesSaving: boolean = false;

  private controller: SortingLineController | null = null;
  private subscription: StateSubscription | null = null;
  private preferencesSubscription: UiPreferencesSubscription | null = null;
  private generation: number = 0;

  aboutToAppear(): void {
    const generation = ++this.generation;
    this.preferencesSubscription = AppRuntime.subscribeUiPreferences((value: UiPreferences): void => {
      if (generation !== this.generation) { return; }
      this.uiPreferences = value;
    });
    AppRuntime.loadUiPreferences().then((value: UiPreferences): void => {
      if (generation !== this.generation) { return; }
      this.uiPreferences = value;
      this.preferencesReady = true;
    }).catch((error: Error): void => {
      if (generation === this.generation) { this.notice = `界面偏好读取失败：${error.message}`; }
    });
    AppRuntime.get().then((controller: SortingLineController): void => {
      if (generation !== this.generation) { return; }
      this.controller = controller;
      this.connected = true;
      this.subscription = controller.subscribe((snapshot: ControllerSnapshot): void => {
        if (generation !== this.generation) { return; }
        this.config = snapshot.configuration;
        this.state = snapshot.checkpoint.stateDto;
        this.speedText = `${snapshot.configuration.devices.speedMmPerSec}`;
        this.intervalText = `${snapshot.configuration.simulation.generationIntervalMs}`;
        this.maxCargoText = `${snapshot.configuration.simulation.maxActiveCargo}`;
      });
    }).catch((error: Error): void => { this.notice = `仿真设置加载失败：${error.message}`; });
  }

  aboutToDisappear(): void {
    this.generation++;
    if (this.subscription !== null) { this.subscription.dispose(); this.subscription = null; }
    if (this.preferencesSubscription !== null) {
      this.preferencesSubscription.dispose();
      this.preferencesSubscription = null;
    }
    this.controller = null;
  }

  private setMode(mode: RunMode): void {
    const command = new LineCommand(CommandType.SET_MODE);
    command.mode = mode;
    command.autoGenerate = mode === RunMode.AUTO && this.config.simulation.autoGenerate;
    this.send(command);
  }

  private async send(command: LineCommand): Promise<void> {
    if (this.controller === null || this.busy) { return; }
    this.busy = true;
    try { this.notice = (await this.controller.execute(command)).message; }
    catch (error) { this.notice = `操作失败：${(error as Error).message}`; }
    finally { this.busy = false; }
  }

  private save(): void {
    const speed = Number(this.speedText.trim());
    const interval = Number(this.intervalText.trim());
    const maximum = Number(this.maxCargoText.trim());
    if (!InputValidator.isIntegerInRange(speed, 100, 2000)) { this.notice = '输送速度范围为 100—2000mm/s'; return; }
    if (!InputValidator.isIntegerInRange(interval, 500, 10000)) { this.notice = '自动上料间隔范围为 500—10000ms'; return; }
    if (!InputValidator.isIntegerInRange(maximum, 1, 32)) { this.notice = '最大在途数量范围为 1—32 件'; return; }
    const command = new LineCommand(CommandType.SET_CONFIGURATION);
    command.speedMmPerSec = speed;
    command.minGapMm = this.config.devices.minGapMm;
    command.diverterSwitchMs = this.config.devices.diverterSwitchMs;
    command.generationIntervalMs = interval;
    command.maxActiveCargo = maximum;
    command.mode = this.config.simulation.mode;
    command.autoGenerate = this.config.simulation.autoGenerate;
    this.send(command);
  }

  private async setShowCargoLabels(value: boolean): Promise<void> {
    if (this.preferencesSaving || !this.preferencesReady) { return; }
    const next = new UiPreferences();
    next.compactLayout = this.uiPreferences.compactLayout;
    next.showCargoLabels = value;
    this.preferencesSaving = true;
    try {
      await AppRuntime.saveUiPreferences(next);
      this.notice = value ? '场景标签已显示并保存' : '场景标签已隐藏并保存';
    } catch (error) {
      this.notice = `界面偏好保存失败：${(error as Error).message}`;
    } finally { this.preferencesSaving = false; }
  }

  build() {
    Scroll() {
      Column({ space: 14 }) {
        Column({ space: 5 }) {
          Text('仿真设置').fontSize(24).fontWeight(FontWeight.Bold).fontColor('#F2F7FF');
          Text('运行模式、货物生成与输送参数').fontSize(12).fontColor('#8197B5');
        }.width('100%').alignItems(HorizontalAlign.Start);

        Column({ space: 11 }) {
          Text('运行模式').fontSize(17).fontWeight(FontWeight.Bold).fontColor('#EDF4FF');
          Row({ space: 10 }) {
            Button('手动上料').id('settings-manual').layoutWeight(1).height(42)
              .backgroundColor(this.config.simulation.mode === RunMode.MANUAL ? '#2B6E9F' : '#293E54')
              .enabled(this.connected && !this.busy && this.state.lineStatus !== LineStatus.RUNNING)
              .onClick((): void => { this.setMode(RunMode.MANUAL); });
            Button('自动上料').id('settings-auto').layoutWeight(1).height(42)
              .backgroundColor(this.config.simulation.mode === RunMode.AUTO ? '#2B6E9F' : '#293E54')
              .enabled(this.connected && !this.busy && this.state.lineStatus !== LineStatus.RUNNING)
              .onClick((): void => { this.setMode(RunMode.AUTO); });
          }.width('100%');
          Row() {
            Column({ space: 3 }) {
              Text('运行时自动生成货物').fontSize(13).fontColor('#D7E4F5');
              Text(this.config.simulation.autoGenerate ? '启用' : '停用').fontSize(11).fontColor('#91A6C1');
            }.alignItems(HorizontalAlign.Start).layoutWeight(1);
            Toggle({ type: ToggleType.Switch, isOn: this.config.simulation.autoGenerate })
              .id('settings-auto-generate').enabled(this.connected && !this.busy && this.state.lineStatus !== LineStatus.RUNNING)
              .onChange((value: boolean): void => {
                const command = new LineCommand(CommandType.SET_MODE);
                command.mode = this.config.simulation.mode;
                command.autoGenerate = value;
                this.send(command);
              });
          }.width('100%').padding(12).backgroundColor('#1B2D43').borderRadius(10);
          Text('自动生成仅在运行状态生效，产生的货物遵守最大在途数量和入口间距。')
            .fontSize(11).fontColor('#8197B5').width('100%');
        }.width('100%').padding(16).backgroundColor('#14243A').borderRadius(14);

        Column({ space: 10 }) {
          Text('界面显示偏好').fontSize(17).fontWeight(FontWeight.Bold).fontColor('#EDF4FF');
          Row() {
            Column({ space: 3 }) {
              Text('显示场景工位与出口标签').fontSize(13).fontColor('#D7E4F5');
              Text(this.uiPreferences.showCargoLabels ? '画面显示上料、识别、分流和出口名称' : '隐藏场景中的工位与出口文字')
                .fontSize(11).fontColor('#91A6C1');
            }.alignItems(HorizontalAlign.Start).layoutWeight(1);
            Toggle({ type: ToggleType.Switch, isOn: this.uiPreferences.showCargoLabels })
              .id('settings-show-cargo-labels').enabled(this.preferencesReady && !this.preferencesSaving)
              .onChange((value: boolean): void => { this.setShowCargoLabels(value); });
          }.width('100%').padding(12).backgroundColor('#1B2D43').borderRadius(10);
          if (this.preferencesSaving) {
            Text('正在保存界面偏好…').fontSize(11).fontColor('#91A6C1').width('100%');
          }
        }.width('100%').padding(16).backgroundColor('#14243A').borderRadius(14);

        Column({ space: 10 }) {
          Text('仿真参数').fontSize(17).fontWeight(FontWeight.Bold).fontColor('#EDF4FF');
          Row({ space: 8 }) {
            Text('输送速度').fontSize(13).fontColor('#91A6C1').layoutWeight(1);
            TextInput({ text: this.speedText, placeholder: '100—2000' }).id('settings-speed')
              .type(InputType.Number).fontColor('#F0F5FF').placeholderColor('#687F9B').backgroundColor('#1C2D45')
              .width('45%').onChange((value: string): void => { this.speedText = value; });
            Text('mm/s').fontSize(11).fontColor('#91A6C1');
          }.width('100%');
          Row({ space: 8 }) {
            Text('自动生成间隔').fontSize(13).fontColor('#91A6C1').layoutWeight(1);
            TextInput({ text: this.intervalText, placeholder: '500—10000' }).id('settings-interval')
              .type(InputType.Number).fontColor('#F0F5FF').placeholderColor('#687F9B').backgroundColor('#1C2D45')
              .width('45%').onChange((value: string): void => { this.intervalText = value; });
            Text('ms').fontSize(11).fontColor('#91A6C1');
          }.width('100%');
          Row({ space: 8 }) {
            Text('最大在途数量').fontSize(13).fontColor('#91A6C1').layoutWeight(1);
            TextInput({ text: this.maxCargoText, placeholder: '1—32' }).id('settings-max-cargo')
              .type(InputType.Number).fontColor('#F0F5FF').placeholderColor('#687F9B').backgroundColor('#1C2D45')
              .width('45%').onChange((value: string): void => { this.maxCargoText = value; });
            Text('件').fontSize(11).fontColor('#91A6C1');
          }.width('100%');
          Button('保存仿真参数').id('settings-save').width('100%').height(42)
            .backgroundColor('#2B5F91').enabled(this.connected && !this.busy && this.state.lineStatus !== LineStatus.RUNNING)
            .onClick((): void => { this.save(); });
          Text(`当前最小间距 ${this.config.devices.minGapMm} mm · 分流动作 ${this.config.devices.diverterSwitchMs} ms`)
            .fontSize(11).fontColor('#8197B5').width('100%');
        }.width('100%').padding(16).backgroundColor('#14243A').borderRadius(14);

        if (this.notice.length > 0) {
          Text(this.notice).id('settings-notice').fontSize(12).fontColor('#B7CBE4')
            .width('100%').padding(10).backgroundColor('#1B2D43').borderRadius(9);
        }
      }.width('100%').constraintSize({ maxWidth: 720 }).padding({ left: 16, right: 16, top: 16, bottom: 24 });
    }.width('100%').height('100%').backgroundColor('#091626').scrollBar(BarState.Off);
  }
}
