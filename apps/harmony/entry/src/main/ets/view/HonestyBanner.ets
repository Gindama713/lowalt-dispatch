import { inkSecondary, typeBodySm } from '../theme/DesignTokens';
import { HonestyTag } from './HonestyTag';

@Component
export struct HonestyBanner {
  @StorageLink('sourceMode') sourceMode: string = 'mock';

  build() {
    Column() {
      Row() {
        if (this.sourceMode === 'http') {
          HonestyTag({ text: '真实接口', kind: 'live' })
        } else {
          HonestyTag({ text: 'MOCK', kind: 'mock' })
        }
        HonestyTag({ text: '仿真数据', kind: 'simulation' })
          .margin({ left: 8 })
      }
      .width('100%')

      Text('场景、航线和示例任务都是仿真或构造数据，不是实测飞行。本应用不下发飞控指令。')
        .fontSize(typeBodySm)
        .fontColor(inkSecondary)
        .margin({ top: 6 })
        .width('100%')
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 10, bottom: 8 })
    .backgroundColor('#EBF7F0E8')
    .alignItems(HorizontalAlign.Start)
  }
}
