import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  parseAssistantHealth,
  parseAssistantNdjson,
  parseAssistantResult,
  parseCapabilities,
  parsePlaceSearch,
  readRouteInsight,
} from './.generated/model/assistant_parse.ts';
import type { AssistantPacket, AssistantResult } from './.generated/model/assistant_types.ts';
import { collectBounds, polygonContains, routeDistance, zoneAt } from './.generated/model/map_math.ts';
import { unwrapPayload } from './.generated/model/json_read.ts';
import { createDemoContext, DemoTerrainModel } from './.generated/model/assistant_context.ts';
import { parseScene } from './.generated/model/parse.ts';

declare const process: { exit(code: number): never };

function assert(condition: boolean, message: string): void {
  if (!condition) {
    throw new Error(message);
  }
}

function sampleResult(): AssistantResult {
  return {
    turn_id: '123e4567-e89b-42d3-a456-426614174000',
    provider: 'local',
    text: '已生成可编辑的任务卡。',
    traces: [{
      id: 'tool-1',
      name: 'update_task_draft',
      status: 'completed',
      elapsed_ms: 2.5,
      source: '本地业务工具',
      arguments: { payload_kg: 1 },
      result: { status: 'ok' },
    }],
    documents: [{
      path: 'docs/接口契约.md',
      heading: 'Task',
      start_line: 31,
      end_line: 44,
      revision: 'abc123',
      text: '字段不全时走确认流程，不允许猜。',
    }],
    draft: { name: '医疗配送', origin: '医疗物资中转站', destination: '北区应急中心', payload_kg: 1, priority: 'P1' },
    draft_digest: 'draft-v1',
    route: {
      status: 'geometry_only',
      route_id: 'preview-v1',
      draft_digest: 'draft-v1',
      waypoints: [[150, 150], [600, 700], [2650, 2750]],
      length_m: 3000,
      waypoint_count: 3,
      source: 'planner.astar',
      assumptions: '仅几何预览',
      dispatch_enabled: false,
    },
    risk: null,
    task_status: null,
    dispatch_enabled: false,
    is_simulated: true,
    created_at: '2026-12-04T06:00:00Z',
    clarification: null,
    presentation: {
      version: 1,
      blocks: [{
        type: 'metrics',
        title: '飞行状态',
        source: '演示遥测',
        as_of: null,
        note: '不是实测',
        metrics: [{ label: '电量', value: 83.4, unit: '%' }],
        chart: null,
        columns: [],
        rows: [],
        timeline: [],
        route: null,
      }],
    },
  };
}

