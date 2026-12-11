import { image } from '@kit.ImageKit';
import { AppHost } from '../client/AppHost';
import { MapFrameStore } from '../common/MapFrame';
import { lngLatToEnu, OFFLINE_IMAGE_BOUNDS } from '../common/EnuGeo';
import { sampleDrill } from '../model/drill_preview';
import { collectBounds, MapBounds } from '../model/map_math';
import {
  mapCanvas,
  mapEnd,
  mapGrid,
  mapPreview,
  mapRoute,
  mapShortcut,
  mapSiteFree,
  mapSiteOccupied,
  mapStart,
  mapZone
} from '../theme/DesignTokens';
import { GeoPolygon, LandingSite, Position } from '../model/types';

@Component
export struct EnuSketchCanvas {
  @Prop showBasemap: boolean = false;
  @Prop interactive: boolean = true;
  @Prop @Watch('onStyle') basemapStyle: string = 'street';
  @Prop @Watch('onOverlay') overlayEpoch: number = 0;
  @Prop @Watch('onDrill') drillEpoch: number = 0;
  @Prop @Watch('onZoom') zoomEpoch: number = 0;
  @Prop zoomOp: number = 0;
  @Prop @Watch('onFocusEpoch') focusEpoch: number = 0;
  @State imgX: number = 0;
  @State imgY: number = 0;
  @State imgW: number = 8;
  @State imgH: number = 8;
  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private context: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private viewW: number = 1;
  private viewH: number = 1;
  private mapScale: number = 0.08;
  private camX: number = 1500;
  private camY: number = 1500;
  private panCamX: number = 1500;
  private panCamY: number = 1500;
  private pinchBase: number = 0.08;
  private ready: boolean = false;
  private fitBounds: MapBounds = { minX: 0, maxX: 3000, minY: 0, maxY: 3000 };
  private sawFocus: string = '';
  private streetBitmap: image.PixelMap | null = null;
  private satelliteBitmap: image.PixelMap | null = null;
  private basemapLoading: boolean = false;

  aboutToAppear(): void {
    this.loadBasemaps();
  }

  private loadBasemaps(): void {
    if (this.basemapLoading || (this.streetBitmap !== null && this.satelliteBitmap !== null)) {
      return;
    }
    this.basemapLoading = true;
    this.loadOneBasemap('geomap/street.png', false);
    this.loadOneBasemap('geomap/satellite.jpg', true);
  }

  private async loadOneBasemap(path: string, satellite: boolean): Promise<void> {
    try {
      const ctx = AppHost.requireContext();
      const fd = ctx.resourceManager.getRawFdSync(path);
      const source = image.createImageSource(fd);
      const bitmap = await source.createPixelMap();
      if (satellite) {
        this.satelliteBitmap = bitmap;
      } else {
        this.streetBitmap = bitmap;
      }
      this.redraw();
    } catch (_err) {
      // 离线底图读失败时保留画布，不改用在线瓦片。
    }
  }

  onOverlay(): void {
    this.redraw();
  }

  onDrill(): void {
    this.redraw();
  }

  onStyle(): void {
    this.redraw();
  }

  onZoom(): void {
    if (!this.interactive && this.showBasemap) {
      return;
    }
    if (this.zoomOp === 1) {
      this.zoom(1.25);
    } else if (this.zoomOp === -1) {
      this.zoom(0.8);
    } else if (this.zoomOp === 2) {
      this.fit();
      this.redraw();
    }
  }

  onFocusEpoch(): void {
    const focus = MapFrameStore.focus;
    if (focus === null) {
      return;
    }
    const key = focus.label + ':' + String(focus.point[0]) + ':' + String(focus.point[1]);
    if (key === this.sawFocus) {
      this.redraw();
      return;
    }
    this.sawFocus = key;
    this.camX = focus.point[0];
    this.camY = focus.point[1];
    this.mapScale = Math.max(0.08, Math.min(this.viewW, this.viewH) / 500);
    this.redraw();
  }

