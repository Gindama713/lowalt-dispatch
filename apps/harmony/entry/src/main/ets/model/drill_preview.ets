import type { JsonValue } from './json_types';
import { readRouteInsight } from './assistant_parse';
import type {
  InsightRead,
  InsightRequest,
  PreviewRoute,
  RouteInsight,
  RoutePointFocus,
  RouteTurn,
  WaypointTime
} from './assistant_types';
import type { Position, RouteRecord } from './types';

export const FOCUS_DISABLED_HINT = '请加载与本条证据一致的工单路线；旧版本不能跳转';
export const FOCUS_CHANGED_NOTICE = '当前路线或证据版本已变化，请重新解读航线。';

export interface DrillClock {
  seconds: number;
  playing: boolean;
  rate: number;
  speed: number | null;
}

export interface DrillSample {
  distance_m: number;
  fraction: number;
  index: number;
  point: number[] | null;
  at: string | null;
}

export interface RouteEvidenceSketch {
  waypoint: number;
  point: number[];
  path: number[][];
  shortcut: number[][] | null;
  reason: string;
  basis: string;
  frame: string;
  drawOnEnu: boolean;
}

export interface DrillSnapshot {
  routeId: string;
  taskId: string;
  profile: RouteInsight | null;
  clock: DrillClock;
  evidence: RouteEvidenceSketch | null;
  message: string;
}

export interface FocusResult {
  ok: boolean;
  notice: string;
  snapshot: DrillSnapshot;
}

const RATES: number[] = [1, 10, 30, 60];

export function initialDrillClock(): DrillClock {
  return { seconds: 0, playing: false, rate: 10, speed: null };
}

export function initialSnapshot(): DrillSnapshot {
  return {
    routeId: '',
    taskId: '',
    profile: null,
    clock: initialDrillClock(),
    evidence: null,
    message: ''
  };
}

export function elapsedLabel(seconds: number): string {
  const safe = seconds < 0 ? 0 : seconds;
  const minutes = Math.floor(safe / 60);
  const remain = Math.floor(safe % 60);
  const minuteText = minutes < 10 ? '0' + String(minutes) : String(minutes);
  const secondText = remain < 10 ? '0' + String(remain) : String(remain);
  return minuteText + ':' + secondText;
}

export function rehearsalInstant(departure: string | null, seconds: number): string | null {
  if (departure === null || departure.length === 0) {
    return null;
  }
  const parsed = Date.parse(departure);
  if (!Number.isFinite(parsed)) {
    return null;
  }
  return new Date(parsed + seconds * 1000).toISOString();
}

export function rehearsalClock(at: string | null): string {
  if (at === null || at.length === 0) {
    return '待定起飞时刻';
  }
  const parsed = Date.parse(at);
  if (!Number.isFinite(parsed)) {
    return '待定起飞时刻';
  }
  return new Date(parsed).toLocaleTimeString('zh-CN', { timeZone: 'Asia/Shanghai', hour12: false });
}

function clamp(value: number, duration: number): number {
  if (!Number.isFinite(value) || value < 0) {
    return 0;
  }
  if (value > duration) {
    return duration;
  }
  return value;
}

export function drillToggle(clock: DrillClock, duration: number): DrillClock {
  let seconds = clock.seconds;
  if (seconds >= duration) {
    seconds = 0;
  }
  return { seconds: seconds, playing: !clock.playing, rate: clock.rate, speed: clock.speed };
}

export function drillReset(clock: DrillClock): DrillClock {
  return { seconds: 0, playing: false, rate: clock.rate, speed: clock.speed };
}

export function drillPause(clock: DrillClock): DrillClock {
  return { seconds: clock.seconds, playing: false, rate: clock.rate, speed: clock.speed };
}

export function drillScrub(clock: DrillClock, seconds: number, duration: number): DrillClock {
  return { seconds: clamp(seconds, duration), playing: false, rate: clock.rate, speed: clock.speed };
}

