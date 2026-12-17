import { LogLevel, LogType } from '../models/Enums';
import { RunLog } from '../models/RunLog';
import { StatisticsBucket, StatisticsSnapshot } from '../models/Statistics';
import { AppRuntime } from '../services/AppRuntime';
import { ControllerSnapshot, SortingLineController, StateSubscription } from '../services/SortingLineController';
import { LogCursor, LogFilter, LogPage } from '../storage/LogRepository';

@Component
export struct StatisticsPage {
  @State private statistics: StatisticsSnapshot = new StatisticsSnapshot();
  @State private logs: RunLog[] = [];
  @State private selectedType: string = '';
  @State private selectedPeriod: string = '7days';
  @State private selectedLevel: string = '';
  @State private cargoIdText: string = '';
  @State private connected: boolean = false;
  @State private loading: boolean = false;
  @State private hasMore: boolean = false;
  @State private message: string = '';

  private controller: SortingLineController | null = null;
  private subscription: StateSubscription | null = null;
  private generation: number = 0;
  private requestId: number = 0;
  private lastEventSequence: number = -1;
  private nextCursor: LogCursor | null = null;

  aboutToAppear(): void {
    const generation = ++this.generation;
    AppRuntime.get().then((controller: SortingLineController): void => {
      if (generation !== this.generation) { return; }
      this.controller = controller;
      this.connected = true;
      this.subscription = controller.subscribe((snapshot: ControllerSnapshot): void => {
        if (generation !== this.generation) { return; }
        const sequence = snapshot.checkpoint.stateDto.eventSequence;
        if (sequence !== this.lastEventSequence) {
          this.lastEventSequence = sequence;
          this.refresh();
        }
      });
    }).catch((error: Error): void => {
      if (generation !== this.generation) { return; }
      this.message = `初始化失败：${error.message}`;
    });
  }

  aboutToDisappear(): void {
    this.generation++;
    this.requestId++;
    if (this.subscription !== null) { this.subscription.dispose(); this.subscription = null; }
    this.controller = null;
    this.connected = false;
    this.nextCursor = null;
  }

  private createFilter(): LogFilter {
    const filter = new LogFilter();
    filter.cargoId = this.cargoIdText.trim();
    filter.level = this.selectedLevel;
    filter.type = this.selectedType;
    const now = Date.now();
    filter.toMs = now;
    if (this.selectedPeriod === 'today') {
      const today = new Date(now);
      today.setHours(0, 0, 0, 0);
      filter.fromMs = today.getTime();
    } else if (this.selectedPeriod === '7days') {
      const firstDay = new Date(now);
      firstDay.setHours(0, 0, 0, 0);
      firstDay.setDate(firstDay.getDate() - 6);
      filter.fromMs = firstDay.getTime();
    }
    return filter;
  }

  private refresh(): void {
    const controller = this.controller;
    if (controller === null) { return; }
    const generation = this.generation;
    const request = ++this.requestId;
    const filter = this.createFilter();
    this.loading = true;
    this.message = '';
    Promise.all([controller.loadStatistics(), controller.queryLogs(filter, null, 30)]).then(
      (values: [StatisticsSnapshot, LogPage]): void => {
        if (generation !== this.generation || request !== this.requestId) { return; }
        this.statistics = values[0];
        this.logs = values[1].items;
        this.nextCursor = values[1].next;
        this.hasMore = this.nextCursor !== null;
        this.loading = false;
      }).catch((error: Error): void => {
        if (generation !== this.generation || request !== this.requestId) { return; }
        this.loading = false;
        this.message = `历史数据读取失败：${error.message}`;
      });
  }

