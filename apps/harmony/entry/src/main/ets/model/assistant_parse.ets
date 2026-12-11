import { ParseError } from './errors';
import type { JsonObject, JsonValue } from './json_types';
import {
  asObject,
  nullBool,
  nullNumber,
  nullString,
  objectList,
  reqBool,
  reqNumber,
  reqString,
  stringField,
  stringList
} from './json_read';
import type {
  AssistantDraft,
  AssistantHealth,
  AssistantMapPin,
  AssistantPacket,
  AssistantResult,
  Capabilities,
  ChartDatum,
  ChartSpec,
  ChoiceOption,
  Clarification,
  ClarificationQuestion,
  DocumentExcerpt,
  GeoPlace,
  MetricItem,
  PlaceSearchResult,
  BuildingBasis,
  InsightRead,
  Presentation,
  PresentationBlock,
  PreviewRoute,
  RiskResult,
  RiskSegment,
  RouteInsight,
  RoutePointFocus,
  RouteTurn,
  TaskStatus,
  TimeKnot,
  TimelineItem,
  ToolTrace,
  WaypointTime
} from './assistant_types';

interface PreviewRoutePayload {
  status: string;
  route_id: JsonValue;
  draft_digest: JsonValue;
  waypoints: JsonValue;
  length_m: JsonValue;
  waypoint_count: number;
  source: JsonValue;
  assumptions: JsonValue;
  dispatch_enabled: boolean;
}

function optionalObject(value: JsonValue): JsonObject | null {
  if (value === undefined || value === null) {
    return null;
  }
  return asObject(value, '助手字段');
}

function optionalText(obj: JsonObject, key: string): string {
  const value = nullString(obj, key, '助手');
  return value === null ? '' : value;
}

function optionalNumber(obj: JsonObject, key: string): number {
  const value = nullNumber(obj, key, '助手');
  return value === null ? 0 : value;
}

function optionalBool(obj: JsonObject, key: string): boolean {
  const value = nullBool(obj, key, '助手');
  return value === null ? false : value;
}

export function parseAssistantDraft(raw: JsonValue): AssistantDraft | null {
  if (raw === undefined || raw === null) {
    return null;
  }
  const obj = asObject(raw, 'draft');
  const name = reqString(obj, 'name', 'draft');
  const origin = nullString(obj, 'origin', 'draft');
  const destination = nullString(obj, 'destination', 'draft');
  const payload = nullNumber(obj, 'payload_kg', 'draft');
  const priority = reqString(obj, 'priority', 'draft');
  if (name.length > 80 || (origin !== null && origin.length > 120) ||
    (destination !== null && destination.length > 120) ||
    (payload !== null && (payload < 0 || payload > 100)) || (priority !== 'P1' && priority !== 'P2')) {
    throw new ParseError('任务草稿字段超出协议范围');
  }
  return { name: name, origin: origin, destination: destination, payload_kg: payload, priority: priority };
}

export function parseTrace(raw: JsonValue): ToolTrace {
  const obj = asObject(raw, 'trace');
  const id = reqString(obj, 'id', 'trace');
  const name = reqString(obj, 'name', 'trace');
  const status = reqString(obj, 'status', 'trace');
  if (id.length > 200 || name.length > 128 ||
    (status !== 'running' && status !== 'completed' && status !== 'error')) {
    throw new ParseError('工具轨迹格式不合法');
  }
  return {
    id: id,
    name: name,
    status: status,
    elapsed_ms: optionalNumber(obj, 'elapsed_ms'),
    source: optionalText(obj, 'source'),
    arguments: optionalObject(obj['arguments']) || {},
    result: optionalObject(obj['result']) || {}
  };
}

