import type { JsonObject } from './json_types';

export interface AssistantDraft {
  name: string;
  origin: string | null;
  destination: string | null;
  payload_kg: number | null;
  priority: string;
}

export interface Telemetry {
  battery: number;
  voltage: number;
  current: number;
  energyWh: number | null;
  altitude: number;
  speed: number;
  climb: number;
  heading: number;
  pitch: number;
  roll: number;
  rssi: number;
  satellites: number;
  hdop: number;
  rtt: number;
  rotors: number[];
  motorTemp: number;
  coverage: number;
  scanned: number;
  totalCells: number;
  distanceToTarget: number;
  obstacleDistance: number;
}

export interface EventItem {
  id: string;
  time: string;
  type: string;
  title: string;
  detail: string;
}

export interface TerrainBounds {
  minX: number;
  minY: number;
  maxX: number;
  maxY: number;
}

export interface TerrainChange {
  revision: number;
  count: number;
  maxDelta: number;
  source: string;
  capturedAt: string;
  bounds: TerrainBounds | null;
}

export interface AssistantContext {
  is_simulated: boolean;
  sampled_at: string;
  task_id: string;
  selected_task_id: string | null;
  route_id: string;
  progress: number;
  telemetry_mode: string;
  telemetry: Telemetry | null;
  live_telemetry: JsonObject | null;
  terrain: TerrainChange | null;
  events: EventItem[];
}

export interface ToolTrace {
  id: string;
  name: string;
  status: string;
  elapsed_ms: number;
  source: string;
  arguments: JsonObject;
  result: JsonObject;
}

export interface DocumentExcerpt {
  path: string;
  heading: string;
  start_line: number;
  end_line: number;
  revision: string;
  text: string;
}

export interface PreviewRoute {
  status: string;
  route_id: string;
  draft_digest: string;
  waypoints: number[][];
  length_m: number;
  waypoint_count: number;
  source: string;
  assumptions: string;
  dispatch_enabled: boolean;
}

export interface RiskSegment {
  segment: number;
  distance_m: number[];
}

export interface RiskResult {
  status: string;
  focus_point: number[] | null;
  remaining_segment_count: number | null;
  affected_segments: RiskSegment[];
  terrain_revision: number | null;
  limitation: string;
  source: string;
  stale: boolean;
}

export interface ChoiceOption {
  label: string;
  value: string;
}

export interface ClarificationQuestion {
  field: string;
  question: string;
  current: string | null;
  options: ChoiceOption[];
}

export interface AssistantMapPin {
  field: string;
  name: string;
  point: number[] | null;
  crs: string;
  source: string;
  address: string;
  confirmed: boolean;
  note: string;
}

export interface Clarification {
  status: string;
  source: string;
  questions: ClarificationQuestion[];
  map_pins: AssistantMapPin[];
  scheduled_for: string | null;
  payload_kg: number | null;
  priority: string | null;
  weather_note: string;
  summary: string;
  is_simulated: boolean;
  dispatch_enabled: boolean;
}

export interface IntakeConfirmation {
  confirmation_id: string;
  text: string;
  origin: string;
  destination: string;
  origin_point: number[];
  destination_point: number[];
  scheduled_for: string;
  payload_kg: number;
  priority: string;
}

export interface TaskStatus {
  source: string;
  task_id: string;
  scenario_id: string;
  planning_label: string;
  execution_label: string | null;
  ack_accepted: boolean | null;
  plan_version: string | null;
}

export interface MetricItem {
  label: string;
  value: number | null;
  unit: string;
}

export interface ChartDatum {
  label: string;
  value: number;
}

export interface ChartSpec {
  type: string;
  title: string;
  unit: string;
  data: ChartDatum[];
}

/** 助手时间线可选动作。只含路线、复核摘要和航点序号，不含 URL。 */
export interface RoutePointFocus {
  route_id: string;
  inspection_digest: string;
  waypoint: number;
}

export interface TimelineItem {
  time: string;
  title: string;
  detail: string;
  level: string;
  focus: RoutePointFocus | null;
}

export interface BuildingBasis {
  status: string;
  scene_id: string;
  fetched_at: string;
  reason: string;
}

export interface TimeKnot {
  distance_m: number;
  elapsed_s: number;
}

export interface WaypointTime {
  waypoint: number;
  point: number[];
  distance_m: number;
  elapsed_s: number;
  at: string | null;
}

