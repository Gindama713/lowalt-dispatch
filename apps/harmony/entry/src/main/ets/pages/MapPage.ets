import { router } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';
import { AlertStore } from '../client/AlertStore';
import { AssistantClient } from '../client/AssistantClient';
import { DrillSession } from '../client/DrillSession';
import { MapBridge, MapFocus } from '../client/MapBridge';
import { readRawText } from '../client/RawFile';
import { Repository } from '../client/Repository';
import { SettingsStore } from '../client/SettingsStore';
import { MapFrameStore } from '../common/MapFrame';
import { enuToLngLat, formatLngLat, OFFLINE_IMAGE_REGISTERED } from '../common/EnuGeo';
import type { InsightRead, InsightRequest, PreviewRoute, RouteInsight, RoutePointFocus, WaypointTime } from '../model/assistant_types';
import {
  bindInsight,
  drillPause,
  drillReset,
  drillScrub,
  drillSetRate,
  drillSetSpeed,
  drillTick,
  drillToggle,
  elapsedLabel,
  FOCUS_CHANGED_NOTICE,
  insightRequestForEnu,
  matchMockInsight,
  previewInsightRequest,
  rehearsalClock,
  RouteEvidenceSketch,
  routeEnuWaypoints,
  sampleDrill
} from '../model/drill_preview';
import { ApiError } from '../model/errors';
import { unwrapPayload } from '../model/json_read';
import { zoneAt } from '../model/map_math';
import { showNumber, showText } from '../model/show';
import {
  GeoPolygon,
  LandingSite,
  RiskEvent,
  RiskSnapshot,
  RouteRecord,
  SceneDocument,
  Task
} from '../model/types';
import {
  actionSecondary,
  brandPrimary,
  inkPrimary,
  inkSecondary,
  radiusChip,
  radiusPanel,
  surfaceCard,
  surfaceCardMuted,
  touchMin,
  typeBody,
  typeBodySm,
  typeCaption
} from '../theme/DesignTokens';
import { EnuSketchCanvas } from '../view/EnuSketchCanvas';
import { GeoMapView } from '../view/GeoMapView';
import { HonestyTag } from '../view/HonestyTag';
import { TopBar } from '../view/TopBar';
import { WebGeoMap } from '../view/WebGeoMap';

interface MapParams {
  taskId?: string;
  routeId?: string;
  pickTarget?: string;
}

@Entry
@Component
struct MapPage {
  @State errorText: string = '';
  @State summary: string = '正在读取场景…';
  @State detailText: string = '点击限制区、备降点或下方条目查看详情。所有几何均为场景数据，不代表法定空域。';
  @State selectedZoneId: string = '';
  @State selectedSiteId: string = '';
  @State selectedRouteId: string = '';
  @State routes: RouteRecord[] = [];
  @State showObstacles: boolean = true;
  @State showZones: boolean = true;
  @State showSites: boolean = true;
  @State showRoutes: boolean = true;
  @State showLabels: boolean = true;
  @State pickTarget: string = '';
  @State pickedX: number = 0;
  @State pickedY: number = 0;
  @State hasPick: boolean = false;
  @State drillProfile: RouteInsight | null = null;
  @State drillSeconds: number = 0;
  @State drillPlaying: boolean = false;
  @State drillRate: number = 10;
  @State drillMessage: string = '';
  @State drillNotice: string = '';
  @State drillHttp: boolean = false;
  @State speedDraft: string = '';
  @State drillEvidence: RouteEvidenceSketch | null = null;
  @State drillDetailOpen: boolean = false;
  @State basemapStyle: string = 'street';
  @State shownTier: string = 'p2';
  @State probe: string = 'p0';
  @State overlayEpoch: number = 0;
  @State drillEpoch: number = 0;
  @State zoomEpoch: number = 0;
  @State zoomOp: number = 0;
  @State focusEpoch: number = 0;
  @State apiLevel: number = 20;
  @State satelliteHint: string = '';
  @State pageVisible: boolean = true;
  @StorageLink('mapTapSerial') @Watch('onStoredTap') mapTapSerial: number = 0;
  @StorageLink('mapTierSerial') @Watch('onTier') tierSerial: number = 0;
  @StorageLink('mapChromeSerial') @Watch('onChrome') chromeSerial: number = 0;
  private taskId: string = '';
  private requestedRouteId: string = '';
  private sceneDoc: SceneDocument | null = null;
  private taskDoc: Task | null = null;
  private routeDoc: RouteRecord | null = null;
  private snapshotDoc: RiskSnapshot | null = null;
  private previewDoc: PreviewRoute | null = null;
  private focusDoc: MapFocus | null = null;
  private insightToken: number = 0;
  private drillTimer: number = -1;
  private drillTickAt: number = 0;
  private activeZoneIds: string[] = [];