function parsePoint(raw: JsonValue, label: string, geographic: boolean): number[] {
  if (!Array.isArray(raw) || raw.length !== 2) {
    throw new ParseError(label + ' 必须是两个坐标值');
  }
  const x = raw[0] as JsonValue;
  const y = raw[1] as JsonValue;
  if (typeof x !== 'number' || typeof y !== 'number' || !Number.isFinite(x) || !Number.isFinite(y)) {
    throw new ParseError(label + ' 坐标不是有限数字');
  }
  if (geographic) {
    if (x < -180 || x > 180 || y < -85.0511 || y > 85.0511) {
      throw new ParseError(label + ' 不是有效 WGS84 经纬度');
    }
  } else if (x < 0 || x > 3000 || y < 0 || y > 3000) {
    throw new ParseError(label + ' 超出 ENU 场景范围');
  }
  return [x, y];
}

function parseWaypoints(raw: JsonValue, label: string): number[][] {
  if (!Array.isArray(raw) || raw.length < 2 || raw.length > 5000) {
    throw new ParseError(label + ' 航点数量不在协议范围内');
  }
  const points: number[][] = [];
  for (let i = 0; i < raw.length; i++) {
    points.push(parsePoint(raw[i] as JsonValue, label + '[' + String(i) + ']', false));
  }
  return points;
}

function parsePreview(raw: JsonValue): PreviewRoute | null {
  if (raw === undefined || raw === null) {
    return null;
  }
  const obj = asObject(raw, 'route');
  if (stringField(obj, 'status', 'route') === 'blocked') {
    return null;
  }
  if (stringField(obj, 'status', 'route') !== 'geometry_only') {
    throw new ParseError('未知路线预览状态');
  }
  const points = parseWaypoints(obj['waypoints'], 'route.waypoints');
  const count = reqNumber(obj, 'waypoint_count', 'route');
  if (count !== points.length || reqBool(obj, 'dispatch_enabled', 'route') !== false) {
    throw new ParseError('路线预览计数或执行边界不一致');
  }
  return {
    status: 'geometry_only',
    route_id: reqString(obj, 'route_id', 'route'),
    draft_digest: reqString(obj, 'draft_digest', 'route'),
    waypoints: points,
    length_m: reqNumber(obj, 'length_m', 'route'),
    waypoint_count: count,
    source: optionalText(obj, 'source'),
    assumptions: optionalText(obj, 'assumptions'),
    dispatch_enabled: false
  };
}

function parseRisk(raw: JsonValue): RiskResult | null {
  const obj = optionalObject(raw);
  if (obj === null) {
    return null;
  }
  const focus = obj['focus_point'];
  const affected: RiskSegment[] = [];
  const rawSegments = obj['affected_segments'];
  if (rawSegments !== undefined && rawSegments !== null) {
    const rows = objectList(rawSegments, 'risk.affected_segments');
    for (let i = 0; i < rows.length; i++) {
      const distances = rows[i]['distance_m'];
      if (!Array.isArray(distances) || distances.length !== 2 ||
        typeof distances[0] !== 'number' || typeof distances[1] !== 'number' ||
        !Number.isFinite(distances[0]) || !Number.isFinite(distances[1])) {
        throw new ParseError('风险航段距离格式不合法');
      }
      affected.push({
        segment: reqNumber(rows[i], 'segment', 'risk.affected_segments'),
        distance_m: [distances[0], distances[1]]
      });
    }
  }
  return {
    status: reqString(obj, 'status', 'risk'),
    focus_point: focus === undefined || focus === null ? null : parsePoint(focus, 'risk.focus_point', false),
    remaining_segment_count: nullNumber(obj, 'remaining_segment_count', 'risk'),
    affected_segments: affected,
    terrain_revision: nullNumber(obj, 'terrain_revision', 'risk'),
    limitation: optionalText(obj, 'limitation'),
    source: optionalText(obj, 'source'),
    stale: optionalBool(obj, 'stale')
  };
}

