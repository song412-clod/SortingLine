import { ConfigurationSnapshot, SensorConfiguration } from '../models/Configuration';
import { CommandType, LineCommand } from '../models/LineCommand';
import { DeviceFault } from '../models/DeviceFault';
import { FaultType, LineStatus } from '../models/Enums';
import { SimulationState } from '../models/SimulationState';
import { AppRuntime } from '../services/AppRuntime';
import { ControllerSnapshot, SortingLineController, StateSubscription } from '../services/SortingLineController';

@Component
export struct DevicesPage {
  @State private config: ConfigurationSnapshot = new ConfigurationSnapshot();
  @State private state: SimulationState = new SimulationState();
  @State private connected: boolean = false;
  @State private busy: boolean = false;
  @State private message: string = '';
  @State private gapText: string = '200';
  @State private switchText: string = '300';

  private controller: SortingLineController | null = null;
  private subscription: StateSubscription | null = null;
  private generation: number = 0;

  aboutToAppear(): void {
    const generation = ++this.generation;
    AppRuntime.get().then((controller: SortingLineController): void => {
      if (generation !== this.generation) { return; }
      this.controller = controller;
      this.connected = true;
      this.subscription = controller.subscribe((snapshot: ControllerSnapshot): void => {
        if (generation !== this.generation) { return; }
        this.config = snapshot.configuration;
        this.state = snapshot.checkpoint.stateDto;
        this.gapText = `${snapshot.configuration.devices.minGapMm}`;
        this.switchText = `${snapshot.configuration.devices.diverterSwitchMs}`;
      });
    }).catch((error: Error): void => { this.message = `设备状态加载失败：${error.message}`; });
  }

  aboutToDisappear(): void {
    this.generation++;
    if (this.subscription !== null) { this.subscription.dispose(); this.subscription = null; }
    this.controller = null;
  }

  private async send(command: LineCommand): Promise<void> {
    if (this.controller === null || this.busy) { return; }
    this.busy = true;
    try { this.message = (await this.controller.execute(command)).message; }
    catch (error) { this.message = `操作失败：${(error as Error).message}`; }
    finally { this.busy = false; }
  }

  private saveDeviceValues(): void {
    const gap = Number(this.gapText.trim());
    const switchMs = Number(this.switchText.trim());
    if (!Number.isInteger(gap) || gap < 200 || gap > 2000) { this.message = '最小间距范围为 200—2000mm'; return; }
    if (!Number.isInteger(switchMs) || switchMs < 20 || switchMs > 10000) { this.message = '分流动作时间范围为 20—10000ms'; return; }
    const command = new LineCommand(CommandType.SET_CONFIGURATION);
    command.speedMmPerSec = this.config.devices.speedMmPerSec;
    command.minGapMm = gap;
    command.diverterSwitchMs = switchMs;
    command.generationIntervalMs = this.config.simulation.generationIntervalMs;
    command.maxActiveCargo = Math.max(this.config.simulation.maxActiveCargo, this.state.cargos.length);
    command.mode = this.config.simulation.mode;
    command.autoGenerate = this.config.simulation.autoGenerate;
    this.send(command);
  }

  private toggleSensor(id: string, enabled: boolean): void {
    const command = new LineCommand(CommandType.SET_SENSOR_ENABLED);
    command.deviceId = id;
    command.enabled = enabled;
    this.send(command);
  }

  private injectFault(type: FaultType): void {
    const command = new LineCommand(CommandType.INJECT_FAULT);
    command.faultType = type;
    this.send(command);
  }

  private faultTitle(fault: DeviceFault): string {
    if (fault.type === FaultType.CONVEYOR_JAM) { return '传送带堵塞'; }
    if (fault.type === FaultType.COLOR_SENSOR) { return '颜色传感器故障'; }
    if (fault.type === FaultType.DIVERTER) { return '分流机构故障'; }
    return fault.message;
  }