  aboutToAppear(): void {
    try {
      this.apiLevel = deviceInfo.sdkApiVersion;
    } catch (_err) {
      this.apiLevel = 20;
    }
    const raw = router.getParams() as MapParams;
    if (raw !== undefined && raw !== null) {
      if (raw.taskId !== undefined) {
        this.taskId = raw.taskId;
      }
      if (raw.routeId !== undefined) {
        this.requestedRouteId = raw.routeId;
      }
      if (raw.pickTarget !== undefined) {
        this.pickTarget = raw.pickTarget;
      }
    }
    this.previewDoc = MapBridge.getPreview();
    const bridged = MapBridge.consumeFocus();
    if (this.taskId.length === 0 && DrillSession.getTaskId().length > 0) {
      this.taskId = DrillSession.getTaskId();
      if (this.requestedRouteId.length === 0) {
        this.requestedRouteId = DrillSession.getRouteId();
      }
    }
    this.adoptSession(true);
    if (this.drillEvidence === null && bridged !== null) {
      this.focusDoc = bridged;
      this.detailText = bridged.label + ' · E ' + String(bridged.point[0]) + ' m / N ' +
        String(bridged.point[1]) + ' m。位置来自所选工具结果或演示地形，不代表实测。';
    }
    MapFrameStore.owner = 'map';
    this.load();
  }

  aboutToDisappear(): void {
    this.stopDrillTimer();
    DrillSession.setClock(drillPause(DrillSession.getClock()));
    this.drillPlaying = false;
  }

  onPageShow(): void {
    this.pageVisible = true;
    MapFrameStore.owner = 'map';
    this.showObstacles = MapFrameStore.showObstacles;
    this.showZones = MapFrameStore.showZones;
    this.showSites = MapFrameStore.showSites;
    this.showRoutes = MapFrameStore.showRoutes;
    this.showLabels = MapFrameStore.showLabels;
    if (MapFrameStore.route !== null && MapFrameStore.route.route_id !== this.selectedRouteId && this.selectedRouteId.length > 0) {
      this.routeDoc = MapFrameStore.route;
      this.selectedRouteId = MapFrameStore.route.route_id;
      this.loadInsight();
    }
    this.publish('overlay');
  }

  onPageHide(): void {
    this.pageVisible = false;
  }

  private publish(kind: string): void {
    MapFrameStore.scene = this.sceneDoc;
    MapFrameStore.task = this.taskDoc;
    MapFrameStore.route = this.routeDoc;
    MapFrameStore.snapshot = this.snapshotDoc;
    MapFrameStore.preview = this.previewDoc;
    MapFrameStore.focus = this.focusDoc;
    MapFrameStore.drillProfile = this.drillProfile;
    MapFrameStore.drillSeconds = this.drillSeconds;
    MapFrameStore.drillEvidence = this.drillEvidence;
    MapFrameStore.showObstacles = this.showObstacles;
    MapFrameStore.showZones = this.showZones;
    MapFrameStore.showSites = this.showSites;
    MapFrameStore.showRoutes = this.showRoutes;
    MapFrameStore.showLabels = this.showLabels;
    MapFrameStore.activeZoneIds = this.activeZoneIds;
    MapFrameStore.selectedZoneId = this.selectedZoneId;
    MapFrameStore.selectedSiteId = this.selectedSiteId;
    MapFrameStore.pickTarget = this.pickTarget;
    MapFrameStore.pickedX = this.pickedX;
    MapFrameStore.pickedY = this.pickedY;
    MapFrameStore.hasPick = this.hasPick;
    MapFrameStore.basemapStyle = this.basemapStyle;
    const profile = this.drillProfile;
    if (profile !== null && profile.frame === 'ENU') {
      MapFrameStore.drillPoint = sampleDrill(profile, this.drillSeconds).point;
    } else {
      MapFrameStore.drillPoint = null;
    }
    if (kind === 'drill') {
      this.drillEpoch = this.drillEpoch + 1;
      return;
    }
    this.overlayEpoch = this.overlayEpoch + 1;
    this.drillEpoch = this.drillEpoch + 1;
    if (kind === 'fit') {
      this.zoomOp = 2;
      this.zoomEpoch = this.zoomEpoch + 1;
    }
    if (kind === 'focus') {
      this.focusEpoch = this.focusEpoch + 1;
    }
  }

  private openEnu(): void {
    router.pushUrl({
      url: 'pages/EnuSketchPage',
      params: { taskId: this.taskId, routeId: this.selectedRouteId, pickTarget: this.pickTarget }
    });
  }

  private onChrome(): void {
    if (!this.pageVisible) {
      return;
    }
    const cmd = AppStorage.get('mapChromeCmd') as string;
    if (cmd === 'street') {
      this.basemapStyle = 'street';
      this.satelliteHint = '';
      this.publish('overlay');
    } else if (cmd === 'satellite') {
      if (this.shownTier === 'p0' && this.apiLevel < 20) {
        this.satelliteHint = '当前系统版本不支持卫星图';
        return;
      }
      this.basemapStyle = 'satellite';
      this.satelliteHint = '';
      this.publish('overlay');
    } else if (cmd === 'enu') {
      this.openEnu();
    }
  }

  private onTier(): void {
    const event = AppStorage.get('mapTierEvent') as string;
    if (event === 'p0-ok') {
      this.shownTier = 'p0';
      this.probe = 'done';
      if (this.apiLevel < 20 && this.basemapStyle === 'satellite') {
        this.basemapStyle = 'street';
        this.satelliteHint = '当前系统版本不支持卫星图';
      }
      this.publish('fit');
    } else if (event === 'p0-fail') {
      // 演示锁定离线地理底图。在线瓦片会被 OSM 拦截页替换，不能盖住 P2。
      this.probe = 'done';
      this.shownTier = 'p2';
    } else if (event === 'p1-ok') {
      this.shownTier = 'p2';
      this.probe = 'done';
      this.publish('fit');
    } else if (event === 'p1-fail') {
      this.shownTier = 'p2';
      this.probe = 'done';
    }
    const note = AppStorage.get('mapSatelliteNote') as string;
    if (typeof note === 'string' && note.length > 0) {
      this.satelliteHint = note;
    }
  }