  private loadMore(): void {
    const controller = this.controller;
    const cursor = this.nextCursor;
    if (controller === null || cursor === null || this.loading) { return; }
    const generation = this.generation;
    const request = ++this.requestId;
    this.loading = true;
    controller.queryLogs(this.createFilter(), cursor, 30).then((page: LogPage): void => {
      if (generation !== this.generation || request !== this.requestId) { return; }
      this.logs = this.logs.concat(page.items);
      this.nextCursor = page.next;
      this.hasMore = page.next !== null;
      this.loading = false;
    }).catch((error: Error): void => {
      if (generation !== this.generation || request !== this.requestId) { return; }
      this.loading = false;
      this.message = `日志读取失败：${error.message}`;
    });
  }

  private chooseType(type: string): void {
    this.selectedType = type;
    this.refresh();
  }

  private choosePeriod(period: string): void {
    this.selectedPeriod = period;
    this.refresh();
  }

  private chooseLevel(level: string): void {
    this.selectedLevel = level;
    this.refresh();
  }

  private dateText(timestampMs: number): string {
    const date = new Date(timestampMs);
    const month = `${date.getMonth() + 1}`.padStart(2, '0');
    const day = `${date.getDate()}`.padStart(2, '0');
    const hour = `${date.getHours()}`.padStart(2, '0');
    const minute = `${date.getMinutes()}`.padStart(2, '0');
    const second = `${date.getSeconds()}`.padStart(2, '0');
    return `${date.getFullYear()}-${month}-${day} ${hour}:${minute}:${second}`;
  }

  private dayText(timestampMs: number): string {
    const date = new Date(timestampMs);
    return `${date.getMonth() + 1}/${date.getDate()}`;
  }

  private durationText(durationMs: number): string {
    const totalMinutes = Math.floor(durationMs / 60000);
    const hours = Math.floor(totalMinutes / 60);
    const minutes = totalMinutes % 60;
    return hours > 0 ? `${hours}小时${minutes}分` : `${minutes}分钟`;
  }

  private typeText(type: string): string {
    if (type === LogType.OPERATION) { return '操作'; }
    if (type === LogType.CARGO_CREATED) { return '货物创建'; }
    if (type === LogType.MEASUREMENT) { return '传感器'; }
    if (type === LogType.DECISION) { return '规则判断'; }
    if (type === LogType.COMPLETED) { return '分拣完成'; }
    if (type === LogType.CANCELLED) { return '货物取消'; }
    if (type === LogType.FAULT_RAISED) { return '故障报警'; }
    if (type === LogType.FAULT_CLEARED) { return '故障解除'; }
    if (type === LogType.FAULT_ACKNOWLEDGED) { return '报警确认'; }
    return type;
  }

  private levelText(level: string): string {
    if (level === LogLevel.ERROR) { return '错误'; }
    if (level === LogLevel.WARNING) { return '警告'; }
    return '信息';
  }

  private barWidth(value: number, maximum: number): string {
    if (value <= 0 || maximum <= 0) { return '0%'; }
    return `${Math.max(3, Math.round(value * 100 / maximum))}%`;
  }

  private maxDailyCount(): number {
    let maximum = 1;
    for (let i = 0; i < this.statistics.timeBuckets.length; i++) {
      const bucket = this.statistics.timeBuckets[i];
      maximum = Math.max(maximum, bucket.completed + bucket.pending + bucket.failed + bucket.cancelled);
    }
    return maximum;
  }

  private totalCompleted(): number {
    return this.statistics.completedA + this.statistics.completedB + this.statistics.completedC;
  }

  private successRateText(): string {
    const successful = this.totalCompleted();
    const denominator = successful + this.statistics.pendingCount + this.statistics.failedCount;
    return denominator === 0 ? '0%' : `${(successful * 100 / denominator).toFixed(1)}%`;
  }

  private throughputText(): string {
    if (this.statistics.runDurationMs <= 0) { return '0 件/小时'; }
    const perHour = this.totalCompleted() * 3600000 / this.statistics.runDurationMs;
    return `${perHour.toFixed(1)} 件/小时`;
  }