export function drillSeek(clock: DrillClock, seconds: number, duration: number): DrillClock {
  return drillScrub(clock, seconds, duration);
}

export function drillSetRate(clock: DrillClock, rate: number): DrillClock {
  let next = clock.rate;
  for (let i = 0; i < RATES.length; i++) {
    if (RATES[i] === rate) {
      next = rate;
    }
  }
  return { seconds: clock.seconds, playing: clock.playing, rate: next, speed: clock.speed };
}

export function drillSetSpeed(clock: DrillClock, speed: number | null): DrillClock {
  if (speed !== null && !(speed >= 0.5 && speed <= 100)) {
    return clock;
  }
  return { seconds: clock.seconds, playing: false, rate: clock.rate, speed: speed };
}

/** 墙钟增量先封顶 0.5 秒，再乘回放倍速。到终点后暂停。 */
export function drillTick(clock: DrillClock, wallSeconds: number, duration: number): DrillClock {
  if (!clock.playing || duration <= 0) {
    return clock;
  }
  let wall = wallSeconds;
  if (!Number.isFinite(wall) || wall < 0) {
    wall = 0;
  }
  if (wall > 0.5) {
    wall = 0.5;
  }
  const seconds = clamp(clock.seconds + wall * clock.rate, duration);
  return {
    seconds: seconds,
    playing: seconds < duration,
    rate: clock.rate,
    speed: clock.speed
  };
}

export function sampleDrill(profile: RouteInsight, seconds: number): DrillSample {
  const knots = profile.time_knots;
  let knotIndex = 0;
  let found = false;
  for (let i = 0; i < knots.length - 1; i++) {
    if (knots[i + 1].elapsed_s >= seconds) {
      knotIndex = i;
      found = true;
      break;
    }
  }
  if (!found) {
    knotIndex = 0;
  }
  const left = knots[knotIndex];
  const right = knots[Math.min(knotIndex + 1, knots.length - 1)];
  let along = 0;
  if (left !== undefined && right !== undefined) {
    const span = Math.max(1e-9, right.elapsed_s - left.elapsed_s);
    let fraction = (seconds - left.elapsed_s) / span;
    if (fraction < 0) {
      fraction = 0;
    }
    if (fraction > 1) {
      fraction = 1;
    }
    along = left.distance_m + (right.distance_m - left.distance_m) * fraction;
  }
  const fraction = profile.length_m > 0 ? along / profile.length_m : 0;
  const times = profile.waypoint_times;
  let segment = 0;
  let segmentFound = false;
  for (let i = 0; i < times.length - 1; i++) {
    if (times[i + 1].distance_m >= along) {
      segment = i;
      segmentFound = true;
      break;
    }
  }
  if (!segmentFound) {
    segment = 0;
  }
  if (times.length >= 2) {
    segment = Math.min(times.length - 2, Math.max(0, segment));
  }
  return {
    distance_m: along,
    fraction: fraction,
    index: segment,
    point: pointAlong(times, along),
    at: rehearsalInstant(profile.departure_at, seconds)
  };
}

function pointAlong(times: WaypointTime[], distance: number): number[] | null {
  if (times.length === 0) {
    return null;
  }
  if (times.length === 1) {
    return [times[0].point[0], times[0].point[1]];
  }
  let index = 0;
  for (let i = 0; i < times.length - 1; i++) {
    if (times[i + 1].distance_m >= distance) {
      index = i;
      break;
    }
    index = i;
  }
  index = Math.min(times.length - 2, Math.max(0, index));
  const start = times[index];
  const end = times[index + 1];
  const span = Math.max(1e-9, end.distance_m - start.distance_m);
  let fraction = (distance - start.distance_m) / span;
  if (fraction < 0) {
    fraction = 0;
  }
  if (fraction > 1) {
    fraction = 1;
  }
  return [
    start.point[0] + (end.point[0] - start.point[0]) * fraction,
    start.point[1] + (end.point[1] - start.point[1]) * fraction
  ];
}

