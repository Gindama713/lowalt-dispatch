import { webview } from '@kit.ArkWeb';
import { MapFrameStore } from '../common/MapFrame';
import { enuToLngLat, lngLatToEnu } from '../common/EnuGeo';
import { collectBounds } from '../model/map_math';
import { Position } from '../model/types';

let webReady: () => void = (): void => {};
let webFail: (reason: string) => void = (_reason: string): void => {};
let webTap: (payload: string) => void = (_payload: string): void => {};

class GeoJsBridge {
  onReady(): void {
    webReady();
  }

  onFailed(reason: string): void {
    webFail(reason);
  }

  onTap(payload: string): void {
    webTap(payload);
  }
}

function emitTier(event: string): void {
  AppStorage.setOrCreate('mapTierEvent', event);
  const current = AppStorage.get('mapTierSerial') as number;
  const next = typeof current === 'number' ? current + 1 : 1;
  AppStorage.setOrCreate('mapTierSerial', next);
}

/**
 * P1：Web 组件里的栅格街道/卫星底图（CARTO 需要密钥，这里用 OSM 与 EOX，WGS84 直叠）。
 * WebGL 不可用时不加载 MapLibre。瓦片失败则通知页面进入 P2，不回灰格。
 */
@Component
export struct WebGeoMap {
  @Prop shown: boolean = false;
  @Prop @Watch('onStyle') basemapStyle: string = 'street';
  @Prop @Watch('onOverlay') overlayEpoch: number = 0;
  @Prop @Watch('onDrill') drillEpoch: number = 0;
  @Prop @Watch('onZoom') zoomEpoch: number = 0;
  @Prop zoomOp: number = 0;
  @Prop @Watch('onFocusEpoch') focusEpoch: number = 0;
  private controller: webview.WebviewController = new webview.WebviewController();
  private bridge: GeoJsBridge = new GeoJsBridge();
  private ready: boolean = false;
  private finished: boolean = false;

  aboutToAppear(): void {
    webReady = (): void => {
      this.markReady();
    };
    webFail = (_reason: string): void => {
      this.markFailed();
    };
    webTap = (payload: string): void => {
      this.markTap(payload);
    };
  }

  aboutToDisappear(): void {
    webReady = (): void => {};
    webFail = (_reason: string): void => {};
    webTap = (_payload: string): void => {};
  }

  onStyle(): void {
    this.pushStyle();
  }

  onOverlay(): void {
    this.pushOverlays();
    this.pushDrill();
  }

  onDrill(): void {
    this.pushDrill();
  }

  onZoom(): void {
    if (!this.shown || !this.ready) {
      return;
    }
    if (this.zoomOp === 2) {
      this.pushFit();
      return;
    }
    if (this.zoomOp === 1 || this.zoomOp === -1) {
      this.run("window.aerisZoom('" + String(this.zoomOp) + "')");
    }
  }

  onFocusEpoch(): void {
    const focus = MapFrameStore.focus;
    if (!this.ready || focus === null) {
      return;
    }
    const ll = enuToLngLat(focus.point);
    this.run('window.aerisFocus(' + JSON.stringify(JSON.stringify(ll)) + ')');
  }

  build() {
    Web({ src: $rawfile('geomap/map.html'), controller: this.controller })
      .width('100%')
      .height('100%')
      .javaScriptAccess(true)
      .domStorageAccess(true)
      .imageAccess(true)
      .onlineImageAccess(true)
      .javaScriptProxy({
        object: this.bridge,
        name: 'HarmonyMap',
        methodList: ['onReady', 'onFailed', 'onTap'],
        controller: this.controller
      })
  }

  private markReady(): void {
    if (this.finished) {
      return;
    }
    this.ready = true;
    this.finished = true;
    this.pushStyle();
    this.pushOverlays();
    this.pushDrill();
    this.pushFit();
    emitTier('p1-ok');
  }

  private markFailed(): void {
    if (this.finished) {
      return;
    }
    this.finished = true;
    emitTier('p1-fail');
  }

  private markTap(payload: string): void {
    if (!this.shown) {
      return;
    }
    const parts = payload.split(',');
    if (parts.length < 2) {
      return;
    }
    const lng = Number(parts[0]);
    const lat = Number(parts[1]);
    if (!Number.isFinite(lng) || !Number.isFinite(lat)) {
      return;
    }
    const enu = lngLatToEnu([lng, lat]);
    MapFrameStore.publishTap(enu[0], enu[1]);
  }

  private pushStyle(): void {
    const style = this.basemapStyle === 'satellite' ? 'satellite' : 'street';
    this.run("window.aerisSetStyle('" + style + "')");
  }

  private pushOverlays(): void {
    const payload = encodeURIComponent(this.overlayText());
    this.run("window.aerisSetOverlays(decodeURIComponent('" + payload + "'))");
  }

  private pushDrill(): void {
    const point = MapFrameStore.drillPoint;
    const body = point === null ? 'null' : JSON.stringify(enuToLngLat(point));
    this.run("window.aerisSetDrill(decodeURIComponent('" + encodeURIComponent(body) + "'))");
  }