function main(): void {
  const result = sampleResult();
  const parsed = parseAssistantResult(result as unknown as ESObject);
  assert(parsed.draft?.payload_kg === 1, 'draft parsed');
  assert(parsed.route?.waypoints.length === 3, 'preview parsed');
  const withPresentation = parseAssistantResult({
    ...result,
    presentation: {
      version: 1,
      blocks: [{
        type: 'metrics', title: '飞行状态', source: '演示遥测', as_of: null, note: '不是实测',
        items: [{ label: '电量', value: 83.4, unit: '%' }],
      }],
    },
  } as unknown as ESObject);
  assert(withPresentation.presentation?.blocks[0].metrics[0].value === 83.4, 'metrics parsed');
  assert(parsed.documents[0].start_line === 31, 'document evidence parsed');
  const risk = parseAssistantResult({
    ...result,
    risk: {
      status: 'review_required', focus_point: [2100, 1900], remaining_segment_count: 1,
      affected_segments: [{ segment: 7, distance_m: [2100, 2200] }], terrain_revision: 1,
      limitation: '仅平面筛查', source: '演示地形', stale: false,
    },
  } as unknown as ESObject);
  assert(risk.risk?.affected_segments.length === 1 && risk.risk.focus_point?.[0] === 2100, 'risk detail parsed');

  const packets: AssistantPacket[] = [];
  const ndjson = [
    JSON.stringify({ type: 'start', provider: 'local' }),
    JSON.stringify({ type: 'tool_start', id: 'tool-1', name: 'update_task_draft' }),
    JSON.stringify({ type: 'tool_result', trace: result.traces[0] }),
    JSON.stringify({ type: 'result', result }),
    '',
  ].join('\n');
  const streamed = parseAssistantNdjson(ndjson, (packet) => packets.push(packet));
  assert(streamed.turn_id === result.turn_id && packets.length === 4, 'NDJSON complete');
  assert(packets[2].trace?.status === 'completed', 'tool trace packet');

  let invalidBoundary = false;
  try {
    parseAssistantResult({ ...result, dispatch_enabled: true } as unknown as ESObject);
  } catch (_err) {
    invalidBoundary = true;
  }
  assert(invalidBoundary, 'dispatch=true is rejected');

  let invalidPoints = false;
  try {
    parseAssistantResult({
      ...result,
      route: { ...result.route!, waypoints: [[150, 150], [4000, 200]], waypoint_count: 2 },
    } as unknown as ESObject);
  } catch (_err) {
    invalidPoints = true;
  }
  assert(invalidPoints, 'out-of-scene preview is rejected');

  const health = parseAssistantHealth({
    status: 'ok', protocol: 'aeris-assistant-1', provider: 'maas', model_configured: true, dispatch_enabled: false,
  } as ESObject);
  assert(health.provider === 'maas' && health.model_configured, 'assistant health');
  const capabilities = parseCapabilities({
    available: ['文档问答'], pending: ['飞控下发'], dispatch_enabled: false, is_simulated: true,
  } as ESObject);
  assert(capabilities.available.length === 1 && capabilities.pending[0] === '飞控下发', 'capabilities');

  const places = parsePlaceSearch({
    places: [{ name: '示例地点', address: '示例地址', point: [121.4737, 31.2304], source: 'osm_search', capturedAt: '2026-12-04T06:00:00Z' }],
    source: 'cache', crs: 'EPSG:4326',
  } as ESObject);
  assert(places.places[0].point[0] === 121.4737, 'WGS84 place search');

  const digest = 'a'.repeat(64);
  const focused = parseAssistantResult({
    ...result,
    presentation: {
      version: 2,
      blocks: [
        {
          type: 'metrics', title: '飞行状态', source: '演示遥测', as_of: null, note: '不是实测',
          items: [{ label: '电量', value: 83.4, unit: '%' }],
        },
        {
          type: 'table', title: '拐点', source: '演示', as_of: null, note: '',
          columns: ['航点', '依据'], rows: [[2, '绕行']],
        },
        {
          type: 'route', title: '预览', source: '演示', as_of: null, note: '仅几何',
          route_id: 'preview-v1', draft_digest: 'draft-v1', length_m: 10,
          waypoints: [[150, 150], [600, 700]],
        },
        {
          type: 'timeline', title: '预计航点时刻', source: '演示', as_of: null, note: '规划演练',
          items: [{
            time: '起飞后 10s', title: '航点 2', detail: '转向', level: 'info',
            focus: { route_id: 'v1', inspection_digest: digest, waypoint: 2 },
          }, {
            time: '起飞后 0s', title: '航点 1', detail: '起点', level: 'info',
          }],
        },
        { type: 'env_matrix', title: '环境', source: '演示', as_of: null, note: '', verdict: 'unknown' },
      ],
    },
  } as unknown as ESObject);
  assert(focused.presentation?.version === 2, 'version 2 presentation kept');
  assert(focused.presentation?.blocks.length === 4, 'unknown version 2 block skipped');
  assert(focused.presentation?.blocks[0].metrics[0].value === 83.4, 'metrics still parsed beside focus');
  assert(focused.presentation?.blocks[1].rows[0][0] === 2, 'table still parsed');
  assert(focused.presentation?.blocks[2].route?.waypoints.length === 2, 'route still parsed');
  const timeline = focused.presentation?.blocks[3].timeline ?? [];
  assert(timeline[0].focus?.waypoint === 2 && timeline[0].focus?.inspection_digest === digest, 'focus parsed');
  assert(timeline[0].focus?.route_id === 'v1', 'focus route id');
  assert(timeline[1].focus === null, 'timeline without focus stays empty');

  const dropped = parseAssistantResult({
    ...result,
    presentation: {
      version: 2,
      blocks: [
        {
          type: 'metrics', title: '飞行状态', source: '演示遥测', as_of: null, note: '不是实测',
          items: [{ label: '电量', value: 83.4, unit: '%' }],
        },
        {
          type: 'timeline', title: '预计航点时刻', source: '演示', as_of: null, note: '',
          items: [{
            time: '起飞后 10s', title: '航点 2', detail: '', level: 'info',
            focus: { route_id: 'v1', inspection_digest: 'not-a-digest', waypoint: 2 },
          }],
        },
      ],
    },
  } as unknown as ESObject);
  assert(dropped.presentation?.blocks.length === 1 && dropped.presentation?.blocks[0].type === 'metrics',
    'invalid focus drops only that block');

  const versionOnly = parseAssistantResult({
    ...result,
    presentation: { version: 3, blocks: [] },
  } as unknown as ESObject);
  assert(versionOnly.presentation === null, 'unknown presentation version is ignored');

  const mismatch = readRouteInsight({
    status: 'route_mismatch',
    reason: '当前地图与工单路线版本不同，未借用旧路线的时间与拐点。',
  } as ESObject);
  assert(!mismatch.playable && mismatch.profile === null && mismatch.reason.indexOf('工单路线') >= 0,
    'insight mismatch is not playable');
  let insightBoundary = false;
  try {
    readRouteInsight({
      status: 'ok', dispatch_enabled: true, is_simulated: true, frame: 'ENU', route_id: 'v1',
      inspection_digest: digest, timing_source: '演练', limitation: '规划演练',
      building_basis: { status: 'unavailable', reason: '未核实' },
      length_m: 10, duration_s: 1, time_knots: [{ distance_m: 0, elapsed_s: 0 }, { distance_m: 10, elapsed_s: 1 }],
      waypoint_times: [
        { waypoint: 1, point: [0, 0], distance_m: 0, elapsed_s: 0, at: null },
        { waypoint: 2, point: [10, 0], distance_m: 10, elapsed_s: 1, at: null },
      ],
      turns: [], turn_count: 0,
    } as ESObject);
  } catch (_err) {
    insightBoundary = true;
  }
  assert(insightBoundary, 'insight dispatch=true is rejected');

  const root = dirname(fileURLToPath(import.meta.url));
  const sceneText = readFileSync(join(root, '../entry/src/main/resources/rawfile/mock/scene_v0.json'), 'utf8');
  const scene = parseScene(unwrapPayload(sceneText));
  const bounds = collectBounds(scene, null, null, [[150, 150], [2650, 2750]]);
  assert(bounds.minX < 0 && bounds.maxX >= 2650 && bounds.maxY >= 2750, 'bounds include real data');
  assert(routeDistance([[0, 0], [300, 400]]) === 500, 'route distance');
  assert(polygonContains(2500, 2500, scene.restriction_zones[3].rings), 'zone contains point');
  assert(zoneAt(scene, 2500, 2500)?.id === 'R04', 'tap selects R04');
  assert(zoneAt(scene, 2999, 2999) === null, 'outside zones stays unselected');

  const terrainModel = new DemoTerrainModel();
  const firstTerrain = terrainModel.inject();
  const secondTerrain = terrainModel.inject();
  assert(firstTerrain.revision === 1 && firstTerrain.count > 0 && firstTerrain.bounds !== null, 'demo terrain first patch');
  assert(secondTerrain.revision === 2 && secondTerrain.maxDelta > 0, 'demo terrain revision and delta');
  assert(createDemoContext([], secondTerrain).terrain?.revision === 2, 'assistant carries explicit demo terrain');
  assert(createDemoContext([], secondTerrain).telemetry_mode === 'demo', 'demo telemetry is not live');

  console.log('assistant and map tests passed');
}

try {
  main();
} catch (err) {
  console.error(err);
  process.exit(1);
}