  build() {
    Scroll() {
      Column({ space: 14 }) {
        Row() {
          Column({ space: 5 }) {
            Text('设备管理').fontSize(24).fontWeight(FontWeight.Bold).fontColor('#F2F7FF');
            Text('设备状态、设备参数与故障处理').fontSize(12).fontColor('#8197B5');
          }.alignItems(HorizontalAlign.Start);
          Blank();
          Text(this.state.lineStatus === LineStatus.RUNNING ? '运行中' : '可维护')
            .fontSize(12).fontColor(this.state.lineStatus === LineStatus.RUNNING ? '#F0C56F' : '#4DDAA9')
            .padding(9).backgroundColor('#1E3447').borderRadius(18);
        }.width('100%');

        Column({ space: 10 }) {
          Text('输送与分流设备').fontSize(17).fontWeight(FontWeight.Bold).fontColor('#EDF4FF');
          Row() {
            Text('主传送带').fontSize(14).fontColor('#D7E4F5'); Blank();
            Text(`${this.config.devices.speedMmPerSec} mm/s`).fontSize(13).fontColor('#8CC3FF');
          }.width('100%');
          Row() {
            Text('分流机构').fontSize(14).fontColor('#D7E4F5'); Blank();
            Text(`${this.config.devices.diverterSwitchMs} ms / 次`).fontSize(13).fontColor('#8CC3FF');
          }.width('100%');
          Row({ space: 8 }) {
            Text('货物最小间距').fontSize(13).fontColor('#91A6C1');
            TextInput({ text: this.gapText, placeholder: '200—2000' }).id('devices-gap-input')
              .type(InputType.Number).fontColor('#F0F5FF').placeholderColor('#687F9B').backgroundColor('#1C2D45')
              .layoutWeight(1).onChange((value: string): void => { this.gapText = value; });
            Text('mm').fontSize(12).fontColor('#91A6C1');
          }.width('100%');
          Row({ space: 8 }) {
            Text('分流动作时间').fontSize(13).fontColor('#91A6C1');
            TextInput({ text: this.switchText, placeholder: '20—10000' }).id('devices-switch-input')
              .type(InputType.Number).fontColor('#F0F5FF').placeholderColor('#687F9B').backgroundColor('#1C2D45')
              .layoutWeight(1).onChange((value: string): void => { this.switchText = value; });
            Text('ms').fontSize(12).fontColor('#91A6C1');
          }.width('100%');
          Button('保存设备参数').id('devices-save').width('100%').height(42)
            .backgroundColor('#2B5F91').enabled(this.connected && !this.busy && this.state.lineStatus !== LineStatus.RUNNING)
            .onClick((): void => { this.saveDeviceValues(); });
        }.width('100%').padding(16).backgroundColor('#14243A').borderRadius(14);

        Column({ space: 10 }) {
          Text('传感器').fontSize(17).fontWeight(FontWeight.Bold).fontColor('#EDF4FF');
          ForEach(this.config.devices.sensors, (sensor: SensorConfiguration) => {
            Row({ space: 10 }) {
              Column({ space: 3 }) {
                Text(sensor.name).fontSize(14).fontColor('#D7E4F5');
                Text(sensor.enabled ? '已启用' : '已停用').fontSize(11).fontColor(sensor.enabled ? '#4DDAA9' : '#F0C56F');
              }.alignItems(HorizontalAlign.Start).layoutWeight(1);
              Button(sensor.enabled ? '停用' : '启用').id(`devices-sensor-${sensor.id}`).fontSize(12).height(36)
                .backgroundColor(sensor.enabled ? '#4A3C35' : '#2B5F91')
                .enabled(this.connected && !this.busy && this.state.lineStatus !== LineStatus.RUNNING)
                .onClick((): void => { this.toggleSensor(sensor.id, !sensor.enabled); });
            }.width('100%').padding(10).backgroundColor('#1B2D43').borderRadius(10);
          }, (sensor: SensorConfiguration) => sensor.id);
          Text('传感器设置须在输送线暂停或停止时修改。').fontSize(11).fontColor('#8197B5');
        }.width('100%').padding(16).backgroundColor('#14243A').borderRadius(14);

        Column({ space: 10 }) {
          Row() {
            Text('故障模拟').fontSize(17).fontWeight(FontWeight.Bold).fontColor('#EDF4FF'); Blank();
            Text(this.state.faults.filter((fault: DeviceFault): boolean => fault.active).length > 0 ? '存在活动故障' : '无活动故障')
              .fontSize(11).fontColor('#F0C56F');
          }.width('100%');
          Row({ space: 7 }) {
            Button('传送带堵塞').layoutWeight(1).height(38).fontSize(11).backgroundColor('#5A3538')
              .enabled(this.connected && !this.busy).onClick((): void => { this.injectFault(FaultType.CONVEYOR_JAM); });
            Button('颜色传感器').layoutWeight(1).height(38).fontSize(11).backgroundColor('#5A3538')
              .enabled(this.connected && !this.busy).onClick((): void => { this.injectFault(FaultType.COLOR_SENSOR); });
            Button('分流机构').layoutWeight(1).height(38).fontSize(11).backgroundColor('#5A3538')
              .enabled(this.connected && !this.busy).onClick((): void => { this.injectFault(FaultType.DIVERTER); });
          }.width('100%');
          ForEach(this.state.faults.filter((fault: DeviceFault): boolean => fault.active || !fault.acknowledged),
            (fault: DeviceFault) => {
              Column({ space: 8 }) {
                Row() {
                  Text(this.faultTitle(fault)).fontSize(13).fontColor('#FFD3CB'); Blank();
                  Text(fault.active ? '原因未解除' : '待确认').fontSize(11).fontColor('#F0C56F');
                }.width('100%');
                Row({ space: 8 }) {
                  if (fault.active) {
                    Button('解除原因').layoutWeight(1).height(34).backgroundColor('#914D49')
                      .enabled(this.connected && !this.busy)
                      .onClick((): void => {
                        const command = new LineCommand(CommandType.CLEAR_FAULT); command.faultId = fault.id; this.send(command);
                      });
                  }
                  if (!fault.acknowledged) {
                    Button('确认报警').layoutWeight(1).height(34).backgroundColor('#59414B')
                      .enabled(this.connected && !this.busy)
                      .onClick((): void => {
                        const command = new LineCommand(CommandType.ACKNOWLEDGE_FAULT);
                        command.faultId = fault.id; this.send(command);
                      });
                  }
                }.width('100%');
              }.width('100%').padding(12).backgroundColor('#492A33').borderRadius(10);
            }, (fault: DeviceFault) => `${fault.id}-${fault.active}-${fault.acknowledged}`);
          if (this.state.faults.length === 0) {
            Text('选择一种故障可观察联锁停机及报警恢复流程。').fontSize(12).fontColor('#91A6C1');
          }
        }.width('100%').padding(16).backgroundColor('#14243A').borderRadius(14);

        if (this.message.length > 0) {
          Text(this.message).id('devices-message').fontSize(12).fontColor('#B7CBE4')
            .width('100%').padding(10).backgroundColor('#1B2D43').borderRadius(9);
        }
      }.width('100%').constraintSize({ maxWidth: 720 }).padding({ left: 16, right: 16, top: 16, bottom: 24 });
    }.width('100%').height('100%').backgroundColor('#091626').scrollBar(BarState.Off);
  }
}