  build() {
    Stack() {
      Canvas(this.context)
        .width('100%')
        .height('100%')
        .backgroundColor(this.showBasemap ? '#00000000' : mapCanvas)
        .onReady(() => {
          this.ready = true;
          this.fit();
          this.redraw();
        })
        .onAreaChange((_old: Area, area: Area) => {
          this.viewW = lengthPx(area.width);
          this.viewH = lengthPx(area.height);
          this.fit();
          this.redraw();
        })
        .gesture(
          GestureGroup(GestureMode.Parallel,
            TapGesture()
              .onAction((event: GestureEvent) => {
                if (this.interactive) {
                  this.handleTap(event);
                }
              }),
            PanGesture({ fingers: 1 })
              .onActionStart(() => {
                this.panCamX = this.camX;
                this.panCamY = this.camY;
              })
              .onActionUpdate((event: GestureEvent) => {
                if (!this.interactive) {
                  return;
                }
                this.camX = this.panCamX - event.offsetX / this.mapScale;
                this.camY = this.panCamY + event.offsetY / this.mapScale;
                this.redraw();
              }),
            PinchGesture({ fingers: 2 })
              .onActionStart(() => {
                this.pinchBase = this.mapScale;
              })
              .onActionUpdate((event: GestureEvent) => {
                if (!this.interactive) {
                  return;
                }
                const next = this.pinchBase * event.scale;
                if (next >= 0.005 && next <= 8) {
                  this.mapScale = next;
                  this.redraw();
                }
              })
          )
        )
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(this.interactive ? HitTestMode.Default : HitTestMode.None)
    .clip(true)
  }

  private fit(): void {
    if (this.viewW <= 1 || this.viewH <= 1) {
      return;
    }
    const preview = MapFrameStore.preview === null ? [] : MapFrameStore.preview.waypoints;
    this.fitBounds = collectBounds(MapFrameStore.scene, MapFrameStore.task, MapFrameStore.route, preview);
    const centerX = (this.fitBounds.minX + this.fitBounds.maxX) / 2;
    const centerY = (this.fitBounds.minY + this.fitBounds.maxY) / 2;
    const width = Math.max(1, this.fitBounds.maxX - this.fitBounds.minX);
    const height = Math.max(1, this.fitBounds.maxY - this.fitBounds.minY);
    const usableH = this.showBasemap ? this.viewH * 0.62 : this.viewH;
    this.mapScale = Math.min(this.viewW / width, usableH / height);
    this.camX = centerX;
    if (this.showBasemap) {
      this.camY = centerY - (0.12 * this.viewH) / this.mapScale;
    } else {
      this.camY = centerY;
    }
  }

  private zoom(factor: number): void {
    const next = this.mapScale * factor;
    if (next < 0.005 || next > 8) {
      return;
    }
    this.mapScale = next;
    this.redraw();
  }

  private sx(x: number): number {
    return this.viewW / 2 + (x - this.camX) * this.mapScale;
  }

  private sy(y: number): number {
    return this.viewH / 2 - (y - this.camY) * this.mapScale;
  }

  private placeImage(): void {
    const west = lngLatToEnu([OFFLINE_IMAGE_BOUNDS.west, OFFLINE_IMAGE_BOUNDS.north]);
    const east = lngLatToEnu([OFFLINE_IMAGE_BOUNDS.east, OFFLINE_IMAGE_BOUNDS.south]);
    const widthEnu = east[0] - west[0];
    const heightEnu = west[1] - east[1];
    this.imgW = Math.max(8, widthEnu * this.mapScale);
    this.imgH = Math.max(8, heightEnu * this.mapScale);
    this.imgX = this.sx(west[0]);
    this.imgY = this.sy(west[1]);
  }

  private redraw(): void {
    if (!this.ready) {
      return;
    }
    if (this.showBasemap) {
      this.placeImage();
    }
    const ctx = this.context;
    ctx.clearRect(0, 0, this.viewW, this.viewH);
    if (this.showBasemap) {
      const bitmap = this.basemapStyle === 'satellite' ? this.satelliteBitmap : this.streetBitmap;
      if (bitmap !== null) {
        ctx.drawImage(bitmap, this.imgX, this.imgY, this.imgW, this.imgH);
      }
    }
    if (!this.showBasemap) {
      ctx.fillStyle = mapCanvas;
      ctx.fillRect(0, 0, this.viewW, this.viewH);
      this.paintGrid();
      ctx.fillStyle = '#1C2B26';
      ctx.font = '11px sans-serif';
      ctx.fillText('北 +Y · ENU 米', 12, 18);
    }
    const scene = MapFrameStore.scene;
    if (scene !== null) {
      if (MapFrameStore.showObstacles) {
        for (let i = 0; i < scene.obstacles.length; i++) {
          this.paintPolygon(scene.obstacles[i], 'rgba(120, 132, 140, 0.50)', '#D9822B', 1.5);
        }
      }
      if (MapFrameStore.showZones) {
        for (let i = 0; i < scene.restriction_zones.length; i++) {
          const zone = scene.restriction_zones[i];
          const active = this.isActive(zone.id);
          const selected = MapFrameStore.selectedZoneId === zone.id;
          this.paintPolygon(zone, active ? 'rgba(196, 62, 62, 0.30)' : 'rgba(196, 62, 62, 0.20)', mapZone,
            selected ? 3 : 1.5);
          if (MapFrameStore.showLabels && zone.rings.length > 0 && zone.rings[0].length > 0) {
            this.capsule(zone.id + (active ? ' · 生效' : ''), zone.rings[0][0][0], zone.rings[0][0][1], mapZone);
          }
        }
      }
      if (MapFrameStore.showSites) {
        for (let i = 0; i < scene.landing_sites.length; i++) {
          this.paintSite(scene.landing_sites[i]);
        }
      }
    }
    if (MapFrameStore.showRoutes) {
      this.paintRoute();
      this.paintPreview();
      this.paintRehearsal();
    }
    this.paintEndpoint(MapFrameStore.task === null ? null : MapFrameStore.task.origin, '起');
    this.paintEndpoint(MapFrameStore.task === null ? null : MapFrameStore.task.destination, '终');
    const focus = MapFrameStore.focus;
    if (focus !== null) {
      const x = this.sx(focus.point[0]);
      const y = this.sy(focus.point[1]);
      ctx.beginPath();
      ctx.arc(x, y, 12, 0, Math.PI * 2);
      ctx.strokeStyle = mapPreview;
      ctx.lineWidth = 3;
      ctx.stroke();
      if (MapFrameStore.showLabels) {
        this.capsuleAtPx(focus.label, x + 14, y - 8, mapPreview);
      }
    }
    if (MapFrameStore.hasPick) {
      this.paintPick();
    }
  }

  private paintGrid(): void {
    const ctx = this.context;
    ctx.strokeStyle = mapGrid;
    ctx.lineWidth = 1;
    const step = 500;
    const startX = Math.floor(this.fitBounds.minX / step) * step;
    const startY = Math.floor(this.fitBounds.minY / step) * step;
    for (let x = startX; x <= this.fitBounds.maxX; x += step) {
      ctx.beginPath();
      ctx.moveTo(this.sx(x), this.sy(this.fitBounds.minY));
      ctx.lineTo(this.sx(x), this.sy(this.fitBounds.maxY));
      ctx.stroke();
    }
    for (let y = startY; y <= this.fitBounds.maxY; y += step) {
      ctx.beginPath();
      ctx.moveTo(this.sx(this.fitBounds.minX), this.sy(y));
      ctx.lineTo(this.sx(this.fitBounds.maxX), this.sy(y));
      ctx.stroke();
    }
  }

  private isActive(zoneId: string): boolean {
    for (let i = 0; i < MapFrameStore.activeZoneIds.length; i++) {
      if (MapFrameStore.activeZoneIds[i] === zoneId) {
        return true;
      }
    }
    return false;
  }

  private paintPolygon(polygon: GeoPolygon, fill: string, stroke: string, width: number): void {
    if (polygon.rings.length === 0 || polygon.rings[0].length === 0) {
      return;
    }
    const ring = polygon.rings[0];
    const ctx = this.context;
    ctx.beginPath();
    ctx.moveTo(this.sx(ring[0][0]), this.sy(ring[0][1]));
    for (let i = 1; i < ring.length; i++) {
      ctx.lineTo(this.sx(ring[i][0]), this.sy(ring[i][1]));
    }
    ctx.closePath();
    ctx.fillStyle = fill;
    ctx.fill();
    ctx.strokeStyle = stroke;
    ctx.lineWidth = width;
    ctx.stroke();
  }

  private paintSite(site: LandingSite): void {
    if (site.position.x_m === null || site.position.y_m === null) {
      return;
    }
    const ctx = this.context;
    const radius = Math.max(5, site.radius_m * this.mapScale);
    const x = this.sx(site.position.x_m);
    const y = this.sy(site.position.y_m);
    ctx.beginPath();
    ctx.arc(x, y, radius, 0, Math.PI * 2);
    ctx.fillStyle = site.occupied ? mapSiteOccupied : mapSiteFree;
    ctx.fill();
    ctx.strokeStyle = '#FFFFFF';
    ctx.lineWidth = MapFrameStore.selectedSiteId === site.site_id ? 3 : 1.5;
    ctx.stroke();
    if (MapFrameStore.showLabels) {
      this.capsule(site.site_id, site.position.x_m, site.position.y_m, site.occupied ? mapSiteOccupied : mapSiteFree);
    }
  }

  private paintRoute(): void {
    const route = MapFrameStore.route;
    if (route === null || route.waypoints.length < 2) {
      return;
    }
    const points: number[][] = [];
    for (let i = 0; i < route.waypoints.length; i++) {
      const point = route.waypoints[i];
      if (point.x_m !== null && point.y_m !== null) {
        points.push([point.x_m, point.y_m]);
      }
    }
    this.paintPolyline(points, '#FFFFFF', 6);
    this.paintPolyline(points, mapRoute, 4);
    if (points.length <= 60) {
      for (let i = 0; i < points.length; i++) {
        this.dot(points[i][0], points[i][1], mapRoute);
      }
    }
  }

  private paintPreview(): void {
    const preview = MapFrameStore.preview;
    if (preview === null) {
      return;
    }
    this.paintPolyline(preview.waypoints, '#FFFFFF', 6);
    this.paintPolyline(preview.waypoints, mapPreview, 4);
  }

  private paintPolyline(points: number[][], color: string, width: number): void {
    if (points.length < 2) {
      return;
    }
    const ctx = this.context;
    ctx.beginPath();
    ctx.moveTo(this.sx(points[0][0]), this.sy(points[0][1]));
    for (let i = 1; i < points.length; i++) {
      ctx.lineTo(this.sx(points[i][0]), this.sy(points[i][1]));
    }
    ctx.strokeStyle = color;
    ctx.lineWidth = width;
    ctx.stroke();
  }

  private dot(x: number, y: number, color: string): void {
    const ctx = this.context;
    ctx.beginPath();
    ctx.arc(this.sx(x), this.sy(y), 3, 0, Math.PI * 2);
    ctx.fillStyle = color;
    ctx.fill();
  }

  private paintEndpoint(point: Position | null, title: string): void {
    if (point === null || point.x_m === null || point.y_m === null) {
      return;
    }
    const ctx = this.context;
    const x = this.sx(point.x_m);
    const y = this.sy(point.y_m);
    ctx.fillStyle = title === '起' ? mapStart : mapEnd;
    ctx.fillRect(x - 5, y - 5, 10, 10);
    ctx.strokeStyle = '#FFFFFF';
    ctx.lineWidth = 1.5;
    ctx.strokeRect(x - 5, y - 5, 10, 10);
    if (MapFrameStore.showLabels) {
      this.capsule(title, point.x_m, point.y_m, title === '起' ? mapStart : mapEnd);
    }
  }

  private paintRehearsal(): void {
    const evidence = MapFrameStore.drillEvidence;
    if (evidence !== null && evidence.drawOnEnu) {
      this.paintPolyline(evidence.path, mapStart, 4);
      if (evidence.shortcut !== null) {
        this.paintDashed(evidence.shortcut, mapShortcut);
      }
    }
    const profile = MapFrameStore.drillProfile;
    if (profile === null || profile.frame !== 'ENU') {
      return;
    }
    const sample = sampleDrill(profile, MapFrameStore.drillSeconds);
    if (sample.point === null) {
      return;
    }
    const x = this.sx(sample.point[0]);
    const y = this.sy(sample.point[1]);
    const ctx = this.context;
    ctx.beginPath();
    ctx.arc(x, y, 6, 0, Math.PI * 2);
    ctx.fillStyle = mapStart;
    ctx.fill();
    ctx.strokeStyle = '#FFFFFF';
    ctx.lineWidth = 2;
    ctx.stroke();
    if (MapFrameStore.showLabels) {
      this.capsuleAtPx('演练', x + 8, y - 8, mapStart);
    }
  }

  private paintDashed(points: number[][], color: string): void {
    if (points.length < 2) {
      return;
    }
    const ctx = this.context;
    ctx.strokeStyle = color;
    ctx.lineWidth = 2;
    for (let i = 1; i < points.length; i++) {
      const x0 = this.sx(points[i - 1][0]);
      const y0 = this.sy(points[i - 1][1]);
      const x1 = this.sx(points[i][0]);
      const y1 = this.sy(points[i][1]);
      const dx = x1 - x0;
      const dy = y1 - y0;
      const length = Math.sqrt(dx * dx + dy * dy);
      if (length < 1) {
        continue;
      }
      const ux = dx / length;
      const uy = dy / length;
      let cursor = 0;
      let draw = true;
      while (cursor < length) {
        const next = Math.min(length, cursor + (draw ? 8 : 6));
        if (draw) {
          ctx.beginPath();
          ctx.moveTo(x0 + ux * cursor, y0 + uy * cursor);
          ctx.lineTo(x0 + ux * next, y0 + uy * next);
          ctx.stroke();
        }
        cursor = next;
        draw = !draw;
      }
    }
  }

  private paintPick(): void {
    const x = this.sx(MapFrameStore.pickedX);
    const y = this.sy(MapFrameStore.pickedY);
    const ctx = this.context;
    ctx.strokeStyle = mapPreview;
    ctx.lineWidth = 2;
    ctx.beginPath();
    ctx.moveTo(x - 12, y);
    ctx.lineTo(x + 12, y);
    ctx.moveTo(x, y - 12);
    ctx.lineTo(x, y + 12);
    ctx.stroke();
  }

  private capsule(text: string, enuX: number, enuY: number, color: string): void {
    this.capsuleAtPx(text, this.sx(enuX) + 6, this.sy(enuY) - 6, color);
  }

  private capsuleAtPx(text: string, x: number, y: number, color: string): void {
    const ctx = this.context;
    ctx.font = 'bold 13px sans-serif';
    // 不用白底矩形，也不用 strokeText（模拟器会画出白块）。
    // 用八个方向的浅色错位文字做描边，街道和卫星底图上都能读出编号。
    ctx.fillStyle = 'rgba(255,255,255,0.95)';
    const ox: number[] = [-1, 0, 1, -1, 1, -1, 0, 1];
    const oy: number[] = [-1, -1, -1, 0, 0, 1, 1, 1];
    for (let i = 0; i < ox.length; i++) {
      ctx.fillText(text, x + 4 + ox[i], y + oy[i]);
    }
    ctx.fillStyle = color;
    ctx.fillText(text, x + 4, y);
  }

  private handleTap(event: GestureEvent): void {
    if (event.fingerList.length === 0) {
      return;
    }
    const x = this.camX + (event.fingerList[0].localX - this.viewW / 2) / this.mapScale;
    const y = this.camY - (event.fingerList[0].localY - this.viewH / 2) / this.mapScale;
    MapFrameStore.publishTap(x, y);
  }
}

function lengthPx(value: Length): number {
  if (typeof value === 'number' && Number.isFinite(value)) {
    return value;
  }
  if (typeof value === 'string') {
    const parsed = Number(value);
    if (Number.isFinite(parsed)) {
      return parsed;
    }
  }
  return 1;
}
