import type { PreviewRoute, RouteInsight } from '../model/assistant_types';
import type { RouteEvidenceSketch } from '../model/drill_preview';
import type { MapFocus } from '../client/MapBridge';
import type { RiskSnapshot, RouteRecord, SceneDocument, Task } from '../model/types';

/** 地图页与示意页、底图组件之间共享的只读画面。经纬度不进这里。 */
export class MapFrameStore {
  static scene: SceneDocument | null = null;
  static task: Task | null = null;
  static route: RouteRecord | null = null;
  static snapshot: RiskSnapshot | null = null;
  static preview: PreviewRoute | null = null;
  static focus: MapFocus | null = null;
  static drillProfile: RouteInsight | null = null;
  static drillSeconds: number = 0;
  static drillEvidence: RouteEvidenceSketch | null = null;
  static drillPoint: number[] | null = null;
  static showObstacles: boolean = true;
  static showZones: boolean = true;
  static showSites: boolean = true;
  static showRoutes: boolean = true;
  static showLabels: boolean = true;
  static activeZoneIds: string[] = [];
  static selectedZoneId: string = '';
  static selectedSiteId: string = '';
  static pickTarget: string = '';
  static pickedX: number = 0;
  static pickedY: number = 0;
  static hasPick: boolean = false;
  static basemapStyle: string = 'street';
  static owner: string = 'map';

  static publishTap(x: number, y: number): void {
    AppStorage.setOrCreate('mapTapX', x);
    AppStorage.setOrCreate('mapTapY', y);
    const current = AppStorage.get('mapTapSerial') as number;
    const next = typeof current === 'number' ? current + 1 : 1;
    AppStorage.setOrCreate('mapTapSerial', next);
  }

  static readTapX(): number {
    const value = AppStorage.get('mapTapX') as number;
    return typeof value === 'number' ? value : 0;
  }

  static readTapY(): number {
    const value = AppStorage.get('mapTapY') as number;
    return typeof value === 'number' ? value : 0;
  }
}