  private onStoredTap(): void {
    if (!this.pageVisible || MapFrameStore.owner !== 'map') {
      return;
    }
    const x = MapFrameStore.readTapX();
    const y = MapFrameStore.readTapY();
    if (this.pickTarget.length > 0 && this.shownTier === 'p2' && !OFFLINE_IMAGE_REGISTERED) {
      this.detailText = '当前为离线底图，选点请在 ENU 示意中完成';
      return;
    }
    if (this.pickTarget.length > 0) {
      this.pickedX = Math.round(x * 10) / 10;
      this.pickedY = Math.round(y * 10) / 10;
      this.hasPick = true;
      const ll = enuToLngLat([this.pickedX, this.pickedY]);
      this.detailText = (this.pickTarget === 'origin' ? '起点' : '终点') + '选点：E ' + String(this.pickedX) +
        ' m / N ' + String(this.pickedY) + ' m\n显示坐标 ' + formatLngLat(ll) + '\n确认后仅回填任务表单，经纬度不写入规划。';
      this.publish('overlay');
      return;
    }
    const zone = zoneAt(this.sceneDoc, x, y);
    if (zone !== null) {
      this.selectZone(zone);
      return;
    }
    if (this.sceneDoc !== null) {
      for (let i = 0; i < this.sceneDoc.landing_sites.length; i++) {
        const site = this.sceneDoc.landing_sites[i];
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

  private satelliteEnabled(): boolean {
    return this.shownTier !== 'p0' || this.apiLevel >= 20;
  }

  private load(): void {
    const source = Repository.get();
    source.getScene('v0').then((scene: SceneDocument) => {
      this.sceneDoc = scene;
      this.summary = '障碍 ' + String(scene.counts.obstacles) + ' · 限制区 ' +
        String(scene.counts.restriction_zones) + ' · 备降点 ' + String(scene.counts.landing_sites);
      this.publish('fit');
    }).catch((err: Object) => {
      this.errorText = AlertStore.recordFromError('地图场景', err);
    });
    if (this.taskId.length === 0) {
      if (this.previewDoc !== null) {
        this.summary = 'Agent 几何预览 · ' + String(this.previewDoc.waypoint_count) + ' 航点 · 未下发';
        this.loadInsight();
      } else if (DrillSession.current().profile === null) {
        this.loadInsight();
      }
      return;
    }
    source.getTask(this.taskId).then((task: Task) => {
      this.taskDoc = task;
      this.publish('overlay');
    }).catch((err: Object) => {
      this.errorText = AlertStore.recordFromError('地图任务', err);
    });
    source.getLatestSnapshot(this.taskId).then((snapshot: RiskSnapshot) => {
      this.snapshotDoc = snapshot;
      const ids: string[] = [];
      for (let i = 0; i < snapshot.events.length; i++) {
        const zoneId = snapshot.events[i].zone_id;
        if (zoneId !== null) {
          ids.push(zoneId);
        }
      }
      this.activeZoneIds = ids;
      this.publish('overlay');
    }).catch((err: Object) => {
      if (!(err instanceof ApiError && err.status === 404)) {
        this.errorText = AlertStore.recordFromError('地图快照', err);
      }
    });
    source.listRoutes(this.taskId).then((routes: RouteRecord[]) => {
      this.routes = routes;
      let selected: RouteRecord | null = null;
      for (let i = 0; i < routes.length; i++) {
        if (routes[i].route_id === this.requestedRouteId) {
          selected = routes[i];
        }
      }
      if (selected === null && routes.length > 0) {
        selected = routes[routes.length - 1];
      }
      this.routeDoc = selected;
      this.selectedRouteId = selected === null ? '' : selected.route_id;
      this.publish('fit');
      this.loadInsight();
    }).catch((err: Object) => {
      this.errorText = AlertStore.recordFromError('地图航线', err);
    });
  }


  private isActive(zoneId: string): boolean {
    for (let i = 0; i < this.activeZoneIds.length; i++) {
      if (this.activeZoneIds[i] === zoneId) {
        return true;
      }
    }
    return false;
  }

  private selectZone(zone: GeoPolygon): void {
    this.selectedZoneId = zone.id;
    this.selectedSiteId = '';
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
    this.publish('overlay');
  }

  private findZoneEvent(zoneId: string): RiskEvent | null {
    if (this.snapshotDoc === null) {
      return null;
    }
    for (let i = 0; i < this.snapshotDoc.events.length; i++) {
      if (this.snapshotDoc.events[i].zone_id === zoneId) {
        return this.snapshotDoc.events[i];
      }
    }
    return null;
  }

  private selectSite(site: LandingSite): void {
    this.selectedZoneId = '';
    this.selectedSiteId = site.site_id;
    this.detailText = site.site_id + ' · ' + (site.occupied ? '占用' : '空闲') + '\n半径：' + String(site.radius_m) +
      ' m\n可用：' + showText(site.available_from) + ' 至 ' + showText(site.available_until) +
      '\n来源：' + site.provenance.source + '\n几何与占用状态来自场景／快照，不代表真实备降批准。';
    this.publish('overlay');
  }


  private adoptSession(recenter: boolean): void {
    const snapshot = DrillSession.current();
    this.drillProfile = snapshot.profile;
    this.drillSeconds = snapshot.clock.seconds;
    this.drillPlaying = snapshot.clock.playing;
    this.drillRate = snapshot.clock.rate;
    this.drillMessage = snapshot.message;
    this.drillEvidence = snapshot.evidence;
    this.drillHttp = SettingsStore.load().mode === 'http';
    if (snapshot.evidence === null && this.focusDoc !== null && this.focusDoc.label.indexOf('规划演练') >= 0) {
      this.focusDoc = null;
    }
    if (snapshot.evidence !== null) {
      this.drillNotice = '';
      this.drillDetailOpen = true;
      if (snapshot.evidence.drawOnEnu) {
        this.focusDoc = {
          point: [snapshot.evidence.point[0], snapshot.evidence.point[1]],
          label: '航点 ' + String(snapshot.evidence.waypoint) + ' · 规划演练'
        };
        this.detailText = '规划演练 · 未下发\n航点 ' + String(snapshot.evidence.waypoint) + '\n' +
          snapshot.evidence.reason + '\n' + snapshot.evidence.basis;
      } else {
        this.detailText = '规划演练 · 未下发\n航点 ' + String(snapshot.evidence.waypoint) +
          '\n坐标不在局部 ENU 草图内，本期不落图。\n' + snapshot.evidence.reason + '\n' + snapshot.evidence.basis;
      }
    }
    if (this.drillPlaying) {
      this.startDrillTimer();
    } else {
      this.stopDrillTimer();
    }
    this.publish(recenter ? 'focus' : 'overlay');
  }

  private loadInsight(): void {
    const speed = DrillSession.getClock().speed;
    let request: InsightRequest | null = null;
    let routeId = '';
    let taskId = '';
    if (this.routeDoc !== null && this.routeDoc.found) {
      const source = this.routeDoc.planner_entry.length > 0 ? this.routeDoc.planner_entry : this.routeDoc.algorithm;
      request = insightRequestForEnu(this.routeDoc.route_id, this.routeDoc.task_id, source,
        routeEnuWaypoints(this.routeDoc), speed);
      routeId = this.routeDoc.route_id;
      taskId = this.routeDoc.task_id;
    }
    if (request === null && this.previewDoc !== null) {
      request = previewInsightRequest(this.previewDoc, speed);
      if (request !== null) {
        routeId = request.route_id;
      }
    }
    const token = this.insightToken + 1;
    this.insightToken = token;
    if (request === null) {
      this.failInsight(token, routeId, taskId, '没有可演练的局部 ENU 航线。');
      return;
    }
    const body = request;
    const settings = SettingsStore.load();
    this.drillHttp = settings.mode === 'http';
    if (settings.mode !== 'http') {
      this.applyLocalInsight(token, routeId, taskId, body);
      return;
    }
    this.drillMessage = '正在读取规划演练…';
    let client: AssistantClient;
    try {
      client = new AssistantClient(settings.assistantBase);
    } catch (err) {
      const caught: Object = err as Object;
      const message = caught instanceof Error ? caught.message : '助手地址不可用';
      this.failInsight(token, routeId, taskId, message);
      return;
    }
    client.navigationInsight(body).then((read: InsightRead) => {
      if (token !== this.insightToken) {
        return;
      }
      DrillSession.replace(routeId, taskId, bindInsight(read, body));
      this.adoptSession(DrillSession.getEvidence() !== null);
    }).catch((err: Object) => {
      if (token !== this.insightToken) {
        return;
      }
      const message = err instanceof Error ? err.message : '航线时序不可用';
      this.failInsight(token, routeId, taskId, message);
    });
  }

  private applyLocalInsight(token: number, routeId: string, taskId: string, request: InsightRequest): void {
    try {
      const read = matchMockInsight(unwrapPayload(readRawText('mock/insight_v1.json')), request);
      if (token !== this.insightToken) {
        return;
      }
      DrillSession.replace(routeId, taskId, read);
      this.adoptSession(DrillSession.getEvidence() !== null);
    } catch (err) {
      const caught: Object = err as Object;
      const message = caught instanceof Error ? caught.message : '示例演练样例无法解析';
      this.failInsight(token, routeId, taskId, message);
    }
  }

  private failInsight(token: number, routeId: string, taskId: string, message: string): void {
    if (token !== this.insightToken) {
      return;
    }
    const failed: InsightRead = {
      playable: false,
      status: 'unavailable',
      reason: message,
      profile: null
    };
    DrillSession.replace(routeId, taskId, failed);
    this.adoptSession(false);
  }

  private locateWaypoint(waypoint: number): void {
    const profile = this.drillProfile;
    if (profile === null) {
      return;
    }
    const target: RoutePointFocus = {
      route_id: profile.route_id,
      inspection_digest: profile.inspection_digest,
      waypoint: waypoint
    };
    if (!DrillSession.focusWaypoint(target)) {
      this.drillNotice = FOCUS_CHANGED_NOTICE;
      return;
    }
    this.drillNotice = '';
    this.drillDetailOpen = true;
    this.adoptSession(true);
  }

  private toggleDrill(): void {
    const profile = this.drillProfile;
    if (profile === null) {
      return;
    }
    const next = drillToggle(DrillSession.getClock(), profile.duration_s);
    DrillSession.setClock(next);
    this.drillSeconds = next.seconds;
    this.drillPlaying = next.playing;
    if (next.playing) {
      this.startDrillTimer();
    } else {
      this.stopDrillTimer();
    }
    this.publish('drill');
  }

  private resetDrill(): void {
    const next = drillReset(DrillSession.getClock());
    DrillSession.setClock(next);
    this.drillSeconds = next.seconds;
    this.drillPlaying = false;
    this.stopDrillTimer();
    this.publish('drill');
  }

  private scrubDrill(value: number): void {
    const profile = this.drillProfile;
    if (profile === null) {
      return;
    }
    const next = drillScrub(DrillSession.getClock(), value, profile.duration_s);
    DrillSession.setClock(next);
    this.drillSeconds = next.seconds;
    this.drillPlaying = false;
    this.stopDrillTimer();
    this.publish('drill');
  }

  private setDrillRate(rate: number): void {
    const next = drillSetRate(DrillSession.getClock(), rate);
    DrillSession.setClock(next);
    this.drillRate = next.rate;
  }

  private commitSpeed(text: string): void {
    if (text.length === 0) {
      if (DrillSession.getClock().speed === null) {
        return;
      }
      DrillSession.setClock(drillSetSpeed(DrillSession.getClock(), null));
      this.drillPlaying = false;
      this.stopDrillTimer();
      this.loadInsight();
      return;
    }
    const parsed = Number(text);
    if (!Number.isFinite(parsed) || parsed < 0.5 || parsed > 100) {
      return;
    }
    if (DrillSession.getClock().speed === parsed) {
      return;
    }
    DrillSession.setClock(drillSetSpeed(DrillSession.getClock(), parsed));
    this.drillPlaying = false;
    this.stopDrillTimer();
    this.loadInsight();
  }

  private clearEvidence(): void {
    const current = DrillSession.current();
    DrillSession.apply({
      routeId: current.routeId,
      taskId: current.taskId,
      profile: current.profile,
      clock: current.clock,
      evidence: null,
      message: current.message
    });
    this.drillEvidence = null;
    this.focusDoc = null;
    this.publish('overlay');
  }

  private startDrillTimer(): void {
    this.stopDrillTimer();
    this.drillTickAt = Date.now();
    this.drillTimer = setInterval(() => {
      const now = Date.now();
      const wall = (now - this.drillTickAt) / 1000;
      this.drillTickAt = now;
      const duration = this.drillProfile === null ? 0 : this.drillProfile.duration_s;
      const next = drillTick(DrillSession.getClock(), wall, duration);
      DrillSession.setClock(next);
      this.drillSeconds = next.seconds;
      this.drillPlaying = next.playing;
      if (!next.playing) {
        this.stopDrillTimer();
      }
      this.publish('drill');
    }, 100);
  }

  private stopDrillTimer(): void {
    if (this.drillTimer >= 0) {
      clearInterval(this.drillTimer);
      this.drillTimer = -1;
    }
  }

  private rehearsalStatus(): string {
    const profile = this.drillProfile;
    if (profile === null) {
      return '';
    }
    const sample = sampleDrill(profile, this.drillSeconds);
    let place = '坐标不在 ENU 草图内';
    let geo = '显示坐标';
    if (profile.frame === 'ENU' && sample.point !== null) {
      place = 'E ' + oneDecimal(sample.point[0]) + ' / N ' + oneDecimal(sample.point[1]) + ' m';
      geo = '显示坐标 ' + formatLngLat(enuToLngLat(sample.point));
    }
    return geo + '  ·  ' + place + '\n' + rehearsalClock(sample.at) + '  +' + elapsedLabel(this.drillSeconds) +
      '  ·  航段 ' + String(sample.index + 1) + '  ·  ' + oneDecimal(sample.fraction * 100) + '%';
  }

  @Builder
  rateButton(rate: number) {
    Button(String(rate) + '×')
      .layoutWeight(1)
      .height(touchMin)
      .fontSize(typeBodySm)
      .fontColor(this.drillRate === rate ? '#FFFFFF' : inkSecondary)
      .backgroundColor(this.drillRate === rate ? brandPrimary : surfaceCardMuted)
      .onClick(() => {
        this.setDrillRate(rate);
      })
  }

  @Builder
  drillPanel() {
    Column() {
      Row() {
        Text('航线时序')
          .fontSize(typeBody)
          .fontWeight(FontWeight.Medium)
          .fontColor(inkPrimary)
          .layoutWeight(1)
        HonestyTag({ text: '规划演练 · 未下发', kind: 'rehearsal' })
        HonestyTag({ text: '仿真', kind: 'simulation' })
          .margin({ left: 6 })
        Text(this.drillDetailOpen ? '收起' : '详情')
          .fontSize(typeCaption)
          .fontColor(brandPrimary)
          .height(touchMin)
          .constraintSize({ minWidth: touchMin })
          .textAlign(TextAlign.Center)
          .margin({ left: 4 })
          .onClick(() => {
            this.drillDetailOpen = !this.drillDetailOpen;
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Text('不是实时遥测，也不会下发。')
        .width('100%')
        .fontSize(typeCaption)
        .fontColor(inkSecondary)

      if (this.drillProfile === null) {
        Text(this.drillMessage.length === 0 ? '正在读取规划演练…' : this.drillMessage)
          .width('100%')
          .fontSize(typeBodySm)
          .fontColor(inkSecondary)
          .margin({ top: 6 })
      } else {
        Text(this.rehearsalStatus())
          .width('100%')
          .fontSize(typeBodySm)
          .fontColor(inkPrimary)
          .margin({ top: 4 })
        Row({ space: 6 }) {
          Button(this.drillPlaying ? '暂停' : '播放')
            .layoutWeight(1)
            .height(touchMin)
            .fontSize(typeBody)
            .backgroundColor(brandPrimary)
            .onClick(() => {
              this.toggleDrill();
            })
          Button('重置')
            .layoutWeight(1)
            .height(touchMin)
            .fontSize(typeBody)
            .backgroundColor(actionSecondary)
            .onClick(() => {
              this.resetDrill();
            })
        }
        .width('100%')
        .margin({ top: 6 })
        Row({ space: 6 }) {
          this.rateButton(1)
          this.rateButton(10)
          this.rateButton(30)
          this.rateButton(60)
        }
        .width('100%')
        .margin({ top: 6 })
        Slider({
          value: this.drillSeconds,
          min: 0,
          max: this.drillProfile.duration_s,
          step: 0.1,
          style: SliderStyle.InSet
        })
          .showTips(false)
          .width('100%')
          .selectedColor(brandPrimary)
          .margin({ top: 4 })
          .onChange((value: number, _mode: SliderChangeMode) => {
            this.scrubDrill(value);
          })

        if (this.drillDetailOpen) {
          Scroll() {
            Column() {
              Text(this.drillProfile.timing_source)
                .width('100%')
                .fontSize(typeCaption)
                .fontColor(inkSecondary)
                .margin({ top: 4 })
              Text(this.drillProfile.limitation)
                .width('100%')
                .fontSize(typeCaption)
                .fontColor(inkSecondary)
                .margin({ top: 2 })
              if (this.drillNotice.length > 0) {
                Text(this.drillNotice)
                  .width('100%')
                  .fontSize(typeCaption)
                  .fontColor('#7A4E00')
                  .margin({ top: 2 })
              }
              Text('起飞 ' + rehearsalClock(this.drillProfile.departure_at) + '  ·  预计到达 ' +
                rehearsalClock(this.drillProfile.arrival_at))
                .width('100%')
                .fontSize(typeCaption)
                .fontColor(inkSecondary)
                .margin({ top: 4 })
              if (this.drillHttp) {
                TextInput({ text: this.speedDraft, placeholder: '演练地速覆盖值 m/s，空则用保存结果' })
                  .width('100%')
                  .height(touchMin)
                  .margin({ top: 6 })
                  .onChange((value: string) => {
                    this.speedDraft = value;
                    this.commitSpeed(value);
                  })
              } else {
                Text('示例样例使用文件中的时刻，手机端不重算地速。')
                  .width('100%')
                  .fontSize(typeCaption)
                  .fontColor(inkSecondary)
                  .margin({ top: 4 })
              }
              if (this.drillEvidence !== null) {
                Text('航点 ' + String(this.drillEvidence.waypoint) + ' · 直连核对')
                  .width('100%')
                  .fontSize(typeBodySm)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(inkPrimary)
                  .margin({ top: 6 })
                Text(this.drillEvidence.reason)
                  .width('100%')
                  .fontSize(typeCaption)
                  .fontColor(inkPrimary)
                  .margin({ top: 2 })
                Text(this.drillEvidence.basis)
                  .width('100%')
                  .fontSize(typeCaption)
                  .fontColor(inkSecondary)
                  .margin({ top: 2 })
                Text('蓝线：原折线段。虚线：直连假设。本期不画建筑范围。')
                  .width('100%')
                  .fontSize(typeCaption)
                  .fontColor(inkSecondary)
                  .margin({ top: 2 })
                Button('清除航点定位')
                  .height(touchMin)
                  .fontSize(typeBodySm)
                  .fontColor(inkSecondary)
                  .backgroundColor('#00000000')
                  .border({ width: 1, color: inkSecondary })
                  .margin({ top: 4 })
                  .onClick(() => {
                    this.clearEvidence();
                  })
              }
              ForEach(this.drillProfile.waypoint_times, (row: WaypointTime) => {
                Row() {
                  Text('航点 ' + String(row.waypoint) + '  +' + elapsedLabel(row.elapsed_s) + '  ' +
                    rehearsalClock(row.at))
                    .layoutWeight(1)
                    .fontSize(typeCaption)
                    .fontColor(inkSecondary)
                  Button('定位航点 ' + String(row.waypoint))
                    .height(touchMin)
                    .fontSize(typeCaption)
                    .backgroundColor(actionSecondary)
                    .onClick(() => {
                      this.locateWaypoint(row.waypoint);
                    })
                }
                .width('100%')
                .margin({ top: 4 })
              }, (row: WaypointTime) => String(row.waypoint))
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .constraintSize({ maxHeight: 280 })
          .margin({ top: 4 })
          .scrollBar(BarState.Auto)
        }
      }
    }
    .width('100%')
    .padding(12)
    .margin({ left: 12, right: 12, bottom: 12 })
    .backgroundColor(surfaceCard)
    .borderRadius(radiusPanel)
    .backgroundBlurStyle(BlurStyle.Thin)
    .alignItems(HorizontalAlign.Start)
    .constraintSize({ maxHeight: this.drillDetailOpen ? '48%' : 250 })
  }

  @Builder
  layerButton(title: string, key: string) {
    Button(title)
      .height(touchMin)
      .fontSize(typeCaption)
      .borderRadius(radiusChip)
      .fontColor(this.layerOn(key) ? '#FFFFFF' : inkSecondary)
      .backgroundColor(this.layerOn(key) ? brandPrimary : surfaceCard)
      .onClick(() => {
        if (key === 'obstacles') {
          this.showObstacles = !this.showObstacles;
        } else if (key === 'zones') {
          this.showZones = !this.showZones;
        } else if (key === 'sites') {
          this.showSites = !this.showSites;
        } else if (key === 'routes') {
          this.showRoutes = !this.showRoutes;
        } else {
          this.showLabels = !this.showLabels;
        }
        this.publish('overlay');
      })
  }

  private layerOn(key: string): boolean {
    if (key === 'obstacles') {
      return this.showObstacles;
    }
    if (key === 'zones') {
      return this.showZones;
    }
    if (key === 'sites') {
      return this.showSites;
    }
    if (key === 'routes') {
      return this.showRoutes;
    }
    return this.showLabels;
  }

  @Builder
  zoomButton(title: string, op: number) {
    Button(title)
      .width(touchMin)
      .height(touchMin)
      .fontSize(typeCaption)
      .backgroundColor(surfaceCard)
      .fontColor(inkPrimary)
      .onClick(() => {
        this.zoomOp = op;
        this.zoomEpoch = this.zoomEpoch + 1;
      })
  }

  build() {
    Stack() {
      EnuSketchCanvas({
        showBasemap: true,
        interactive: this.shownTier === 'p2',
        basemapStyle: this.basemapStyle,
        overlayEpoch: this.overlayEpoch,
        drillEpoch: this.drillEpoch,
        zoomEpoch: this.zoomEpoch,
        zoomOp: this.zoomOp,
        focusEpoch: this.focusEpoch
      })
        .width('100%')
        .height('100%')

      if (this.probe === 'p0' || this.shownTier === 'p0') {
        GeoMapView({
          shown: this.shownTier === 'p0',
          basemapStyle: this.basemapStyle,
          overlayEpoch: this.overlayEpoch,
          drillEpoch: this.drillEpoch,
          zoomEpoch: this.zoomEpoch,
          zoomOp: this.zoomOp,
          focusEpoch: this.focusEpoch
        })
          .width('100%')
          .height('100%')
          .opacity(this.shownTier === 'p0' ? 1 : 0)
          .hitTestBehavior(this.shownTier === 'p0' ? HitTestMode.Default : HitTestMode.None)
      }

      if (this.probe === 'p1' || this.shownTier === 'p1') {
        WebGeoMap({
          shown: this.shownTier === 'p1',
          basemapStyle: this.basemapStyle,
          overlayEpoch: this.overlayEpoch,
          drillEpoch: this.drillEpoch,
          zoomEpoch: this.zoomEpoch,
          zoomOp: this.zoomOp,
          focusEpoch: this.focusEpoch
        })
          .width('100%')
          .height('100%')
          .opacity(this.shownTier === 'p1' ? 1 : 0)
          .hitTestBehavior(this.shownTier === 'p1' ? HitTestMode.Default : HitTestMode.None)
      }

      Column() {
        TopBar({
          title: this.pickTarget.length > 0 ? '地图选点' : '空域与航线地图',
          showBack: true,
          showBackgroundToggle: false,
          showMapTools: true,
          mapStyle: this.basemapStyle,
          satelliteEnabled: this.satelliteEnabled()
        })
        if (this.satelliteHint.length > 0) {
          Text(this.satelliteHint)
            .width('100%')
            .fontSize(typeCaption)
            .fontColor('#7A4E00')
            .backgroundColor('#FFF4D6')
            .padding({ left: 16, right: 16, top: 4, bottom: 4 })
        }
        if (this.errorText.length > 0) {
          Text(this.errorText)
            .width('100%')
            .fontSize(typeBodySm)
            .fontColor('#B42318')
            .backgroundColor('#E6FFF0F0')
            .padding({ left: 16, right: 16, top: 4, bottom: 4 })
        }
        Text(this.summary)
          .width('100%')
          .fontSize(typeCaption)
          .fontColor(inkSecondary)
          .backgroundColor('#F5FFFFFF')
          .padding({ left: 16, right: 16, top: 4, bottom: 4 })
          .maxLines(1)
        Scroll() {
          Row({ space: 6 }) {
            this.layerButton('障碍', 'obstacles')
            this.layerButton('禁飞区', 'zones')
            this.layerButton('备降点', 'sites')
            this.layerButton('航线', 'routes')
            this.layerButton('标注', 'labels')
            if (this.sceneDoc !== null) {
              ForEach(this.sceneDoc.restriction_zones, (zone: GeoPolygon) => {
                Button(zone.id + (this.isActive(zone.id) ? ' · 生效' : ''))
                  .height(touchMin)
                  .fontSize(typeCaption)
                  .backgroundColor(this.selectedZoneId === zone.id ? '#C43E3E' : surfaceCard)
                  .fontColor(this.selectedZoneId === zone.id ? '#FFFFFF' : inkSecondary)
                  .onClick(() => {
                    this.selectZone(zone);
                  })
              }, (zone: GeoPolygon) => zone.id)
              ForEach(this.sceneDoc.landing_sites, (site: LandingSite) => {
                Button(site.site_id)
                  .height(touchMin)
                  .fontSize(typeCaption)
                  .backgroundColor(this.selectedSiteId === site.site_id ? brandPrimary : surfaceCard)
                  .fontColor(this.selectedSiteId === site.site_id ? '#FFFFFF' : inkSecondary)
                  .onClick(() => {
                    this.selectSite(site);
                  })
              }, (site: LandingSite) => site.site_id)
            }
            ForEach(this.routes, (route: RouteRecord) => {
              Button(route.plan_version + ' · ' + (route.found ? '有航线' : '无解'))
                .height(touchMin)
                .fontSize(typeCaption)
                .backgroundColor(this.selectedRouteId === route.route_id ? brandPrimary : surfaceCard)
                .fontColor(this.selectedRouteId === route.route_id ? '#FFFFFF' : inkSecondary)
                .onClick(() => {
                  this.routeDoc = route;
                  this.selectedRouteId = route.route_id;
                  this.detailText = route.route_id + ' · ' + route.algorithm + '\n长度：' + showNumber(route.length_m) +
                    ' m\n快照：' + route.snapshot_id + '\n余量：' + route.margin_status + '；' + route.margin_detail;
                  this.publish('overlay');
                  this.loadInsight();
                })
            }, (route: RouteRecord) => route.route_id)
          }
          .padding({ left: 12, right: 12 })
        }
        .width('100%')
        .height(touchMin)
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)

        Row() {
          Blank()
            .layoutWeight(1)
            .hitTestBehavior(HitTestMode.None)
          Column({ space: 8 }) {
            this.zoomButton('＋', 1)
            this.zoomButton('－', -1)
            this.zoomButton('全览', 2)
            if (this.previewDoc !== null) {
              Button('清除预览')
                .constraintSize({ minWidth: touchMin, minHeight: touchMin })
                .fontSize(typeCaption)
                .backgroundColor(surfaceCard)
                .fontColor(inkPrimary)
                .onClick(() => {
                  this.previewDoc = null;
                  MapBridge.setPreview(null);
                  this.loadInsight();
                  this.publish('fit');
                })
            }
          }
          .margin({ top: 8, right: 8 })
        }
        .width('100%')
        .layoutWeight(1)
        .hitTestBehavior(HitTestMode.Transparent)

        if (this.detailText.length > 0) {
          Text(this.detailText)
            .width('92%')
            .maxLines(3)
            .fontSize(typeCaption)
            .fontColor(inkPrimary)
            .backgroundColor(surfaceCard)
            .borderRadius(radiusChip)
            .padding(8)
            .margin({ left: 12, bottom: 6 })
        }

        Column() {
          Row({ space: 6 }) {
            HonestyTag({ text: '显示锚点叠加 · 非测绘配准', kind: 'demo' })
            if (this.shownTier === 'p2') {
              HonestyTag({ text: '离线底图 · 演示用', kind: 'unavailable' })
            }
          }
          .width('100%')
          .padding({ left: 12, right: 12 })
          Text(this.creditLine())
            .width('100%')
            .fontSize(typeCaption)
            .fontColor(inkSecondary)
            .margin({ left: 12, top: 4, bottom: 4 })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .hitTestBehavior(HitTestMode.Transparent)

        if (this.pickTarget.length === 0) {
          this.drillPanel()
        } else {
          Column() {
            if (!OFFLINE_IMAGE_REGISTERED && this.shownTier === 'p2') {
              Text('当前为离线底图，选点请在 ENU 示意中完成')
                .width('100%')
                .fontSize(typeBodySm)
                .fontColor('#7A4E00')
                .margin({ bottom: 6 })
              Button('到 ENU 示意选点')
                .width('100%')
                .height(touchMin)
                .backgroundColor(actionSecondary)
                .onClick(() => {
                  this.openEnu();
                })
            } else {
              Text(this.pickLine())
                .width('100%')
                .fontSize(typeBodySm)
                .fontColor(inkPrimary)
              Text(this.pickSubLine())
                .width('100%')
                .fontSize(typeCaption)
                .fontColor(inkSecondary)
                .margin({ top: 2 })
              Button('确认选点并返回')
                .width('100%')
                .height(touchMin)
                .margin({ top: 8 })
                .backgroundColor(brandPrimary)
                .enabled(this.hasPick)
                .onClick(() => {
                  MapBridge.setPick(this.pickTarget, this.pickedX, this.pickedY);
                  router.back();
                })
            }
          }
          .width('100%')
          .padding(12)
          .margin({ left: 12, right: 12, bottom: 12 })
          .backgroundColor(surfaceCard)
          .borderRadius(radiusPanel)
        }
      }
      .width('100%')
      .height('100%')
      .hitTestBehavior(HitTestMode.Transparent)
    }
    .width('100%')
    .height('100%')
  }

  private creditLine(): string {
    if (this.shownTier === 'p0') {
      return '华为地图 · 底图署名以 Map Kit 为准';
    }
    if (this.basemapStyle === 'satellite') {
      return 'Sentinel-2 cloudless © EOX（CC BY 4.0）';
    }
    return '© OpenStreetMap contributors';
  }

  private pickLine(): string {
    if (!this.hasPick) {
      return '在地图上点选，回填的是 ENU 米。';
    }
    return 'E ' + oneDecimal(this.pickedX) + ' m / N ' + oneDecimal(this.pickedY) + ' m';
  }

  private pickSubLine(): string {
    if (!this.hasPick) {
      return '显示坐标在确认前随点击更新。经纬度不回写规划器。';
    }
    return '显示坐标 ' + formatLngLat(enuToLngLat([this.pickedX, this.pickedY]));
  }
}

function oneDecimal(value: number): string {
  const scaled = Math.round(value * 10) / 10;
  const text = String(scaled);
  return text.indexOf('.') < 0 ? text + '.0' : text;
}
