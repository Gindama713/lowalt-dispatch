/**
 * 与 console apps/console/src/geo.ts 同源的显示换算。
 * 锚点在上海。经纬度只用于显示，不回写规划器或后端，也不做测绘配准。
 */
export const DEMO_ANCHOR: number[] = [121.4737, 31.2304];

const METERS_PER_DEGREE_LNG: number = 95188.9;
const METERS_PER_DEGREE_LAT: number = 111320;

/** 离线影像四角，与 rawfile/geomap/bounds.json 一致。 */
export const OFFLINE_IMAGE_REGISTERED: boolean = true;

export const OFFLINE_IMAGE_BOUNDS: ImageGeoBounds = {
  west: 121.46484375,
  south: 31.22219703210318,
  east: 121.519775390625,
  north: 31.26916089047765
};

export interface ImageGeoBounds {
  west: number;
  south: number;
  east: number;
  north: number;
}

export function enuToLngLat(point: number[]): number[] {
  return [
    DEMO_ANCHOR[0] + point[0] / METERS_PER_DEGREE_LNG,
    DEMO_ANCHOR[1] + point[1] / METERS_PER_DEGREE_LAT
  ];
}

export function lngLatToEnu(lngLat: number[]): number[] {
  return [
    (lngLat[0] - DEMO_ANCHOR[0]) * METERS_PER_DEGREE_LNG,
    (lngLat[1] - DEMO_ANCHOR[1]) * METERS_PER_DEGREE_LAT
  ];
}

export function formatLngLat(lngLat: number[]): string {
  return lngLat[0].toFixed(6) + ', ' + lngLat[1].toFixed(6);
}

/**
 * 影像四角经纬度经 lngLatToEnu 后，按仿射映射到像素。
 * 北在上。这是显示对齐，不是测绘配准。
 */
export function enuToImagePixel(x: number, y: number, bounds: ImageGeoBounds, width: number, height: number): number[] {
  const westEnu = lngLatToEnu([bounds.west, bounds.north])[0];
  const eastEnu = lngLatToEnu([bounds.east, bounds.north])[0];
  const northEnu = lngLatToEnu([bounds.west, bounds.north])[1];
  const southEnu = lngLatToEnu([bounds.west, bounds.south])[1];
  const px = (x - westEnu) / (eastEnu - westEnu) * width;
  const py = (northEnu - y) / (northEnu - southEnu) * height;
  return [px, py];
}

export function demoAnchorSelfCheck(): boolean {
  const samples: number[][] = [
    [0, 0, 121.473700, 31.230400],
    [150, 150, 121.475276, 31.231747],
    [3000, 3000, 121.505216, 31.257349]
  ];
  if (DEMO_ANCHOR[0] !== 121.4737 || DEMO_ANCHOR[1] !== 31.2304) {
    return false;
  }
  for (let i = 0; i < samples.length; i++) {
    const row = samples[i];
    const ll = enuToLngLat([row[0], row[1]]);
    if (ll[0].toFixed(6) !== row[2].toFixed(6) || ll[1].toFixed(6) !== row[3].toFixed(6)) {
      return false;
    }
    const back = lngLatToEnu(ll);
    if (Math.abs(back[0] - row[0]) > 0.02 || Math.abs(back[1] - row[1]) > 0.02) {
      return false;
    }
  }
  const origin = enuToImagePixel(0, 0, OFFLINE_IMAGE_BOUNDS, 1280, 1280);
  const far = enuToImagePixel(3000, 3000, OFFLINE_IMAGE_BOUNDS, 1280, 1280);
  if (origin[0] <= 0 || origin[0] >= 1280 || origin[1] <= 0 || origin[1] >= 1280) {
    return false;
  }
  if (far[0] <= origin[0] || far[1] >= origin[1]) {
    return false;
  }
  return true;
}