export interface RouteTurn {
  waypoint: number;
  angle_deg: number;
  direction: string;
  distance_m: number;
  elapsed_s: number;
  reason: string;
  before_waypoint: number;
  after_waypoint: number;
  building_ids: string[];
  zone_ids: string[];
  path_building_clear: boolean | null;
}

/** POST /api/assistant/navigation/insight 的可播放结果。建筑 GeoJSON 不进入页面。 */
export interface RouteInsight {
  status: string;
  route_id: string;
  intake_id: string | null;
  frame: string;
  inspection_digest: string;
  building_basis: BuildingBasis;
  source: string;
  length_m: number;
  duration_s: number;
  departure_at: string | null;
  arrival_at: string | null;
  timing_source: string;
  speed_mps: number | null;
  time_knots: TimeKnot[];
  waypoint_times: WaypointTime[];
  turns: RouteTurn[];
  turn_count: number;
  is_simulated: boolean;
  dispatch_enabled: boolean;
  limitation: string;
}

export interface InsightRead {
  playable: boolean;
  status: string;
  reason: string;
  profile: RouteInsight | null;
}

/** 与控制台 useFlightPreview 提交的只读请求体一致。 */
export interface InsightRequest {
  route_id: string;
  task_id: string | null;
  frame: string;
  source: string;
  waypoints: number[][];
  intake_id: string | null;
  scheduled_for: string | null;
  preview_speed_mps: number | null;
}

/** 解析后按 type 使用对应字段；不支持的块不会进入页面。 */
export interface PresentationBlock {
  type: string;
  title: string;
  source: string;
  as_of: string | null;
  note: string;
  metrics: MetricItem[];
  chart: ChartSpec | null;
  columns: string[];
  rows: (string | number | null)[][];
  timeline: TimelineItem[];
  route: PreviewRoute | null;
}

export interface Presentation {
  version: number;
  blocks: PresentationBlock[];
}

export interface AssistantResult {
  turn_id: string;
  provider: string;
  text: string;
  traces: ToolTrace[];
  documents: DocumentExcerpt[];
  draft: AssistantDraft | null;
  draft_digest: string | null;
  route: PreviewRoute | null;
  risk: RiskResult | null;
  task_status: TaskStatus | null;
  dispatch_enabled: boolean;
  is_simulated: boolean;
  created_at: string;
  clarification: Clarification | null;
  presentation: Presentation | null;
}

export interface Capabilities {
  available: string[];
  pending: string[];
  dispatch_enabled: boolean;
  is_simulated: boolean;
}

export interface AssistantHealth {
  provider: string;
  status: string;
  model_configured: boolean;
  dispatch_enabled: boolean;
  protocol: string;
}

export interface AssistantPacket {
  type: string;
  provider: string;
  id: string;
  name: string;
  trace: ToolTrace | null;
  result: AssistantResult | null;
  message: string;
}

export interface HistoryItem {
  role: string;
  content: string;
}

export interface TurnRequest {
  request_id: string;
  text: string;
  history: HistoryItem[];
  draft: AssistantDraft | null;
  context: AssistantContext;
  web_search: boolean;
  confirmation: IntakeConfirmation | null;
}

export function toolLabel(name: string): string {
  switch (name) {
    case 'search_project_docs': return '检索项目文档';
    case 'get_flight_status': return '读取遥测快照';
    case 'get_task_status': return '查询当前联调任务';
    case 'list_events': return '查询页面事件';
    case 'list_places': return '查询登记地点';
    case 'update_task_draft': return '整理任务参数';
    case 'plan_task_preview': return '计算几何路线';
    case 'inspect_terrain_risk': return '检查变化影响';
    case 'get_capabilities': return '检查接入能力';
    case 'resolve_real_place': return '解析地点坐标';
    case 'get_weather_forecast': return '读取时段天气预报';
    case 'get_airspace_zones': return '列出草稿限制区';
    case 'create_task_intake': return '确认/生成任务工单';
    case 'get_intake_overview': return '汇总工单图表数据';
    default: return '工具调用';
  }
}


export interface GeoPlace {
  name: string;
  address: string;
  point: number[];
  source: string;
  capturedAt: string;
}

export interface PlaceSearchResult {
  places: GeoPlace[];
  source: string;
  crs: string;
  unavailable: boolean;
  note: string;
}