function parseDocuments(raw: JsonValue): DocumentExcerpt[] {
  if (raw === undefined || raw === null) {
    return [];
  }
  const rows = objectList(raw, 'documents');
  const docs: DocumentExcerpt[] = [];
  for (let i = 0; i < rows.length; i++) {
    const label = 'documents[' + String(i) + ']';
    docs.push({
      path: reqString(rows[i], 'path', label),
      heading: reqString(rows[i], 'heading', label),
      start_line: reqNumber(rows[i], 'start_line', label),
      end_line: reqNumber(rows[i], 'end_line', label),
      revision: optionalText(rows[i], 'revision'),
      text: optionalText(rows[i], 'text')
    });
  }
  return docs;
}

function parseOptions(raw: JsonValue, label: string): ChoiceOption[] {
  if (raw === undefined || raw === null) {
    return [];
  }
  const rows = objectList(raw, label);
  const options: ChoiceOption[] = [];
  for (let i = 0; i < rows.length; i++) {
    options.push({
      label: reqString(rows[i], 'label', label),
      value: reqString(rows[i], 'value', label)
    });
  }
  return options;
}

function parseClarification(raw: JsonValue): Clarification | null {
  const obj = optionalObject(raw);
  if (obj === null) {
    return null;
  }
  const questionRows = objectList(obj['questions'], 'clarification.questions');
  const questions: ClarificationQuestion[] = [];
  for (let i = 0; i < questionRows.length; i++) {
    questions.push({
      field: reqString(questionRows[i], 'field', 'clarification.questions'),
      question: reqString(questionRows[i], 'question', 'clarification.questions'),
      current: nullString(questionRows[i], 'current', 'clarification.questions'),
      options: parseOptions(questionRows[i]['options'], 'clarification.options')
    });
  }
  const pinRows = objectList(obj['map_pins'], 'clarification.map_pins');
  const pins: AssistantMapPin[] = [];
  for (let i = 0; i < pinRows.length; i++) {
    const point = pinRows[i]['point'];
    pins.push({
      field: reqString(pinRows[i], 'field', 'clarification.map_pins'),
      name: reqString(pinRows[i], 'name', 'clarification.map_pins'),
      point: point === undefined || point === null ? null : parsePoint(point, 'clarification.map_pin', true),
      crs: optionalText(pinRows[i], 'crs'),
      source: optionalText(pinRows[i], 'source'),
      address: optionalText(pinRows[i], 'address'),
      confirmed: optionalBool(pinRows[i], 'confirmed'),
      note: optionalText(pinRows[i], 'note')
    });
  }
  const draftValues = optionalObject(obj['draft_values']);
  const weather = optionalObject(obj['weather_feasibility']);
  if (reqBool(obj, 'dispatch_enabled', 'clarification') !== false ||
    reqBool(obj, 'is_simulated', 'clarification') !== true) {
    throw new ParseError('待确认工单的仿真或执行边界不合法');
  }
  return {
    status: reqString(obj, 'status', 'clarification'),
    source: optionalText(obj, 'source'),
    questions: questions,
    map_pins: pins,
    scheduled_for: draftValues === null ? null : nullString(draftValues, 'scheduled_for', 'clarification'),
    payload_kg: draftValues === null ? null : nullNumber(draftValues, 'payload_kg', 'clarification'),
    priority: draftValues === null ? null : nullString(draftValues, 'priority', 'clarification'),
    weather_note: weather === null ? '' : optionalText(weather, 'note'),
    summary: reqString(obj, 'summary', 'clarification'),
    is_simulated: true,
    dispatch_enabled: false
  };
}

function parseTaskStatus(raw: JsonValue): TaskStatus | null {
  const obj = optionalObject(raw);
  if (obj === null) {
    return null;
  }
  return {
    source: reqString(obj, 'source', 'task_status'),
    task_id: reqString(obj, 'task_id', 'task_status'),
    scenario_id: reqString(obj, 'scenario_id', 'task_status'),
    planning_label: reqString(obj, 'planning_label', 'task_status'),
    execution_label: nullString(obj, 'execution_label', 'task_status'),
    ack_accepted: nullBool(obj, 'ack_accepted', 'task_status'),
    plan_version: nullString(obj, 'plan_version', 'task_status')
  };
}

