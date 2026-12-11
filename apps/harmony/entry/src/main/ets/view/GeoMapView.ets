import { map, mapCommon, MapComponent } from '@kit.MapKit';
import { MapFrameStore } from '../common/MapFrame';
import { enuToLngLat, lngLatToEnu } from '../common/EnuGeo';
import { collectBounds } from '../model/map_math';
import { GeoPolygon, LandingSite, Position } from '../model/types';

function emitTier(event: string): void {
  AppStorage.setOrCreate('mapTierEvent', event);
  const current = AppStorage.get('mapTierSerial') as number;
  const next = typeof current === 'number' ? current + 1 : 1;
  AppStorage.setOrCreate('mapTierSerial', next);
}

/**
 * P0：HarmonyOS Map Kit。没有编造 client_id。
 * 地图加载失败、超时或无法做 GCJ-02 纠偏时通知页面降到 P1/P2，不把灰格当主界面。
 */
@Component
export struct GeoMapView {
  @Prop shown: boolean = false;
  @Prop @Watch('onStyle') basemapStyle: string = 'street';
  @Prop @Watch('onOverlay') overlayEpoch: number = 0;
  @Prop @Watch('onDrill') drillEpoch: number = 0;
  @Prop @Watch('onZoom') zoomEpoch: number = 0;
  @Prop zoomOp: number = 0;
  @Prop @Watch('onFocusEpoch') focusEpoch: number = 0;
  private mapController?: map.MapComponentController;
  private mapOptions: mapCommon.MapOptions = {
    position: {
      target: { latitude: 31.2304, longitude: 121.4737 },
      zoom: 13
    }
  };
  private mapCallback: ((err: Object, controller: map.MapComponentController) => void) | null = null;
  private loaded: boolean = false;
  private finished: boolean = false;
  private gcjReady: boolean = false;
  private probeTimer: number = -1;
  private zoomLevel: number = 13;
  private lines: map.MapPolyline[] = [];
  private polygons: map.MapPolygon[] = [];
  private markers: map.Marker[] = [];
  private circles: map.MapCircle[] = [];
  private drillMarker?: map.Marker;

  aboutToAppear(): void {
    this.mapCallback = (err: Object, controller: map.MapComponentController): void => {
      this.onController(err, controller);
    };
    this.probeTimer = setTimeout(() => {
      if (!this.loaded) {
        this.fail('timeout');
      }
    }, 5000);
  }

  aboutToDisappear(): void {
    if (this.probeTimer >= 0) {
      clearTimeout(this.probeTimer);
      this.probeTimer = -1;
    }
    this.clearOverlays();
  }

  onStyle(): void {
    this.applyStyle();
  }

  onOverlay(): void {
    this.rebuildOverlays();
  }

  onDrill(): void {
    this.updateDrillMarker();
  }

  onZoom(): void {
    if (!this.shown || this.mapController === undefined) {
      return;
    }
    if (this.zoomOp === 1) {
      this.zoomBy(1);
    } else if (this.zoomOp === -1) {
      this.zoomBy(-1);
    } else if (this.zoomOp === 2) {
      this.fitBounds();
    }
  }

  onFocusEpoch(): void {
    const focus = MapFrameStore.focus;
    if (!this.shown || focus === null || this.mapController === undefined) {
      return;
    }
    const target = this.toGcj(focus.point[0], focus.point[1]);
    this.zoomLevel = 16;
    this.moveTo(target, this.zoomLevel);
  }

  build() {
    if (this.mapCallback !== null) {
      MapComponent({ mapOptions: this.mapOptions, mapCallback: this.mapCallback })
        .width('100%')
        .height('100%')
    }
  }

  private onController(err: Object, controller: map.MapComponentController): void {
    if (err) {
      this.fail('callback');
      return;
    }
    this.mapController = controller;
    const events = controller.getEventManager();
    events.on('mapLoad', () => {
      this.onMapLoad();
    });
    events.on('mapClick', (location: mapCommon.LatLng) => {
      if (!this.shown) {
        return;
      }
      const enu = this.fromGcj(location);
      MapFrameStore.publishTap(enu[0], enu[1]);
    });
  }

