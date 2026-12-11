import type { GeoPolygon, Position, RouteRecord, SceneDocument, Task } from './types';

export interface MapBounds {
  minX: number;
  maxX: number;
  minY: number;
  maxY: number;
}

/** ENU 米制画布边界。只根据实际数据计算，不引入经纬度或假定真实地理位置。 */
export function collectBounds(
  scene: SceneDocument | null,
  task: Task | null,
  route: RouteRecord | null,
  preview: number[][]
): MapBounds {
  const bounds: MapBounds = { minX: 0, maxX: 3000, minY: 0, maxY: 3000 };
  if (scene !== null) {
    for (let i = 0; i < scene.obstacles.length; i++) {
      includeRings(bounds, scene.obstacles[i].rings);
    }
    for (let i = 0; i < scene.restriction_zones.length; i++) {
      includeRings(bounds, scene.restriction_zones[i].rings);
    }
    for (let i = 0; i < scene.landing_sites.length; i++) {
      includePosition(bounds, scene.landing_sites[i].position);
    }
  }
  if (task !== null) {
    includePosition(bounds, task.origin);
    includePosition(bounds, task.destination);
  }
  if (route !== null) {
    for (let i = 0; i < route.waypoints.length; i++) {
      includePosition(bounds, route.waypoints[i]);
    }
  }
  for (let i = 0; i < preview.length; i++) {
    if (preview[i].length >= 2) {
      includePoint(bounds, preview[i][0], preview[i][1]);
    }
  }
  const margin = Math.max(80, Math.max(bounds.maxX - bounds.minX, bounds.maxY - bounds.minY) * 0.08);
  bounds.minX -= margin;
  bounds.maxX += margin;
  bounds.minY -= margin;
  bounds.maxY += margin;
  return bounds;
}

function includeRings(bounds: MapBounds, rings: number[][][]): void {
  for (let i = 0; i < rings.length; i++) {
    for (let j = 0; j < rings[i].length; j++) {
      if (rings[i][j].length >= 2) {
        includePoint(bounds, rings[i][j][0], rings[i][j][1]);
      }
    }
  }
}

function includePosition(bounds: MapBounds, point: Position): void {
  if (point.frame === 'enu_m' && point.x_m !== null && point.y_m !== null) {
    includePoint(bounds, point.x_m, point.y_m);
  }
}

function includePoint(bounds: MapBounds, x: number, y: number): void {
  if (!Number.isFinite(x) || !Number.isFinite(y)) {
    return;
  }
  bounds.minX = Math.min(bounds.minX, x);
  bounds.maxX = Math.max(bounds.maxX, x);
  bounds.minY = Math.min(bounds.minY, y);
  bounds.maxY = Math.max(bounds.maxY, y);
}

export function polygonContains(x: number, y: number, rings: number[][][]): boolean {
  if (rings.length === 0 || rings[0].length < 4) {
    return false;
  }
  const ring = rings[0];
  let inside = false;
  let previous = ring.length - 1;
  for (let current = 0; current < ring.length; current++) {
    const xi = ring[current][0];
    const yi = ring[current][1];
    const xj = ring[previous][0];
    const yj = ring[previous][1];
    const crosses = ((yi > y) !== (yj > y)) && (x < (xj - xi) * (y - yi) / (yj - yi) + xi);
    if (crosses) {
      inside = !inside;
    }
    previous = current;
  }
  return inside;
}

export function routeDistance(points: number[][]): number {
  let total = 0;
  for (let i = 1; i < points.length; i++) {
    const dx = points[i][0] - points[i - 1][0];
    const dy = points[i][1] - points[i - 1][1];
    total += Math.sqrt(dx * dx + dy * dy);
  }
  return total;
}

export function zoneAt(scene: SceneDocument | null, x: number, y: number): GeoPolygon | null {
  if (scene === null) {
    return null;
  }
  for (let i = scene.restriction_zones.length - 1; i >= 0; i--) {
    if (polygonContains(x, y, scene.restriction_zones[i].rings)) {
      return scene.restriction_zones[i];
    }
  }
  return null;
}