function blockBase(obj: JsonObject): PresentationBlock {
  return {
    type: reqString(obj, 'type', 'presentation.block'),
    title: reqString(obj, 'title', 'presentation.block'),
    source: reqString(obj, 'source', 'presentation.block'),
    as_of: nullString(obj, 'as_of', 'presentation.block'),
    note: optionalText(obj, 'note'),
    metrics: [],
    chart: null,
    columns: [],
    rows: [],
    timeline: [],
    route: null
  };
}

function parseMetrics(obj: JsonObject, block: PresentationBlock): void {
  const rows = objectList(obj['items'], 'presentation.metrics');
  if (rows.length === 0 || rows.length > 8) {
    throw new ParseError('指标卡数量不合法');
  }
  for (let i = 0; i < rows.length; i++) {
    const item: MetricItem = {
      label: reqString(rows[i], 'label', 'presentation.metric'),
      value: nullNumber(rows[i], 'value', 'presentation.metric'),
      unit: optionalText(rows[i], 'unit')
    };
    block.metrics.push(item);
  }
}

function parseChart(obj: JsonObject, block: PresentationBlock): void {
  const raw = asObject(obj['chart'], 'presentation.chart');
  const kind = reqString(raw, 'type', 'presentation.chart');
  if (kind !== 'bar' && kind !== 'pie' && kind !== 'line') {
    throw new ParseError('不支持的图表类型');
  }
  const rows = objectList(raw['data'], 'presentation.chart.data');
  if (rows.length === 0 || rows.length > 12) {
    throw new ParseError('图表数据点数量不合法');
  }
  const data: ChartDatum[] = [];
  for (let i = 0; i < rows.length; i++) {
    const value = reqNumber(rows[i], 'value', 'presentation.chart.datum');
    if (kind === 'pie' && value < 0) {
      throw new ParseError('饼图不能有负值');
    }
    data.push({ label: reqString(rows[i], 'label', 'presentation.chart.datum'), value: value });
  }
  const chart: ChartSpec = {
    type: kind,
    title: reqString(raw, 'title', 'presentation.chart'),
    unit: optionalText(raw, 'unit'),
    data: data
  };
  block.chart = chart;
}

function parseTable(obj: JsonObject, block: PresentationBlock): void {
  const columns = stringList(obj, 'columns', 'presentation.table');
  if (columns.length === 0 || columns.length > 6 || !Array.isArray(obj['rows'])) {
    throw new ParseError('表格列定义不合法');
  }
  const rawRows = obj['rows'] as JsonValue[];
  if (rawRows.length > 20) {
    throw new ParseError('表格行数超过协议上限');
  }
  for (let i = 0; i < rawRows.length; i++) {
    const raw = rawRows[i];
    if (!Array.isArray(raw) || raw.length !== columns.length) {
      throw new ParseError('表格行与列数量不一致');
    }
    const row: (string | number | null)[] = [];
    for (let j = 0; j < raw.length; j++) {
      const cell = raw[j] as JsonValue;
      if (cell !== null && typeof cell !== 'string' && typeof cell !== 'number') {
        throw new ParseError('表格单元格类型不合法');
      }
      row.push(cell as string | number | null);
    }
    block.rows.push(row);
  }
  block.columns = columns;
}

function hexDigest(value: string): boolean {
  return value.length === 64 && /^[a-f0-9]{64}$/.test(value);
}