export function canFocusRoutePoint(
  target: RoutePointFocus,
  profile: RouteInsight | null,
  routeId: string,
  liveTelemetry: boolean
): boolean {
  if (liveTelemetry || profile === null || profile.status !== 'ok') {
    return false;
  }
  if (routeId !== profile.route_id || target.route_id !== profile.route_id) {
    return false;
  }
  if (target.inspection_digest !== profile.inspection_digest) {
    return false;
  }
  if (!Number.isInteger(target.waypoint) || target.waypoint < 1 || target.waypoint > profile.waypoint_times.length) {
    return false;
  }
  return true;
}

function findTurn(profile: RouteInsight, waypoint: number): RouteTurn | null {
  for (let i = 0; i < profile.turns.length; i++) {
    if (profile.turns[i].waypoint === waypoint) {
      return profile.turns[i];
    }
  }
  return null;
}

export function evidenceForFocus(
  profile: RouteInsight,
  target: RoutePointFocus,
  routeId: string
): RouteEvidenceSketch | null {
  if (!canFocusRoutePoint(target, profile, routeId, false)) {
    return null;
  }
  const index = target.waypoint - 1;
  const timed = profile.waypoint_times[index];
  const turn = findTurn(profile, target.waypoint);
  const before = turn === null ? Math.max(0, index - 1) : turn.before_waypoint - 1;
  const after = turn === null ? Math.min(profile.waypoint_times.length - 1, index + 1) : turn.after_waypoint - 1;
  if (before < 0 || after >= profile.waypoint_times.length || before > after) {
    return null;
  }
  const path: number[][] = [];
  for (let i = before; i <= after; i++) {
    path.push([profile.waypoint_times[i].point[0], profile.waypoint_times[i].point[1]]);
  }
  let shortcut: number[][] | null = null;
  if (turn !== null) {
    shortcut = [
      [profile.waypoint_times[before].point[0], profile.waypoint_times[before].point[1]],
      [profile.waypoint_times[after].point[0], profile.waypoint_times[after].point[1]]
    ];
  }
  const basis = profile.building_basis.status === 'ok'
    ? '建筑快照 ' + profile.building_basis.scene_id + ' · ' + profile.building_basis.fetched_at
    : profile.building_basis.reason;
  const reason = turn === null ? '航点时序定位；此点没有单独的转向依据。' : turn.reason;
  return {
    waypoint: timed.waypoint,
    point: [timed.point[0], timed.point[1]],
    path: path,
    shortcut: shortcut,
    reason: reason,
    basis: basis,
    frame: profile.frame,
    drawOnEnu: profile.frame === 'ENU'
  };
}

export function applyProfile(snapshot: DrillSnapshot, routeId: string, taskId: string, read: InsightRead): DrillSnapshot {
  const profile = read.playable && read.profile !== null ? read.profile : null;
  const same = profile !== null && snapshot.profile !== null && snapshot.routeId === routeId &&
    profile.route_id === snapshot.profile.route_id &&
    profile.inspection_digest === snapshot.profile.inspection_digest;
  if (same) {
    return {
      routeId: routeId,
      taskId: taskId,
      profile: profile,
      clock: snapshot.clock,
      evidence: snapshot.evidence,
      message: read.reason
    };
  }
  return {
    routeId: routeId,
    taskId: taskId,
    profile: profile,
    clock: {
      seconds: 0,
      playing: false,
      rate: snapshot.clock.rate,
      speed: snapshot.clock.speed
    },
    evidence: null,
    message: read.playable ? '' : read.reason
  };
}

export function focusSnapshot(snapshot: DrillSnapshot, target: RoutePointFocus): FocusResult {
  const profile = snapshot.profile;
  if (profile === null || !canFocusRoutePoint(target, profile, snapshot.routeId, false)) {
    return { ok: false, notice: FOCUS_CHANGED_NOTICE, snapshot: snapshot };
  }
  const evidence = evidenceForFocus(profile, target, snapshot.routeId);
  if (evidence === null) {
    return { ok: false, notice: FOCUS_CHANGED_NOTICE, snapshot: snapshot };
  }
  const timed = profile.waypoint_times[target.waypoint - 1];
  return {
    ok: true,
    notice: '',
    snapshot: {
      routeId: snapshot.routeId,
      taskId: snapshot.taskId,
      profile: profile,
      clock: drillSeek(snapshot.clock, timed.elapsed_s, profile.duration_s),
      evidence: evidence,
      message: snapshot.message
    }
  };
}