  private onMapLoad(): void {
    if (!this.probeGcj()) {
      this.fail('gcj02');
      return;
    }
    this.gcjReady = true;
    this.loaded = true;
    if (this.probeTimer >= 0) {
      clearTimeout(this.probeTimer);
      this.probeTimer = -1;
    }
    this.applyStyle();
    this.rebuildOverlays();
    this.fitBounds();
    if (!this.finished) {
      this.finished = true;
      emitTier('p0-ok');
    }
  }

  private probeGcj(): boolean {
    try {
      const wgs: mapCommon.LatLng = { latitude: 31.2304, longitude: 121.4737 };
      const gcj = map.convertCoordinateSync(mapCommon.CoordinateType.WGS84, mapCommon.CoordinateType.GCJ02, wgs);
      const back = map.convertCoordinateSync(mapCommon.CoordinateType.GCJ02, mapCommon.CoordinateType.WGS84, gcj);
      return Number.isFinite(back.longitude) && Number.isFinite(back.latitude);
    } catch (_err) {
      return false;
    }
  }

  private fail(reason: string): void {
    void reason;
    if (this.finished) {
      return;
    }
    this.finished = true;
    emitTier('p0-fail');
  }

  private applyStyle(): void {
    if (this.mapController === undefined) {
      return;
    }
    const satellite = this.basemapStyle === 'satellite';
    try {
      this.mapController.setMapType(satellite ? mapCommon.MapType.SATELLITE : mapCommon.MapType.STANDARD);
    } catch (_err) {
      if (satellite) {
        AppStorage.setOrCreate('mapSatelliteNote', '当前系统版本不支持卫星图');
      }
    }
  }

  private async rebuildOverlays(): Promise<void> {
    if (!this.gcjReady || this.mapController === undefined) {
      return;
    }
    await this.clearOverlays();
    const controller = this.mapController;
    if (MapFrameStore.showObstacles && MapFrameStore.scene !== null) {
      for (let i = 0; i < MapFrameStore.scene.obstacles.length; i++) {
        await this.addPolygon(controller, MapFrameStore.scene.obstacles[i], 0x8C78848C, 0xFFD9822B, 1);
      }
    }
    if (MapFrameStore.showZones && MapFrameStore.scene !== null) {
      for (let i = 0; i < MapFrameStore.scene.restriction_zones.length; i++) {
        const zone = MapFrameStore.scene.restriction_zones[i];
        const active = this.isActive(zone.id);
        const selected = MapFrameStore.selectedZoneId === zone.id;
        await this.addPolygon(controller, zone, active ? 0x4DC43E3E : 0x33C43E3E, 0xFFC43E3E, selected ? 3 : 1.5);
      }
    }
    if (MapFrameStore.showSites && MapFrameStore.scene !== null) {
      for (let i = 0; i < MapFrameStore.scene.landing_sites.length; i++) {
        await this.addSite(controller, MapFrameStore.scene.landing_sites[i]);
      }
    }
    if (MapFrameStore.showRoutes) {
      await this.addRoute(controller);
      await this.addPreview(controller);
      await this.addEvidence(controller);
    }
    await this.addEndpoint(controller, MapFrameStore.task === null ? null : MapFrameStore.task.origin, '起', 0xFF1D4E89);
    await this.addEndpoint(controller, MapFrameStore.task === null ? null : MapFrameStore.task.destination, '终', 0xFF7A2E0E);
    const focus = MapFrameStore.focus;
    if (focus !== null) {
      await this.addCircle(controller, focus.point[0], focus.point[1]);
    }
    await this.updateDrillMarker();
  }

  private async addPolygon(controller: map.MapComponentController, polygon: GeoPolygon, fill: number, stroke: number,
    width: number): Promise<void> {
    if (polygon.rings.length === 0) {
      return;
    }
    const points = this.ring(polygon.rings[0]);
    if (points.length < 3) {
      return;
    }
    const options: mapCommon.MapPolygonOptions = {
      points: points,
      fillColor: fill,
      strokeColor: stroke,
      strokeWidth: width,
      clickable: true,
      visible: true
    };
    const added = await controller.addPolygon(options);
    this.polygons.push(added);
  }

