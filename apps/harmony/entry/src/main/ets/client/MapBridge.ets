import type { PreviewRoute } from '../model/assistant_types';

export interface MapPick {
  field: string;
  x: number;
  y: number;
}

export interface MapFocus {
  point: number[];
  label: string;
}

/** 页面间只传已经明确选择的 ENU 坐标与助手预览，不传递任务或执行指令。 */
export class MapBridge {
  private static pick: MapPick | null = null;
  private static preview: PreviewRoute | null = null;
  private static focus: MapFocus | null = null;

  static beginPick(field: string): void {
    MapBridge.pick = null;
    AppStorage.setOrCreate('mapPickTarget', field);
  }

  static setPick(field: string, x: number, y: number): void {
    if (!Number.isFinite(x) || !Number.isFinite(y)) {
      return;
    }
    MapBridge.pick = { field: field, x: x, y: y };
  }

  static consumePick(): MapPick | null {
    const value = MapBridge.pick;
    MapBridge.pick = null;
    AppStorage.setOrCreate('mapPickTarget', '');
    return value;
  }

  static currentPick(): MapPick | null {
    return MapBridge.pick;
  }

  static setPreview(route: PreviewRoute | null): void {
    MapBridge.preview = route;
  }

  static getPreview(): PreviewRoute | null {
    return MapBridge.preview;
  }

  static setFocus(point: number[], label: string): void {
    if (point.length !== 2 || !Number.isFinite(point[0]) || !Number.isFinite(point[1]) ||
      point[0] < 0 || point[0] > 3000 || point[1] < 0 || point[1] > 3000) {
      return;
    }
    MapBridge.focus = { point: [point[0], point[1]], label: label.slice(0, 120) };
  }

  static consumeFocus(): MapFocus | null {
    const value = MapBridge.focus;
    MapBridge.focus = null;
    return value;
  }
}