function parseRouteFocus(raw: JsonValue): RoutePointFocus | null {
  if (raw === undefined || raw === null) {
    return null;
  }
  const obj = asObject(raw, 'presentation.timeline.focus');
  const routeId = reqString(obj, 'route_id', 'presentation.timeline.focus');
  const digest = reqString(obj, 'inspection_digest', 'presentation.timeline.focus');
  const waypoint = reqNumber(obj, 'waypoint', 'presentation.timeline.focus');
  if (routeId.length > 160 || !hexDigest(digest) || !Number.isInteger(waypoint) || waypoint < 1 || waypoint > 1000) {
    throw new ParseError('航点定位焦点不在协议范围内');
  }
  return { route_id: routeId, inspection_digest: digest, waypoint: waypoint };
}

function parseTimeline(obj: JsonObject, block: PresentationBlock): void {
  const rows = objectList(obj['items'], 'presentation.timeline');
  if (rows.length > 30) {
    throw new ParseError('时间线条目超过协议上限');
  }
  for (let i = 0; i < rows.length; i++) {
    const item: TimelineItem = {
      time: reqString(rows[i], 'time', 'presentation.timeline'),
      title: reqString(rows[i], 'title', 'presentation.timeline'),
      detail: optionalText(rows[i], 'detail'),
      level: optionalText(rows[i], 'level'),
      focus: parseRouteFocus(rows[i]['focus'])
    };
    block.timeline.push(item);
  }
}

function parsePresentation(raw: JsonValue): Presentation | null {
  const root = optionalObject(raw);
  // 带航点 focus 的时间线由后端标成 version 2；不认识的块仍跳过。
  if (root === null || (root['version'] !== 1 && root['version'] !== 2) || !Array.isArray(root['blocks'])) {
    return null;
  }
  const rows = root['blocks'] as JsonValue[];
  const blocks: PresentationBlock[] = [];
  const limit = Math.min(6, rows.length);
  for (let i = 0; i < limit; i++) {
    try {
      const obj = asObject(rows[i], 'presentation.block');
      const block = blockBase(obj);
      if (block.type === 'metrics') {
        parseMetrics(obj, block);
      } else if (block.type === 'chart') {
        parseChart(obj, block);
      } else if (block.type === 'table') {
        parseTable(obj, block);
      } else if (block.type === 'timeline') {
        parseTimeline(obj, block);
      } else if (block.type === 'route') {
        const routeObject: PreviewRoutePayload = {
          status: 'geometry_only',
          route_id: obj['route_id'],
          draft_digest: obj['draft_digest'],
          waypoints: obj['waypoints'],
          length_m: obj['length_m'],
          waypoint_count: Array.isArray(obj['waypoints']) ? (obj['waypoints'] as JsonValue[]).length : 0,
          source: obj['source'],
          assumptions: obj['note'],
          dispatch_enabled: false
        };
        block.route = parsePreview(routeObject);
      } else {
        continue;
      }
      blocks.push(block);
    } catch (_err) {
      // 与网页端一致：单个未知富界面块退回文字回答，不影响其他证据。
    }
  }
  return blocks.length === 0 ? null : { version: root['version'] === 2 ? 2 : 1, blocks: blocks };
}

export function parseAssistantResult(raw: JsonValue): AssistantResult {
  const obj = asObject(raw, 'assistant.result');
  const text = stringField(obj, 'text', 'assistant.result');
  const provider = reqString(obj, 'provider', 'assistant.result');
  if (text.length > 6000 || (provider !== 'local' && provider !== 'maas') ||
    reqBool(obj, 'dispatch_enabled', 'assistant.result') !== false ||
    reqBool(obj, 'is_simulated', 'assistant.result') !== true) {
    throw new ParseError('助手响应的来源、长度或执行边界不合法');
  }
  const traceRows = objectList(obj['traces'], 'assistant.traces');
  if (traceRows.length > 8) {
    throw new ParseError('工具调用超过协议上限');
  }
  const traces: ToolTrace[] = [];
  for (let i = 0; i < traceRows.length; i++) {
    traces.push(parseTrace(traceRows[i]));
  }
  return {
    turn_id: reqString(obj, 'turn_id', 'assistant.result'),
    provider: provider,
    text: text,
    traces: traces,
    documents: parseDocuments(obj['documents']),
    draft: parseAssistantDraft(obj['draft']),
    draft_digest: nullString(obj, 'draft_digest', 'assistant.result'),
    route: parsePreview(obj['route']),
    risk: parseRisk(obj['risk']),
    task_status: parseTaskStatus(obj['task_status']),
    dispatch_enabled: false,
    is_simulated: true,
    created_at: reqString(obj, 'created_at', 'assistant.result'),
    clarification: parseClarification(obj['clarification']),
    presentation: parsePresentation(obj['presentation'])
  };
}