  private async addRoute(controller: map.MapComponentController): Promise<void> {
    const route = MapFrameStore.route;
    if (route === null) {
      return;
    }
    const points: mapCommon.LatLng[] = [];
    for (let i = 0; i < route.waypoints.length; i++) {
      const point = route.waypoints[i];
      if (point.x_m !== null && point.y_m !== null) {
        points.push(this.toGcj(point.x_m, point.y_m));
      }
    }
    await this.addLine(controller, points, 0xFFFFFFFF, 8);
    await this.addLine(controller, points, 0xFF0B6E4F, 5);
  }

  private async addPreview(controller: map.MapComponentController): Promise<void> {
    const preview = MapFrameStore.preview;
    if (preview === null) {
      return;
    }
    const points: mapCommon.LatLng[] = [];
    for (let i = 0; i < preview.waypoints.length; i++) {
      const point = preview.waypoints[i];
      if (point.length >= 2) {
        points.push(this.toGcj(point[0], point[1]));
      }
    }
    await this.addLine(controller, points, 0xFFFFFFFF, 8);
    await this.addLine(controller, points, 0xFF7C3AED, 5);
  }

  private async addEvidence(controller: map.MapComponentController): Promise<void> {
    const evidence = MapFrameStore.drillEvidence;
    if (evidence === null || !evidence.drawOnEnu) {
      return;
    }
    const path: mapCommon.LatLng[] = [];
    for (let i = 0; i < evidence.path.length; i++) {
      path.push(this.toGcj(evidence.path[i][0], evidence.path[i][1]));
    }
    await this.addLine(controller, path, 0xFF1D4E89, 4);
    if (evidence.shortcut !== null) {
      const shortcut: mapCommon.LatLng[] = [];
      for (let i = 0; i < evidence.shortcut.length; i++) {
        shortcut.push(this.toGcj(evidence.shortcut[i][0], evidence.shortcut[i][1]));
      }
      await this.addLine(controller, shortcut, 0xFFB54708, 3);
    }
  }

  private async addLine(controller: map.MapComponentController, points: mapCommon.LatLng[], color: number,
    width: number): Promise<void> {
    if (points.length < 2) {
      return;
    }
    const options: mapCommon.MapPolylineOptions = {
      points: points,
      color: color,
      width: width,
      clickable: false,
      visible: true
    };
    const added = await controller.addPolyline(options);
    this.lines.push(added);
  }

  private async addSite(controller: map.MapComponentController, site: LandingSite): Promise<void> {
    if (site.position.x_m === null || site.position.y_m === null) {
      return;
    }
    const options: mapCommon.MarkerOptions = {
      position: this.toGcj(site.position.x_m, site.position.y_m),
      title: MapFrameStore.showLabels ? site.site_id : '',
      clickable: true
    };
    const marker = await controller.addMarker(options);
    this.markers.push(marker);
  }

  private async addEndpoint(controller: map.MapComponentController, point: Position | null, title: string,
    _color: number): Promise<void> {
    if (point === null || point.x_m === null || point.y_m === null) {
      return;
    }
    const options: mapCommon.MarkerOptions = {
      position: this.toGcj(point.x_m, point.y_m),
      title: MapFrameStore.showLabels ? title : '',
      clickable: false
    };
    const marker = await controller.addMarker(options);
    this.markers.push(marker);
  }

  private async addCircle(controller: map.MapComponentController, x: number, y: number): Promise<void> {
    const options: mapCommon.MapCircleOptions = {
      center: this.toGcj(x, y),
      radius: 36,
      strokeColor: 0xFF7C3AED,
      fillColor: 0x337C3AED,
      strokeWidth: 3,
      clickable: false
    };
    const circle = await controller.addCircle(options);
    this.circles.push(circle);
  }

  private async updateDrillMarker(): Promise<void> {
    if (!this.gcjReady || this.mapController === undefined) {
      return;
    }
    if (this.drillMarker !== undefined) {
      await this.drillMarker.remove();
      this.drillMarker = undefined;
    }
    const point = MapFrameStore.drillPoint;
    if (point === null || !MapFrameStore.showRoutes) {
      return;
    }
    const options: mapCommon.MarkerOptions = {
      position: this.toGcj(point[0], point[1]),
      title: MapFrameStore.showLabels ? '演练' : '',
      clickable: false
    };
    this.drillMarker = await this.mapController.addMarker(options);
  }