  private pushFit(): void {
    const preview = MapFrameStore.preview === null ? [] : MapFrameStore.preview.waypoints;
    const bounds = collectBounds(MapFrameStore.scene, MapFrameStore.task, MapFrameStore.route, preview);
    const sw = enuToLngLat([bounds.minX, bounds.minY]);
    const ne = enuToLngLat([bounds.maxX, bounds.maxY]);
    const box = JSON.stringify({ west: sw[0], south: sw[1], east: ne[0], north: ne[1] });
    this.run("window.aerisFit(decodeURIComponent('" + encodeURIComponent(box) + "'))");
  }

  private run(script: string): void {
    if (!this.ready) {
      return;
    }
    try {
      this.controller.runJavaScript(script);
    } catch (_err) {
      this.markFailed();
    }
  }

  private overlayText(): string {
    const lines: GeoLine[] = [];
    const polygons: GeoPoly[] = [];
    const points: GeoPoint[] = [];
    const scene = MapFrameStore.scene;
    if (scene !== null && MapFrameStore.showObstacles) {
      for (let i = 0; i < scene.obstacles.length; i++) {
        this.pushPoly(polygons, scene.obstacles[i].rings, 'rgba(120,132,140,0.50)', '#D9822B', 1.5);
      }
    }
    if (scene !== null && MapFrameStore.showZones) {
      for (let i = 0; i < scene.restriction_zones.length; i++) {
        const zone = scene.restriction_zones[i];
        const active = this.isActive(zone.id);
        this.pushPoly(polygons, zone.rings, active ? 'rgba(196,62,62,0.30)' : 'rgba(196,62,62,0.20)', '#C43E3E',
          MapFrameStore.selectedZoneId === zone.id ? 3 : 1.5);
      }
    }
    if (scene !== null && MapFrameStore.showSites) {
      for (let i = 0; i < scene.landing_sites.length; i++) {
        const site = scene.landing_sites[i];
        if (site.position.x_m !== null && site.position.y_m !== null) {
          const ll = enuToLngLat([site.position.x_m, site.position.y_m]);
          points.push({
            lng: ll[0],
            lat: ll[1],
            color: site.occupied ? '#E07A3D' : '#1F8A70',
            radius: 6,
            label: MapFrameStore.showLabels ? site.site_id : ''
          });
        }
      }
    }
    if (MapFrameStore.showRoutes && MapFrameStore.route !== null) {
      const path: number[][] = [];
      for (let i = 0; i < MapFrameStore.route.waypoints.length; i++) {
        const point = MapFrameStore.route.waypoints[i];
        if (point.x_m !== null && point.y_m !== null) {
          path.push(enuToLngLat([point.x_m, point.y_m]));
        }
      }
      lines.push({ points: path, color: '#0B6E4F', width: 4 });
    }
    if (MapFrameStore.showRoutes && MapFrameStore.preview !== null) {
      const path: number[][] = [];
      for (let i = 0; i < MapFrameStore.preview.waypoints.length; i++) {
        const point = MapFrameStore.preview.waypoints[i];
        if (point.length >= 2) {
          path.push(enuToLngLat([point[0], point[1]]));
        }
      }
      lines.push({ points: path, color: '#7C3AED', width: 4 });
    }
    const evidence = MapFrameStore.drillEvidence;
    if (MapFrameStore.showRoutes && evidence !== null && evidence.drawOnEnu) {
      const path: number[][] = [];
      for (let i = 0; i < evidence.path.length; i++) {
        path.push(enuToLngLat(evidence.path[i]));
      }
      lines.push({ points: path, color: '#1D4E89', width: 4 });
      if (evidence.shortcut !== null) {
        const shortcut: number[][] = [];
        for (let i = 0; i < evidence.shortcut.length; i++) {
          shortcut.push(enuToLngLat(evidence.shortcut[i]));
        }
        lines.push({ points: shortcut, color: '#B54708', width: 2 });
      }
    }
    const task = MapFrameStore.task;
    if (task !== null) {
      this.pushEnd(points, task.origin, '起', '#1D4E89');
      this.pushEnd(points, task.destination, '终', '#7A2E0E');
    }
    return JSON.stringify({ lines: lines, polygons: polygons, points: points });
  }

  private pushPoly(out: GeoPoly[], rings: number[][][], fill: string, stroke: string, width: number): void {
    if (rings.length === 0) {
      return;
    }
    const points: number[][] = [];
    for (let i = 0; i < rings[0].length; i++) {
      if (rings[0][i].length >= 2) {
        points.push(enuToLngLat([rings[0][i][0], rings[0][i][1]]));
      }
    }
    out.push({ points: points, fill: fill, stroke: stroke, width: width });
  }

  private pushEnd(out: GeoPoint[], point: Position | null, title: string,
    color: string): void {
    if (point === null || point.x_m === null || point.y_m === null) {
      return;
    }
    const ll = enuToLngLat([point.x_m, point.y_m]);
    out.push({
      lng: ll[0],
      lat: ll[1],
      color: color,
      radius: 6,
      label: MapFrameStore.showLabels ? title : ''
    });
  }

  private isActive(zoneId: string): boolean {
    for (let i = 0; i < MapFrameStore.activeZoneIds.length; i++) {
      if (MapFrameStore.activeZoneIds[i] === zoneId) {
        return true;
      }
    }
    return false;
  }
}

interface GeoLine {
  points: number[][];
  color: string;
  width: number;
}

interface GeoPoly {
  points: number[][];
  fill: string;
  stroke: string;
  width: number;
}

interface GeoPoint {
  lng: number;
  lat: number;
  color: string;
  radius: number;
  label: string;
}