export function parseAssistantHealth(raw: JsonValue): AssistantHealth {
  const obj = asObject(raw, 'assistant.health');
  const provider = reqString(obj, 'provider', 'assistant.health');
  if (reqString(obj, 'status', 'assistant.health') !== 'ok' ||
    reqString(obj, 'protocol', 'assistant.health') !== 'aeris-assistant-1' ||
    (provider !== 'local' && provider !== 'maas') || reqBool(obj, 'dispatch_enabled', 'assistant.health') !== false) {
    throw new ParseError('助手服务协议不匹配');
  }
  return {
    provider: provider,
    status: 'ok',
    model_configured: reqBool(obj, 'model_configured', 'assistant.health'),
    dispatch_enabled: false,
    protocol: 'aeris-assistant-1'
  };
}

export function parseCapabilities(raw: JsonValue): Capabilities {
  const obj = asObject(raw, 'assistant.capabilities');
  if (reqBool(obj, 'dispatch_enabled', 'assistant.capabilities') !== false ||
    reqBool(obj, 'is_simulated', 'assistant.capabilities') !== true) {
    throw new ParseError('助手能力清单的执行或仿真边界不合法');
  }
  return {
    available: stringList(obj, 'available', 'assistant.capabilities'),
    pending: stringList(obj, 'pending', 'assistant.capabilities'),
    dispatch_enabled: false,
    is_simulated: true
  };
}

export function parseAssistantPacket(raw: JsonValue): AssistantPacket {
  const obj = asObject(raw, 'assistant.packet');
  const type = reqString(obj, 'type', 'assistant.packet');
  const packet: AssistantPacket = {
    type: type,
    provider: optionalText(obj, 'provider'),
    id: optionalText(obj, 'id'),
    name: optionalText(obj, 'name'),
    trace: null,
    result: null,
    message: optionalText(obj, 'message')
  };
  if (type === 'tool_start') {
    if (packet.id.length === 0 || packet.name.length === 0) {
      throw new ParseError('助手工具状态不完整');
    }
  } else if (type === 'tool_result') {
    packet.trace = parseTrace(obj['trace']);
  } else if (type === 'result') {
    packet.result = parseAssistantResult(obj['result']);
  } else if (type === 'error') {
    throw new ParseError(packet.message.length === 0 ? '助手返回错误' : packet.message);
  } else if (type !== 'start' && type !== 'heartbeat') {
    throw new ParseError('未知助手事件：' + type);
  }
  return packet;
}

/** 完整消费 NDJSON；任何不完整或伪造边界的结果都不会被页面采用。 */
export function parseAssistantNdjson(text: string, onPacket: (packet: AssistantPacket) => void): AssistantResult {
  if (text.length > 2000000) {
    throw new ParseError('助手响应超过大小上限');
  }
  const lines = text.split('\n');
  let result: AssistantResult | null = null;
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i].trim();
    if (line.length === 0) {
      continue;
    }
    let raw: JsonValue;
    try {
      raw = JSON.parse(line) as JsonValue;
    } catch (_err) {
      throw new ParseError('助手 NDJSON 第 ' + String(i + 1) + ' 行不是合法 JSON');
    }
    const packet = parseAssistantPacket(raw);
    if (packet.result !== null) {
      result = packet.result;
    }
    onPacket(packet);
  }
  if (result === null) {
    throw new ParseError('连接结束，但没有收到完整助手结果');
  }
  return result;
}