  private async clearOverlays(): Promise<void> {
    for (let i = 0; i < this.lines.length; i++) {
      await this.lines[i].remove();
    }
    for (let i = 0; i < this.polygons.length; i++) {
      await this.polygons[i].remove();
    }
    for (let i = 0; i < this.markers.length; i++) {
      await this.markers[i].remove();
    }
    for (let i = 0; i < this.circles.length; i++) {
      await this.circles[i].remove();
    }
    if (this.drillMarker !== undefined) {
      await this.drillMarker.remove();
      this.drillMarker = undefined;
    }
    this.lines = [];
    this.polygons = [];
    this.markers = [];
    this.circles = [];
  }

  private fitBounds(): void {
    if (this.mapController === undefined || !this.gcjReady) {
      return;
    }
    const preview = MapFrameStore.preview === null ? [] : MapFrameStore.preview.waypoints;
    const bounds = collectBounds(MapFrameStore.scene, MapFrameStore.task, MapFrameStore.route, preview);
    const sw = enuToLngLat([bounds.minX, bounds.minY]);
    const ne = enuToLngLat([bounds.maxX, bounds.maxY]);
    const pad = (ne[1] - sw[1]) * 0.45;
    const southwest = this.toGcjLng(sw[0], sw[1] - pad);
    const northeast = this.toGcjLng(ne[0], ne[1]);
    const latLngBounds: mapCommon.LatLngBounds = { southwest: southwest, northeast: northeast };
    try {
      const update = map.newLatLngBounds(latLngBounds, 48);
      this.mapController.moveCamera(update);
    } catch (_err) {
      const mid = this.toGcj((bounds.minX + bounds.maxX) / 2, (bounds.minY + bounds.maxY) / 2);
      this.moveTo(mid, 13);
    }
  }

  private zoomBy(delta: number): void {
    this.zoomLevel = Math.max(10, Math.min(18, this.zoomLevel + delta));
    const preview = MapFrameStore.preview === null ? [] : MapFrameStore.preview.waypoints;
    const bounds = collectBounds(MapFrameStore.scene, MapFrameStore.task, MapFrameStore.route, preview);
    const mid = this.toGcj((bounds.minX + bounds.maxX) / 2, (bounds.minY + bounds.maxY) / 2);
    this.moveTo(mid, this.zoomLevel);
  }

  private moveTo(target: mapCommon.LatLng, zoom: number): void {
    if (this.mapController === undefined) {
      return;
    }
    try {
      const update = map.newCameraPosition({ target: target, zoom: zoom });
      this.mapController.animateCamera(update);
    } catch (_err) {
      // 视野失败不回退到灰格。
    }
  }

  private ring(points: number[][]): mapCommon.LatLng[] {
    const out: mapCommon.LatLng[] = [];
    for (let i = 0; i < points.length; i++) {
      if (points[i].length >= 2) {
        out.push(this.toGcj(points[i][0], points[i][1]));
      }
    }
    return out;
  }

  private toGcj(x: number, y: number): mapCommon.LatLng {
    const ll = enuToLngLat([x, y]);
    return this.toGcjLng(ll[0], ll[1]);
  }

  private toGcjLng(lng: number, lat: number): mapCommon.LatLng {
    const wgs: mapCommon.LatLng = { latitude: lat, longitude: lng };
    try {
      return map.convertCoordinateSync(mapCommon.CoordinateType.WGS84, mapCommon.CoordinateType.GCJ02, wgs);
    } catch (_err) {
      return wgs;
    }
  }

  private fromGcj(location: mapCommon.LatLng): number[] {
    let wgs = location;
    try {
      wgs = map.convertCoordinateSync(mapCommon.CoordinateType.GCJ02, mapCommon.CoordinateType.WGS84, location);
    } catch (_err) {
      wgs = location;
    }
    return lngLatToEnu([wgs.longitude, wgs.latitude]);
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
