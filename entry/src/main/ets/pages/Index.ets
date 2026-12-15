import { OverviewPage } from './OverviewPage';
import { DevicesPage } from './DevicesPage';
import { RulesPage } from './RulesPage';
import { SimulationSettingsPage } from './SimulationSettingsPage';
import { StatisticsPage } from './StatisticsPage';

@Entry
@Component
struct Index {
  @State private selectedPage: string = 'overview';

  build() {
    Column({ space: 0 }) {
      if (this.selectedPage === 'overview') {
        OverviewPage().layoutWeight(1);
      } else if (this.selectedPage === 'devices') {
        DevicesPage().layoutWeight(1);
      } else if (this.selectedPage === 'rules') {
        RulesPage().layoutWeight(1);
      } else if (this.selectedPage === 'statistics') {
        StatisticsPage().layoutWeight(1);
      } else {
        SimulationSettingsPage().layoutWeight(1);
      }
      Row({ space: 3 }) {
        Button('总览').id('nav-overview').layoutWeight(1).height(46).fontSize(11)
          .backgroundColor(this.selectedPage === 'overview' ? '#2B6E9F' : '#1B2D43')
          .onClick((): void => { this.selectedPage = 'overview'; });
        Button('设备').id('nav-devices').layoutWeight(1).height(46).fontSize(11)
          .backgroundColor(this.selectedPage === 'devices' ? '#2B6E9F' : '#1B2D43')
          .onClick((): void => { this.selectedPage = 'devices'; });
        Button('规则').id('nav-rules').layoutWeight(1).height(46).fontSize(11)
          .backgroundColor(this.selectedPage === 'rules' ? '#2B6E9F' : '#1B2D43')
          .onClick((): void => { this.selectedPage = 'rules'; });
        Button('统计').id('nav-statistics').layoutWeight(1).height(46).fontSize(11)
          .backgroundColor(this.selectedPage === 'statistics' ? '#2B6E9F' : '#1B2D43')
          .onClick((): void => { this.selectedPage = 'statistics'; });
        Button('设置').id('nav-settings').layoutWeight(1).height(46).fontSize(11)
          .backgroundColor(this.selectedPage === 'settings' ? '#2B6E9F' : '#1B2D43')
          .onClick((): void => { this.selectedPage = 'settings'; });
      }.width('100%').padding({ left: 8, right: 8, top: 5, bottom: 8 }).backgroundColor('#101F32');
    }
    .width('100%')
    .height('100%')
  }
}