export function parsePlaceSearch(raw: JsonValue): PlaceSearchResult {
  const obj = asObject(raw, 'places.search');
  if (reqString(obj, 'crs', 'places.search') !== 'EPSG:4326') {
    throw new ParseError('地点搜索没有使用 WGS84 / EPSG:4326');
  }
  const rows = objectList(obj['places'], 'places.search.places');
  if (rows.length > 5) {
    throw new ParseError('地点搜索结果超过协议上限');
  }
  const places: GeoPlace[] = [];
  for (let i = 0; i < rows.length; i++) {
    places.push({
      name: reqString(rows[i], 'name', 'places.search.place'),
      address: optionalText(rows[i], 'address'),
      point: parsePoint(rows[i]['point'], 'places.search.point', true),
      source: optionalText(rows[i], 'source'),
      capturedAt: optionalText(rows[i], 'capturedAt')
    });
  }
  return {
    places: places,
    source: optionalText(obj, 'source'),
    crs: 'EPSG:4326',
    unavailable: optionalBool(obj, 'unavailable'),
    note: optionalText(obj, 'note')
  };
}

function parseFinitePoint(raw: JsonValue, label: string): number[] {
  if (!Array.isArray(raw) || raw.length !== 2) {
    throw new ParseError(label + ' 必须是两个坐标值');
  }
  const x = raw[0] as JsonValue;
  const y = raw[1] as JsonValue;
  if (typeof x !== 'number' || typeof y !== 'number' || !Number.isFinite(x) || !Number.isFinite(y)) {
    throw new ParseError(label + ' 坐标不是有限数字');
  }
  return [x, y];
}

function reqInt(obj: JsonObject, key: string, label: string, min: number, max: number): number {
  const value = reqNumber(obj, key, label);
  if (!Number.isInteger(value) || value < min || value > max) {
    throw new ParseError(label + '.' + key + ' 超出协议范围');
  }
  return value;
}

function parseBuildingBasis(raw: JsonValue): BuildingBasis {
  const obj = asObject(raw, 'insight.building_basis');
  const sceneId = nullString(obj, 'scene_id', 'insight.building_basis');
  const fetchedAt = nullString(obj, 'fetched_at', 'insight.building_basis');
  return {
    status: reqString(obj, 'status', 'insight.building_basis'),
    scene_id: sceneId === null ? '' : sceneId,
    fetched_at: fetchedAt === null ? '' : fetchedAt,
    reason: reqString(obj, 'reason', 'insight.building_basis')
  };
}

function parseKnots(raw: JsonValue): TimeKnot[] {
  const rows = objectList(raw, 'insight.time_knots');
  const knots: TimeKnot[] = [];
  for (let i = 0; i < rows.length; i++) {
    knots.push({
      distance_m: reqNumber(rows[i], 'distance_m', 'insight.time_knots'),
      elapsed_s: reqNumber(rows[i], 'elapsed_s', 'insight.time_knots')
    });
  }
  return knots;
}

function parseWaypointTimes(raw: JsonValue): WaypointTime[] {
  const rows = objectList(raw, 'insight.waypoint_times');
  const times: WaypointTime[] = [];
  for (let i = 0; i < rows.length; i++) {
    const label = 'insight.waypoint_times[' + String(i) + ']';
    times.push({
      waypoint: reqInt(rows[i], 'waypoint', label, 1, 1000),
      point: parseFinitePoint(rows[i]['point'], label + '.point'),
      distance_m: reqNumber(rows[i], 'distance_m', label),
      elapsed_s: reqNumber(rows[i], 'elapsed_s', label),
      at: nullString(rows[i], 'at', label)
    });
  }
  return times;
}

