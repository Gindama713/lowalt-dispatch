import type { MetricItem, PresentationBlock, PreviewRoute, RoutePointFocus, TimelineItem } from '../model/assistant_types';
import { FOCUS_DISABLED_HINT } from '../model/drill_preview';
import { AssistantChart } from './AssistantChart';

@Component
export struct AssistantBlockView {
  @Prop block: PresentationBlock | null = null;
  onRoute: (route: PreviewRoute) => void = (_route: PreviewRoute) => {};
  canFocus: (target: RoutePointFocus) => boolean = (_target: RoutePointFocus) => false;
  onRoutePointFocus: (target: RoutePointFocus) => void = (_target: RoutePointFocus) => {};

  build() {
    if (this.block !== null) {
      Column() {
        Text(this.block.title)
          .width('100%')
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor('#10231E')
        if (this.block.type === 'metrics') {
          ForEach(this.block.metrics, (item: MetricItem) => {
            Row() {
              Text(item.label)
                .fontSize(12)
                .fontColor('#52655E')
                .layoutWeight(1)
              Text(item.value === null ? '未知' : String(item.value) + ' ' + item.unit)
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(item.value === null ? '#7A4E00' : '#0B6E4F')
            }
            .width('100%')
            .margin({ top: 6 })
          }, (item: MetricItem) => item.label)
        }
        if (this.block.type === 'chart' && this.block.chart !== null) {
          AssistantChart({ chart: this.block.chart })
            .margin({ top: 8 })
        }
        if (this.block.type === 'table') {
          Row() {
            ForEach(this.block.columns, (column: string) => {
              Text(column)
                .layoutWeight(1)
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor('#31433D')
            }, (column: string) => column)
          }
          .width('100%')
          .margin({ top: 8 })
          ForEach(this.block.rows, (row: (string | number | null)[]) => {
            Row() {
              ForEach(row, (cell: string | number | null) => {
                Text(cell === null ? '—' : String(cell))
                  .layoutWeight(1)
                  .fontSize(11)
                  .fontColor('#3D4A45')
              }, (cell: string | number | null, index: number) => String(index) + ':' + String(cell))
            }
            .width('100%')
            .padding({ top: 5, bottom: 5 })
            .backgroundColor('#F7FAF8')
          }, (row: (string | number | null)[], index: number) => String(index) + ':' + JSON.stringify(row))
        }
        if (this.block.type === 'timeline') {
          ForEach(this.block.timeline, (item: TimelineItem) => {
            Column() {
              Text(item.time + ' · ' + item.title)
                .width('100%')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(item.level === 'warning' ? '#B54708' : '#10231E')
              Text(item.detail)
                .width('100%')
                .fontSize(11)
                .fontColor('#52655E')
                .margin({ top: 2 })
              if (item.focus !== null) {
                Button('定位航点 ' + String(item.focus.waypoint))
                  .height(30)
                  .fontSize(11)
                  .margin({ top: 4 })
                  .backgroundColor('#355C7D')
                  .enabled(this.canFocus(item.focus))
                  .onClick(() => {
                    if (item.focus !== null && this.canFocus(item.focus)) {
                      this.onRoutePointFocus(item.focus);
                    }
                  })
                if (!this.canFocus(item.focus)) {
                  Text(FOCUS_DISABLED_HINT)
                    .width('100%')
                    .fontSize(11)
                    .fontColor('#7A4E00')
                    .margin({ top: 2 })
                }
              }
            }
            .width('100%')
            .padding({ left: 8 })
            .margin({ top: 7 })
            .border({ width: { left: 2 }, color: item.level === 'warning' ? '#B54708' : '#0B6E4F' })
            .alignItems(HorizontalAlign.Start)
          }, (item: TimelineItem, index: number) => String(index) + ':' + item.time + item.title)
        }
        if (this.block.type === 'route' && this.block.route !== null) {
          Text('长度 ' + String(this.block.route.length_m) + ' m · ' + String(this.block.route.waypoint_count) + ' 航点')
            .width('100%')
            .fontSize(13)
            .margin({ top: 6 })
          Button('在地图展示这条几何预览')
            .width('100%')
            .height(36)
            .margin({ top: 8 })
            .backgroundColor('#7C3AED')
            .onClick(() => {
              if (this.block !== null && this.block.route !== null) {
                this.onRoute(this.block.route);
              }
            })
        }
        Text(this.block.source + (this.block.as_of === null ? '' : ' · ' + this.block.as_of))
          .width('100%')
          .fontSize(11)
          .fontColor('#52655E')
          .margin({ top: 8 })
        if (this.block.note.length > 0) {
          Text(this.block.note)
            .width('100%')
            .fontSize(11)
            .lineHeight(16)
            .fontColor('#52655E')
            .margin({ top: 4 })
        }
      }
      .width('100%')
      .padding(12)
      .margin({ top: 8 })
      .backgroundColor('#F0F7F3')
      .border({ width: 1, color: '#D5E0DA' })
      .borderRadius(10)
      .alignItems(HorizontalAlign.Start)
    }
  }
}
