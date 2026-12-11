import { router } from '@kit.ArkUI';
import { AlertStore } from '../client/AlertStore';
import { MapBridge } from '../client/MapBridge';
import { MapFrameStore } from '../common/MapFrame';
import { Repository } from '../client/Repository';
import { ApiError } from '../model/errors';
import { zoneAt } from '../model/map_math';
import { showNumber, showText } from '../model/show';
import { GeoPolygon, LandingSite, RiskEvent, RiskSnapshot, RouteRecord, SceneDocument, Task } from '../model/types';
import {
  brandPrimary,
  demoBg,
  demoText,
  inkPrimary,
  inkSecondary,
  radiusChip,
  surfaceCard,
  touchMin,
  typeBodySm,
  typeCaption,
  typeTitle
} from '../theme/DesignTokens';
import { EnuSketchCanvas } from '../view/EnuSketchCanvas';
import { HonestyTag } from '../view/HonestyTag';

interface SketchParams {
  taskId?: string;
  routeId?: string;
  pickTarget?: string;
}

@Entry
@Component
struct EnuSketchPage {
  @State overlayEpoch: number = 1;
  @State drillEpoch: number = 1;
  @State zoomEpoch: number = 0;
  @State zoomOp: number = 0;
  @State focusEpoch: number = 0;
  @State detailText: string = '局部示意。点击限制区、备降点或下方条目查看详情。所有几何均为场景数据，不代表法定空域。';
  @State pickTarget: string = '';
  @State taskId: string = '';
  @State pageVisible: boolean = false;
  @StorageLink('mapTapSerial') @Watch('onStoredTap') mapTapSerial: number = 0;

  aboutToAppear(): void {
    const raw = router.getParams() as SketchParams;
    if (raw !== undefined && raw !== null) {
      if (raw.taskId !== undefined) {
        this.taskId = raw.taskId;
      }
      if (raw.pickTarget !== undefined) {
        this.pickTarget = raw.pickTarget;
      }
    }
    MapFrameStore.owner = 'enu';
    MapFrameStore.pickTarget = this.pickTarget;
    if (MapFrameStore.scene === null) {
      this.load();
    }
  }

  onPageShow(): void {
    this.pageVisible = true;
    MapFrameStore.owner = 'enu';
  }

  onPageHide(): void {
    this.pageVisible = false;
  }

  build() {
    Column() {
      Row() {
        Text('返回')
          .fontSize(16)
          .fontColor(brandPrimary)
          .height(touchMin)
          .onClick(() => {
            router.back();
          })
        Text('ENU 示意')
          .fontSize(typeTitle)
          .fontColor(inkPrimary)
          .margin({ left: 12 })
          .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 16, right: 16 })
      .alignItems(VerticalAlign.Center)

      Row() {
        HonestyTag({ text: '局部 ENU 示意 · 非地理底图', kind: 'demo' })
      }
      .width('100%')
      .padding({ left: 16, right: 16, bottom: 8 })

      Text('示意/调试视图。不是街道或卫星底图，也不能当作主地图。')
        .width('100%')
        .fontSize(typeCaption)
        .fontColor(demoText)
        .backgroundColor(demoBg)
        .padding({ left: 16, right: 16, top: 6, bottom: 6 })

      Scroll() {
        Row({ space: 6 }) {
          this.layerButton('障碍', 'obstacles')
          this.layerButton('禁飞区', 'zones')
          this.layerButton('备降点', 'sites')
          this.layerButton('航线', 'routes')
          this.layerButton('标注', 'labels')
        }
        .padding({ left: 12, right: 12 })
      }
      .width('100%')
      .height(touchMin)
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)

      Stack() {
        EnuSketchCanvas({
          showBasemap: false,
          interactive: true,
          basemapStyle: 'street',
          overlayEpoch: this.overlayEpoch,
          drillEpoch: this.drillEpoch,
          zoomEpoch: this.zoomEpoch,
          zoomOp: this.zoomOp,
          focusEpoch: this.focusEpoch
        })
      }
      .width('100%')
      .layoutWeight(1)
      .backgroundColor('#E7EEEA')