function parseTurns(raw: JsonValue): RouteTurn[] {
  const rows = objectList(raw, 'insight.turns');
  const turns: RouteTurn[] = [];
  for (let i = 0; i < rows.length; i++) {
    const label = 'insight.turns[' + String(i) + ']';
    turns.push({
      waypoint: reqInt(rows[i], 'waypoint', label, 1, 1000),
      angle_deg: reqNumber(rows[i], 'angle_deg', label),
      direction: reqString(rows[i], 'direction', label),
      distance_m: reqNumber(rows[i], 'distance_m', label),
      elapsed_s: reqNumber(rows[i], 'elapsed_s', label),
      reason: reqString(rows[i], 'reason', label),
      before_waypoint: reqInt(rows[i], 'before_waypoint', label, 1, 1000),
      after_waypoint: reqInt(rows[i], 'after_waypoint', label, 1, 1000),
      building_ids: stringList(rows[i], 'building_ids', label),
      zone_ids: stringList(rows[i], 'zone_ids', label),
      path_building_clear: nullBool(rows[i], 'path_building_clear', label)
    });
  }
  return turns;
}

/** 读取航线时序。短错误体保留 reason；可播放结果必须标成仿真且未下发。建筑面数据不解析。 */
export function readRouteInsight(raw: JsonValue): InsightRead {
  const obj = asObject(raw, 'insight');
  const status = reqString(obj, 'status', 'insight');
  if (status !== 'ok') {
    const reason = optionalText(obj, 'reason');
    return {
      playable: false,
      status: status,
      reason: reason.length === 0 ? '没有可播放的航线时序' : reason,
      profile: null
    };
  }
  if (reqBool(obj, 'dispatch_enabled', 'insight') !== false || reqBool(obj, 'is_simulated', 'insight') !== true) {
    throw new ParseError('航线时序的仿真或执行边界不合法');
  }
  const frame = reqString(obj, 'frame', 'insight');
  const digest = reqString(obj, 'inspection_digest', 'insight');
  if ((frame !== 'ENU' && frame !== 'WGS84') || !hexDigest(digest)) {
    throw new ParseError('航线时序的坐标系或复核摘要不合法');
  }
  const routeId = reqString(obj, 'route_id', 'insight');
  if (routeId.length > 160) {
    throw new ParseError('航线时序的 route_id 超出协议范围');
  }
  const knots = parseKnots(obj['time_knots']);
  const waypointTimes = parseWaypointTimes(obj['waypoint_times']);
  const turns = parseTurns(obj['turns']);
  const turnCount = reqInt(obj, 'turn_count', 'insight', 0, 1000);
  if (turnCount !== turns.length) {
    throw new ParseError('航线时序的转向计数不一致');
  }
  const duration = reqNumber(obj, 'duration_s', 'insight');
  const length = reqNumber(obj, 'length_m', 'insight');
  if (duration < 0 || length < 0) {
    throw new ParseError('航线时序的长度或耗时不合法');
  }
  const profile: RouteInsight = {
    status: 'ok',
    route_id: routeId,
    intake_id: nullString(obj, 'intake_id', 'insight'),
    frame: frame,
    inspection_digest: digest,
    building_basis: parseBuildingBasis(obj['building_basis']),
    source: optionalText(obj, 'source'),
    length_m: length,
    duration_s: duration,
    departure_at: nullString(obj, 'departure_at', 'insight'),
    arrival_at: nullString(obj, 'arrival_at', 'insight'),
    timing_source: reqString(obj, 'timing_source', 'insight'),
    speed_mps: nullNumber(obj, 'speed_mps', 'insight'),
    time_knots: knots,
    waypoint_times: waypointTimes,
    turns: turns,
    turn_count: turnCount,
    is_simulated: true,
    dispatch_enabled: false,
    limitation: reqString(obj, 'limitation', 'insight')
  };
  const playable = duration > 0 && knots.length >= 2 && waypointTimes.length >= 2;
  return {
    playable: playable,
    status: 'ok',
    reason: playable ? '' : '没有可播放的航线时序',
    profile: profile
  };
}
