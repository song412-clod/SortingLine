import { OverviewPage } from './OverviewPage';

@Entry
@Component
struct Index {
  build() {
    Column() {
      OverviewPage()
    }
    .width('100%')
    .height('100%')
  }
}