  private logContext(log: RunLog): string {
    const parts: string[] = [];
    if (log.cargoId.length > 0) { parts.push(log.cargoId); }
    if (log.deviceId.length > 0) { parts.push(log.deviceId); }
    if (log.faultId.length > 0) { parts.push(log.faultId); }
    return parts.join(' · ');
  }

  build() {
    Scroll() {
      Column({ space: 13 }) {
        Row() {
          Column({ space: 4 }) {
            Text('统计与日志').fontSize(24).fontWeight(FontWeight.Bold).fontColor('#F2F7FF');
            Text('已提交的分拣结果和设备事件').fontSize(12).fontColor('#8197B5');
          }.alignItems(HorizontalAlign.Start);
          Blank();
          Button(this.loading ? '读取中' : '刷新').id('statistics-refresh').height(36).fontSize(12)
            .backgroundColor('#2B4562').enabled(this.connected && !this.loading)
            .onClick((): void => { this.refresh(); });
        }.width('100%');

        Column({ space: 12 }) {
          Text('累计结果').fontSize(17).fontWeight(FontWeight.Bold).fontColor('#EDF4FF');
          Row({ space: 8 }) {
            Column({ space: 5 }) {
              Text(`${this.statistics.completedA}`).id('statistics-count-A').fontSize(17).fontWeight(FontWeight.Bold).fontColor('#54D9C5');
              Text('A 出口').fontSize(10).fontColor('#91A6C1');
            }.layoutWeight(1).alignItems(HorizontalAlign.Start).padding(9).backgroundColor('#1B2D43').borderRadius(9);
            Column({ space: 5 }) {
              Text(`${this.statistics.completedB}`).id('statistics-count-B').fontSize(17).fontWeight(FontWeight.Bold).fontColor('#65A9FF');
              Text('B 出口').fontSize(10).fontColor('#91A6C1');
            }.layoutWeight(1).alignItems(HorizontalAlign.Start).padding(9).backgroundColor('#1B2D43').borderRadius(9);
            Column({ space: 5 }) {
              Text(`${this.statistics.completedC}`).id('statistics-count-C').fontSize(17).fontWeight(FontWeight.Bold).fontColor('#BD9AF6');
              Text('C 出口').fontSize(10).fontColor('#91A6C1');
            }.layoutWeight(1).alignItems(HorizontalAlign.Start).padding(9).backgroundColor('#1B2D43').borderRadius(9);
            Column({ space: 5 }) {
              Text(`${this.statistics.pendingCount}`).id('statistics-count-pending').fontSize(17).fontWeight(FontWeight.Bold).fontColor('#E6B768');
              Text('待处理').fontSize(10).fontColor('#91A6C1');
            }.layoutWeight(1).alignItems(HorizontalAlign.Start).padding(9).backgroundColor('#1B2D43').borderRadius(9);
          }.width('100%');
          Row({ space: 8 }) {
            Column({ space: 5 }) {
              Text(`${this.totalCompleted()}`).id('statistics-count-completed').fontSize(17).fontWeight(FontWeight.Bold).fontColor('#D7E4F5');
              Text('完成总数').fontSize(10).fontColor('#91A6C1');
            }.layoutWeight(1).alignItems(HorizontalAlign.Start).padding(9).backgroundColor('#1B2D43').borderRadius(9);
            Column({ space: 5 }) {
              Text(`${this.statistics.failedCount}`).id('statistics-count-failed').fontSize(17).fontWeight(FontWeight.Bold).fontColor('#FF8D80');
              Text('失败').fontSize(10).fontColor('#91A6C1');
            }.layoutWeight(1).alignItems(HorizontalAlign.Start).padding(9).backgroundColor('#1B2D43').borderRadius(9);
            Column({ space: 5 }) {
              Text(`${this.statistics.cancelledCount}`).id('statistics-count-cancelled').fontSize(17).fontWeight(FontWeight.Bold).fontColor('#C19AA1');
              Text('取消').fontSize(10).fontColor('#91A6C1');
            }.layoutWeight(1).alignItems(HorizontalAlign.Start).padding(9).backgroundColor('#1B2D43').borderRadius(9);
            Column({ space: 5 }) {
              Text(`${this.statistics.activeCount}`).id('statistics-count-active').fontSize(17).fontWeight(FontWeight.Bold).fontColor('#8CC3FF');
              Text('在途').fontSize(10).fontColor('#91A6C1');
            }.layoutWeight(1).alignItems(HorizontalAlign.Start).padding(9).backgroundColor('#1B2D43').borderRadius(9);
          }.width('100%');
          Row() {
            Text('累计运行时长').fontSize(12).fontColor('#91A6C1'); Blank();
            Text(this.durationText(this.statistics.runDurationMs)).fontSize(13).fontWeight(FontWeight.Bold)
              .fontColor('#D7E4F5').id('statistics-duration');
          }.width('100%').padding({ top: 5 });
          Row() {
            Column({ space: 4 }) {
              Text(this.successRateText()).id('statistics-success-rate').fontSize(14).fontWeight(FontWeight.Bold).fontColor('#54D9C5');
              Text('分拣成功率（不含取消）').fontSize(10).fontColor('#91A6C1');
            }.alignItems(HorizontalAlign.Start);
            Blank();
            Column({ space: 4 }) {
              Text(this.throughputText()).id('statistics-throughput').fontSize(14).fontWeight(FontWeight.Bold).fontColor('#8CC3FF');
              Text('按累计运行时长计算').fontSize(10).fontColor('#91A6C1');
            }.alignItems(HorizontalAlign.End);
          }.width('100%').padding({ top: 5 });
        }.width('100%').padding(15).backgroundColor('#14243A').borderRadius(14);

        Column({ space: 12 }) {
          Row() {
            Text('近 7 天').fontSize(17).fontWeight(FontWeight.Bold).fontColor('#EDF4FF'); Blank();
            Text('每日已提交结果').fontSize(11).fontColor('#8197B5');
          }.width('100%');
          Row({ space: 10 }) {
            this.legend('#54D9C5', 'A/B/C'); this.legend('#E6B768', '待处理');
            this.legend('#FF8D80', '失败'); this.legend('#C19AA1', '取消');
          }.width('100%');
          ForEach(this.statistics.timeBuckets, (bucket: StatisticsBucket) => {
            Row({ space: 9 }) {
              Text(this.dayText(bucket.startAtMs)).fontSize(11).fontColor('#91A6C1').width(42);
              Row({ space: 2 }) {
                if (bucket.completed > 0) {
                  Column() {}.width(this.barWidth(bucket.completed, this.maxDailyCount())).height(11).backgroundColor('#54D9C5');
                }
                if (bucket.pending > 0) {
                  Column() {}.width(this.barWidth(bucket.pending, this.maxDailyCount())).height(11).backgroundColor('#E6B768');
                }
                if (bucket.failed > 0) {
                  Column() {}.width(this.barWidth(bucket.failed, this.maxDailyCount())).height(11).backgroundColor('#FF8D80');
                }
                if (bucket.cancelled > 0) {
                  Column() {}.width(this.barWidth(bucket.cancelled, this.maxDailyCount())).height(11).backgroundColor('#C19AA1');
                }
                Blank().layoutWeight(1);
              }.layoutWeight(1).height(15).backgroundColor('#1B2D43').borderRadius(4);
              Text(`${bucket.completed + bucket.pending + bucket.failed + bucket.cancelled}`)
                .fontSize(11).fontColor('#D7E4F5').width(24).textAlign(TextAlign.End);
            }.width('100%').height(19);
          }, (bucket: StatisticsBucket): string => `${bucket.startAtMs}`);
          Text('显示本地日期，记录按完成或事件时间统计。').fontSize(10).fontColor('#7187A3');
        }.width('100%').padding(15).backgroundColor('#14243A').borderRadius(14);

        Column({ space: 10 }) {
          Row() {
            Text('运行日志').fontSize(17).fontWeight(FontWeight.Bold).fontColor('#EDF4FF'); Blank();
            Text(`${this.logs.length} 条`).fontSize(11).fontColor('#8197B5');
          }.width('100%');
          Row({ space: 6 }) {
            Button('全部').height(30).fontSize(10).padding({ left: 7, right: 7 })
              .backgroundColor(this.selectedType === '' ? '#2B6E9F' : '#26394F').onClick((): void => { this.chooseType(''); });
            Button('操作').height(30).fontSize(10).padding({ left: 7, right: 7 })
              .backgroundColor(this.selectedType === LogType.OPERATION ? '#2B6E9F' : '#26394F')
              .onClick((): void => { this.chooseType(LogType.OPERATION); });
            Button('创建').height(30).fontSize(10).padding({ left: 7, right: 7 })
              .backgroundColor(this.selectedType === LogType.CARGO_CREATED ? '#2B6E9F' : '#26394F')
              .onClick((): void => { this.chooseType(LogType.CARGO_CREATED); });
            Button('测量').height(30).fontSize(10).padding({ left: 7, right: 7 })
              .backgroundColor(this.selectedType === LogType.MEASUREMENT ? '#2B6E9F' : '#26394F')
              .onClick((): void => { this.chooseType(LogType.MEASUREMENT); });
            Button('判断').height(30).fontSize(10).padding({ left: 7, right: 7 })
              .backgroundColor(this.selectedType === LogType.DECISION ? '#2B6E9F' : '#26394F')
              .onClick((): void => { this.chooseType(LogType.DECISION); });
            Button('完成').height(30).fontSize(10).padding({ left: 7, right: 7 })
              .backgroundColor(this.selectedType === LogType.COMPLETED ? '#2B6E9F' : '#26394F')
              .onClick((): void => { this.chooseType(LogType.COMPLETED); });
          }.width('100%');
          Row({ space: 6 }) {
            Button('取消').height(30).fontSize(10).padding({ left: 7, right: 7 })
              .backgroundColor(this.selectedType === LogType.CANCELLED ? '#2B6E9F' : '#26394F')
              .onClick((): void => { this.chooseType(LogType.CANCELLED); });
            Button('故障报警').height(30).fontSize(10).padding({ left: 7, right: 7 })
              .backgroundColor(this.selectedType === LogType.FAULT_RAISED ? '#2B6E9F' : '#26394F')
              .onClick((): void => { this.chooseType(LogType.FAULT_RAISED); });
            Button('故障解除').height(30).fontSize(10).padding({ left: 7, right: 7 })
              .backgroundColor(this.selectedType === LogType.FAULT_CLEARED ? '#2B6E9F' : '#26394F')
              .onClick((): void => { this.chooseType(LogType.FAULT_CLEARED); });
            Button('报警确认').height(30).fontSize(10).padding({ left: 7, right: 7 })
              .backgroundColor(this.selectedType === LogType.FAULT_ACKNOWLEDGED ? '#2B6E9F' : '#26394F')
              .onClick((): void => { this.chooseType(LogType.FAULT_ACKNOWLEDGED); });
          }.width('100%');
          Row({ space: 6 }) {
            Button('全部时间').height(30).fontSize(10).padding({ left: 7, right: 7 })
              .backgroundColor(this.selectedPeriod === 'all' ? '#2B6E9F' : '#26394F').onClick((): void => { this.choosePeriod('all'); });
            Button('今天').height(30).fontSize(10).padding({ left: 7, right: 7 })
              .backgroundColor(this.selectedPeriod === 'today' ? '#2B6E9F' : '#26394F').onClick((): void => { this.choosePeriod('today'); });
            Button('近 7 天').height(30).fontSize(10).padding({ left: 7, right: 7 })
              .backgroundColor(this.selectedPeriod === '7days' ? '#2B6E9F' : '#26394F').onClick((): void => { this.choosePeriod('7days'); });
            Blank();
            Button('全部级别').height(30).fontSize(10).padding({ left: 7, right: 7 })
              .backgroundColor(this.selectedLevel === '' ? '#2B6E9F' : '#26394F').onClick((): void => { this.chooseLevel(''); });
            Button('警告').height(30).fontSize(10).padding({ left: 7, right: 7 })
              .backgroundColor(this.selectedLevel === LogLevel.WARNING ? '#2B6E9F' : '#26394F')
              .onClick((): void => { this.chooseLevel(LogLevel.WARNING); });
            Button('错误').height(30).fontSize(10).padding({ left: 7, right: 7 })
              .backgroundColor(this.selectedLevel === LogLevel.ERROR ? '#2B6E9F' : '#26394F')
              .onClick((): void => { this.chooseLevel(LogLevel.ERROR); });
          }.width('100%');
          TextInput({ text: this.cargoIdText, placeholder: '按货物编号筛选日志' }).id('statistics-cargo-filter')
            .height(40).fontColor('#F0F5FF').placeholderColor('#687F9B').backgroundColor('#1B2D43')
            .onChange((value: string): void => { this.cargoIdText = value; });
          Button('应用编号筛选').id('statistics-apply-filter').width('100%').height(36).fontSize(12)
            .backgroundColor('#2B4562').enabled(!this.loading)
            .onClick((): void => { this.refresh(); });
          if (this.message.length > 0) {
            Text(this.message).fontSize(11).fontColor('#FFB1A9').width('100%');
          }
          if (this.logs.length === 0 && !this.loading && this.message.length === 0) {
            Text('当前筛选条件下没有日志。').fontSize(12).fontColor('#8197B5').width('100%').padding({ top: 10, bottom: 10 });
          }
          ForEach(this.logs, (log: RunLog) => {
            Column({ space: 7 }) {
              Row({ space: 8 }) {
                Text(this.typeText(log.type)).fontSize(11).fontWeight(FontWeight.Bold)
                  .fontColor(log.level === LogLevel.ERROR ? '#FF9A8E' : log.level === LogLevel.WARNING ? '#F0C56F' : '#8CC3FF');
                Text(this.levelText(log.level)).fontSize(10).fontColor('#91A6C1');
                Blank();
                Text(this.dateText(log.timestampMs)).fontSize(10).fontColor('#8197B5');
              }.width('100%');
              Text(log.message).id(`statistics-log-${log.id}`).fontSize(12).fontColor('#D7E4F5').width('100%');
              if (this.logContext(log).length > 0) {
                Text(this.logContext(log)).fontSize(10).fontColor('#8197B5').width('100%');
              }
            }.width('100%').alignItems(HorizontalAlign.Start).padding(11)
              .backgroundColor('#1B2D43').borderRadius(10);
          }, (log: RunLog): string => log.id);
          if (this.hasMore) {
            Button(this.loading ? '读取中…' : '加载更早日志').id('statistics-load-more').width('100%').height(40)
              .backgroundColor('#2B4562').enabled(!this.loading).onClick((): void => { this.loadMore(); });
          }
        }.width('100%').padding(15).backgroundColor('#14243A').borderRadius(14);
      }.width('100%').constraintSize({ maxWidth: 720 }).padding({ left: 16, right: 16, top: 16, bottom: 24 });
    }.width('100%').height('100%').backgroundColor('#091626').scrollBar(BarState.Off);
  }

  @Builder
  private legend(color: string, label: string) {
    Row({ space: 4 }) {
      Column() {}.width(8).height(8).backgroundColor(color).borderRadius(4);
      Text(label).fontSize(9).fontColor('#91A6C1');
    }
  }

}