      Text(this.detailText)
        .width('100%')
        .maxLines(4)
        .fontSize(typeCaption)
        .fontColor(inkSecondary)
        .backgroundColor(surfaceCard)
        .padding(10)

      Row({ space: 8 }) {
        Button('缩小').height(touchMin).backgroundColor('#355C7D').onClick(() => { this.bumpZoom(-1); })
        Button('放大').height(touchMin).backgroundColor('#355C7D').onClick(() => { this.bumpZoom(1); })
        Button('全览').height(touchMin).backgroundColor('#355C7D').onClick(() => { this.bumpZoom(2); })
        if (this.pickTarget.length > 0 && MapFrameStore.hasPick) {
          Button('确认选点并返回')
            .height(touchMin)
            .backgroundColor(brandPrimary)
            .onClick(() => {
              MapBridge.setPick(this.pickTarget, MapFrameStore.pickedX, MapFrameStore.pickedY);
              router.back();
            })
        }
      }
      .width('100%')
      .padding(12)
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#F4F7F6')
  }

  @Builder
  layerButton(title: string, key: string) {
    Button(title)
      .height(touchMin)
      .fontSize(typeBodySm)
      .borderRadius(radiusChip)
      .fontColor(this.layerOn(key) ? '#FFFFFF' : inkPrimary)
      .backgroundColor(this.layerOn(key) ? brandPrimary : surfaceCard)
      .onClick(() => {
        this.toggleLayer(key);
      })
  }

  private layerOn(key: string): boolean {
    if (key === 'obstacles') {
      return MapFrameStore.showObstacles;
    }
    if (key === 'zones') {
      return MapFrameStore.showZones;
    }
    if (key === 'sites') {
      return MapFrameStore.showSites;
    }
    if (key === 'routes') {
      return MapFrameStore.showRoutes;
    }
    return MapFrameStore.showLabels;
  }

  private toggleLayer(key: string): void {
    if (key === 'obstacles') {
      MapFrameStore.showObstacles = !MapFrameStore.showObstacles;
    } else if (key === 'zones') {
      MapFrameStore.showZones = !MapFrameStore.showZones;
    } else if (key === 'sites') {
      MapFrameStore.showSites = !MapFrameStore.showSites;
    } else if (key === 'routes') {
      MapFrameStore.showRoutes = !MapFrameStore.showRoutes;
    } else {
      MapFrameStore.showLabels = !MapFrameStore.showLabels;
    }
    this.overlayEpoch = this.overlayEpoch + 1;
  }

  private bumpZoom(op: number): void {
    this.zoomOp = op;
    this.zoomEpoch = this.zoomEpoch + 1;
  }

  private onStoredTap(): void {
    if (!this.pageVisible || MapFrameStore.owner !== 'enu') {
      return;
    }
    const x = MapFrameStore.readTapX();
    const y = MapFrameStore.readTapY();
    if (this.pickTarget.length > 0) {
      MapFrameStore.pickedX = Math.round(x * 10) / 10;
      MapFrameStore.pickedY = Math.round(y * 10) / 10;
      MapFrameStore.hasPick = true;
      this.detailText = (this.pickTarget === 'origin' ? '起点' : '终点') + '选点：E ' +
        String(MapFrameStore.pickedX) + ' m / N ' + String(MapFrameStore.pickedY) + ' m。确认后仅回填任务表单。';
      this.overlayEpoch = this.overlayEpoch + 1;
      return;
    }
    const zone = zoneAt(MapFrameStore.scene, x, y);
    if (zone !== null) {
      this.selectZone(zone);
      return;
    }
    const scene = MapFrameStore.scene;
    if (scene !== null) {
      for (let i = 0; i < scene.landing_sites.length; i++) {
        const site = scene.landing_sites[i];
        if (site.position.x_m !== null && site.position.y_m !== null) {
          const dx = x - site.position.x_m;
          const dy = y - site.position.y_m;
          if (Math.sqrt(dx * dx + dy * dy) <= Math.max(site.radius_m, 16)) {
            this.selectSite(site);
            return;
          }
        }
      }
    }
  }

  private selectZone(zone: GeoPolygon): void {
    MapFrameStore.selectedZoneId = zone.id;
    MapFrameStore.selectedSiteId = '';
    const active = this.isActive(zone.id);
    let text = zone.id + ' · ' + (active ? '当前快照已生效' : '当前快照未点名生效') + '\n高度：' +
      showNumber(zone.alt_min_m) + '–' + showNumber(zone.alt_max_m) + ' m\n几何类型：' + zone.kind;
    const event = this.findZoneEvent(zone.id);
    if (event !== null) {
      text += '\n生效：' + event.effective_from + '\n失效：' + showText(event.effective_until) +
        '\n来源：' + event.provenance.source + ' / ' + event.provenance.version +
        '\n' + (event.provenance.is_simulated ? '仿真数据，不是官方空域发布。' : '数据未标仿真，仍需核对原始来源。');
    } else {
      text += '\n没有对应生效事件；隐藏图层不会改变规划器或真实限制。';
    }
    this.detailText = text;
    this.overlayEpoch = this.overlayEpoch + 1;
  }

  private selectSite(site: LandingSite): void {
    MapFrameStore.selectedZoneId = '';
    MapFrameStore.selectedSiteId = site.site_id;
    this.detailText = site.site_id + ' · ' + (site.occupied ? '占用' : '空闲') + '\n半径：' + String(site.radius_m) +
      ' m\n可用：' + showText(site.available_from) + ' 至 ' + showText(site.available_until) +
      '\n来源：' + site.provenance.source + '\n几何与占用状态来自场景／快照，不代表真实备降批准。';
    this.overlayEpoch = this.overlayEpoch + 1;
  }

  private isActive(zoneId: string): boolean {
    for (let i = 0; i < MapFrameStore.activeZoneIds.length; i++) {
      if (MapFrameStore.activeZoneIds[i] === zoneId) {
        return true;
      }
    }
    return false;
  }

  private findZoneEvent(zoneId: string): RiskEvent | null {
    const snapshot = MapFrameStore.snapshot;
    if (snapshot === null) {
      return null;
    }
    for (let i = 0; i < snapshot.events.length; i++) {
      if (snapshot.events[i].zone_id === zoneId) {
        return snapshot.events[i];
      }
    }
    return null;
  }

  private load(): void {
    const source = Repository.get();
    source.getScene('v0').then((scene: SceneDocument) => {
      MapFrameStore.scene = scene;
      this.overlayEpoch = this.overlayEpoch + 1;
    }).catch((err: Object) => {
      AlertStore.recordFromError('ENU 示意场景', err);
    });
    if (this.taskId.length === 0) {
      return;
    }
    source.getTask(this.taskId).then((task: Task) => {
      MapFrameStore.task = task;
      this.overlayEpoch = this.overlayEpoch + 1;
    }).catch((err: Object) => {
      AlertStore.recordFromError('ENU 示意任务', err);
    });
    source.getLatestSnapshot(this.taskId).then((snapshot: RiskSnapshot) => {
      MapFrameStore.snapshot = snapshot;
      const ids: string[] = [];
      for (let i = 0; i < snapshot.events.length; i++) {
        const zoneId = snapshot.events[i].zone_id;
        if (zoneId !== null) {
          ids.push(zoneId);
        }
      }
      MapFrameStore.activeZoneIds = ids;
      this.overlayEpoch = this.overlayEpoch + 1;
    }).catch((err: Object) => {
      if (!(err instanceof ApiError && err.status === 404)) {
        AlertStore.recordFromError('ENU 示意快照', err);
      }
    });
    source.listRoutes(this.taskId).then((routes: RouteRecord[]) => {
      const currentId = MapFrameStore.route === null ? '' : MapFrameStore.route.route_id;
      let selected: RouteRecord | null = null;
      for (let i = 0; i < routes.length; i++) {
        if (routes[i].route_id === currentId) {
          selected = routes[i];
        }
      }
      if (selected === null && routes.length > 0) {
        selected = routes[routes.length - 1];
      }
      if (MapFrameStore.route === null) {
        MapFrameStore.route = selected;
      }
      this.overlayEpoch = this.overlayEpoch + 1;
    }).catch((err: Object) => {
      AlertStore.recordFromError('ENU 示意航线', err);
    });
  }
}
