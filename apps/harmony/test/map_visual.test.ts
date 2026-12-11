import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

function assert(condition: boolean, message: string): void {
  if (!condition) {
    throw new Error(message);
  }
}

const root = dirname(fileURLToPath(import.meta.url));
const ets = join(root, '../entry/src/main/ets');

function text(rel: string): string {
  return readFileSync(join(ets, rel), 'utf8');
}

const tokens = text('theme/DesignTokens.ets');
const requiredTokens = [
  '#0B6E4F', '#095A41', '#E6F7F0', '#2F4A5C', '#7A4E00', '#FFF4D6',
  '#7A2E0E', '#FDE7D9', '#355C7D', '#E6F0F6', '#10231E', '#52655E', '#7A8A84',
  '#F5FFFFFF', '#E8F2EE', '#F0FFFFFF', '#CC07121C', '#7307121C'
];
for (let i = 0; i < requiredTokens.length; i++) {
  assert(tokens.includes(requiredTokens[i]), 'missing token ' + requiredTokens[i]);
}
assert(tokens.includes('touchMin: number = 44'), 'touch target 44');
assert(tokens.includes('typeCaption: number = 11'), 'caption 11');

const mapPage = text('pages/MapPage.ets');
assert(!mapPage.includes('Drone3DBackground'), 'map page does not mount the decorative 3d background');
assert(!mapPage.includes('#E7EEEA'), 'map page does not use the gray ENU canvas as the main view');
assert(mapPage.includes('显示锚点叠加 · 非测绘配准'), 'anchor honesty label');
assert(mapPage.includes('离线底图 · 演示用'), 'offline basemap label');
assert(mapPage.includes('规划演练 · 未下发'), 'rehearsal title');
assert(mapPage.includes('不是实时遥测，也不会下发。'), 'rehearsal honesty sentence');
assert(mapPage.includes('drillDetailOpen: boolean = false'), 'drill details start collapsed');
assert(mapPage.includes("kind: 'simulation'"), 'simulation tag uses the honesty kind');
assert(mapPage.includes('当前为离线底图，选点请在 ENU 示意中完成'), 'unregistered pick fallback copy');
assert(mapPage.includes('pages/EnuSketchPage'), 'ENU sketch entry');
assert(mapPage.includes('GeoMapView'), 'P0 map view');
assert(mapPage.includes('WebGeoMap'), 'P1 web map');
assert(mapPage.includes('EnuSketchCanvas'), 'P2 offline canvas');
assert(mapPage.includes('height(touchMin)'), 'drill controls use the 44vp hit area');
assert(!mapPage.includes('dispatch_enabled: true'), 'map page does not enable dispatch');
assert(!mapPage.includes('operationally_approved: true'), 'map page does not approve operations');

const sketch = text('pages/EnuSketchPage.ets');
assert(sketch.includes('局部 ENU 示意 · 非地理底图'), 'ENU page honesty label');
assert(sketch.includes('showBasemap: false'), 'ENU page is the secondary sketch');
assert(sketch.includes('北 +Y · ENU 米') === false, 'north label lives in the canvas, not duplicated as a page title');

const canvas = text('view/EnuSketchCanvas.ets');
assert(canvas.includes('北 +Y · ENU 米'), 'sketch canvas keeps the ENU north label');
assert(canvas.includes('geomap/street.png'), 'offline street image');
assert(canvas.includes('geomap/satellite.jpg'), 'offline satellite image');
assert(canvas.includes("showBasemap ? '#00000000' : mapCanvas"), 'gray fill only in sketch mode');

const geo = text('view/GeoMapView.ets');
const kitImport = '@kit.' + 'MapKit';
assert(geo.includes(kitImport), 'P0 imports the system map kit');
assert(geo.includes('convertCoordinateSync'), 'P0 converts WGS84 and GCJ-02');
assert(geo.includes("emitTier('p0-fail')"), 'P0 can fail closed');
assert(geo.includes('5000'), 'P0 blank timeout');

const web = text('view/WebGeoMap.ets');
assert(web.includes("emitTier('p1-fail')"), 'P1 can fail closed');
assert(web.includes('geomap/map.html'), 'P1 loads the local map page');
assert(!web.includes('Drone3DBackground'), 'web map is not the drone background');

const enu = text('common/EnuGeo.ets');
assert(enu.includes('121.4737') && enu.includes('31.2304'), 'shared anchor constants');
assert(!enu.includes('113.9') && !enu.includes('22.5'), 'anchor is not rewritten to shenzhen bay');

const index = text('pages/Index.ets');
assert(index.includes('borderRadius(16)'), 'home entries are rounded rectangles');
assert(!index.includes('borderRadius(36)'), 'home entries are no longer pills');
assert(index.includes('街道 / 卫星底图 · 仿真叠层'), 'home map entry describes the geographic basemap');
assert(!index.includes('fontSize(9)') && !index.includes('fontSize(10)'), 'home page drops 9/10 vp type');

const detail = text('pages/TaskDetailPage.ets');
assert(detail.includes("url: 'pages/MapPage'"), '在地图看 still opens MapPage');
assert(detail.includes(".height(44)"), 'detail actions use a 44vp hit area');
assert(detail.includes('#2F4A5C'), '在地图看 uses the secondary action color');

const agent = text('pages/AgentPage.ets');
assert(agent.includes("url: 'pages/MapPage'"), 'assistant preview still opens MapPage');
assert(agent.includes('演示 · dispatch_enabled=false'), 'assistant keeps the demo context line');
assert(!agent.includes('fontSize(9)') && !agent.includes('fontSize(10)'), 'assistant drops 9/10 vp type');

const banner = text('view/HonestyBanner.ets');
assert(banner.includes("kind: 'simulation'"), 'banner simulation tag');
assert(banner.includes('不下发飞控指令'), 'banner keeps the no-dispatch sentence');

const pages = readFileSync(join(root, '../entry/src/main/resources/base/profile/main_pages.json'), 'utf8');
assert(pages.includes('pages/EnuSketchPage'), 'ENU page is registered');

console.log('map visual tests passed');