function samePoints(left: number[][], right: number[][]): boolean {
  if (left.length !== right.length) {
    return false;
  }
  for (let i = 0; i < left.length; i++) {
    if (left[i].length < 2 || right[i].length < 2 || left[i][0] !== right[i][0] || left[i][1] !== right[i][1]) {
      return false;
    }
  }
  return true;
}

function pointsOf(profile: RouteInsight): number[][] {
  const points: number[][] = [];
  for (let i = 0; i < profile.waypoint_times.length; i++) {
    points.push(profile.waypoint_times[i].point);
  }
  return points;
}

/** 返回体必须与本次请求的路线、坐标系和航点一致，否则不播放。 */
export function bindInsight(read: InsightRead, request: InsightRequest): InsightRead {
  if (!read.playable || read.profile === null) {
    return read;
  }
  const profile = read.profile;
  if (profile.frame !== request.frame || profile.route_id !== request.route_id || !samePoints(request.waypoints, pointsOf(profile))) {
    return {
      playable: false,
      status: 'route_mismatch',
      reason: '返回的航线与当前工单不一致，未套用时序。',
      profile: null
    };
  }
  return read;
}

export function matchMockInsight(raw: JsonValue, request: InsightRequest): InsightRead {
  if (request.preview_speed_mps !== null) {
    return {
      playable: false,
      status: 'unavailable',
      reason: '示例样例没有演练地速覆盖，手机端不重算时刻。',
      profile: null
    };
  }
  const read = readRouteInsight(raw);
  const bound = bindInsight(read, request);
  if (!bound.playable && read.playable) {
    return {
      playable: false,
      status: 'route_mismatch',
      reason: 'Mock 只收录与示例航线一致的规划演练样例，未把样例时间套到其他航线。',
      profile: null
    };
  }
  return bound;
}

export function routeEnuWaypoints(route: RouteRecord): number[][] {
  const points: number[][] = [];
  for (let i = 0; i < route.waypoints.length; i++) {
    const point: Position = route.waypoints[i];
    if (point.frame !== 'enu_m' || point.x_m === null || point.y_m === null) {
      return [];
    }
    points.push([point.x_m, point.y_m]);
  }
  return points;
}

export function insightRequestForEnu(
  routeId: string,
  taskId: string | null,
  source: string,
  waypoints: number[][],
  speed: number | null
): InsightRequest | null {
  if (routeId.length === 0 || routeId.length > 160 || source.length === 0 || source.length > 240) {
    return null;
  }
  if (waypoints.length < 2 || waypoints.length > 1000) {
    return null;
  }
  if (speed !== null && !(speed >= 0.5 && speed <= 100)) {
    return null;
  }
  const copied: number[][] = [];
  for (let i = 0; i < waypoints.length; i++) {
    const point = waypoints[i];
    if (point.length !== 2 || !Number.isFinite(point[0]) || !Number.isFinite(point[1])) {
      return null;
    }
    if (Math.abs(point[0]) > 100000 || Math.abs(point[1]) > 100000) {
      return null;
    }
    copied.push([point[0], point[1]]);
  }
  return {
    route_id: routeId,
    task_id: taskId,
    frame: 'ENU',
    source: source,
    waypoints: copied,
    intake_id: null,
    scheduled_for: null,
    preview_speed_mps: speed
  };
}

export function previewInsightRequest(route: PreviewRoute, speed: number | null): InsightRequest | null {
  const source = route.source.length > 0 ? route.source : 'geometry_only';
  return insightRequestForEnu(route.route_id, null, source, route.waypoints, speed);
}
