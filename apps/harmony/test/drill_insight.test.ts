import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { readRouteInsight } from './.generated/model/assistant_parse.ts';
import type { InsightRequest, RouteInsight, RoutePointFocus } from './.generated/model/assistant_types.ts';
import {
  applyProfile,
  bindInsight,
  canFocusRoutePoint,
  drillReset,
  drillScrub,
  drillSetRate,
  drillSetSpeed,
  drillTick,
  drillToggle,
  elapsedLabel,
  evidenceForFocus,
  FOCUS_CHANGED_NOTICE,
  FOCUS_DISABLED_HINT,
  focusSnapshot,
  initialDrillClock,
  initialSnapshot,
  insightRequestForEnu,
  matchMockInsight,
  rehearsalInstant,
  routeEnuWaypoints,
  sampleDrill,
} from './.generated/model/drill_preview.ts';
import { unwrapPayload } from './.generated/model/json_read.ts';
import type { RouteRecord } from './.generated/model/types.ts';

declare const process: { exit(code: number): never };

function assert(condition: boolean, message: string): void {
  if (!condition) {
    throw new Error(message);
  }
}

function main(): void {
  const root = dirname(fileURLToPath(import.meta.url));
  const insightText = readFileSync(join(root, '../entry/src/main/resources/rawfile/mock/insight_v1.json'), 'utf8');
  const routeText = readFileSync(join(root, '../entry/src/main/resources/rawfile/mock/routes.json'), 'utf8');
  const payload = unwrapPayload(insightText);
  const read = readRouteInsight(payload as ESObject);
  assert(read.playable && read.profile !== null, 'sample insight is playable');
  const profile = read.profile as RouteInsight;
  assert(profile.dispatch_enabled === false && profile.is_simulated === true, 'sample stays simulated and not dispatched');
  assert(profile.frame === 'ENU', 'sample frame is ENU');
  assert(profile.inspection_digest.length === 64, 'sample digest length');
  assert(profile.timing_source.indexOf('演练地速假设') >= 0, 'timing source from the sample');
  assert(profile.limitation.indexOf('规划演练') >= 0 && profile.limitation.indexOf('不是实时遥测') >= 0, 'limitation text');
  assert(profile.building_basis.status === 'unavailable', 'ENU sample does not borrow buildings');
  assert(profile.turns.length === 1 && profile.turns[0].waypoint === 2, 'sample turn');
  assert(profile.waypoint_times.length === 3, 'sample timetable');

  const routes = unwrapPayload(routeText) as { routes: RouteRecord[] }[];
  const route = routes[0].routes[0];
  const points = routeEnuWaypoints(route);
  assert(points.length === 3 && points[1][0] === 1520 && points[2][1] === 2750, 'mock route ENU points');
  const request = insightRequestForEnu(route.route_id, route.task_id, route.planner_entry, points, null);
  assert(request !== null && request.frame === 'ENU' && request.intake_id === null, 'insight request');
  const matched = matchMockInsight(payload as ESObject, request as InsightRequest);
  assert(matched.playable && matched.profile?.inspection_digest === profile.inspection_digest, 'mock matches v1');
  const other = insightRequestForEnu('other', route.task_id, route.planner_entry, points, null);
  const refused = matchMockInsight(payload as ESObject, other as InsightRequest);
  assert(!refused.playable && refused.status === 'route_mismatch', 'mock is not reused for another route');
  const sped = insightRequestForEnu(route.route_id, route.task_id, route.planner_entry, points, 5);
  assert(!matchMockInsight(payload as ESObject, sped as InsightRequest).playable, 'mock does not recompute speed');
  assert(bindInsight(read, other as InsightRequest).profile === null, 'bind refuses a different route id');

  const broken = JSON.parse(insightText) as { payload: { turn_count: number } };
  broken.payload.turn_count = 9;
  let countRejected = false;
  try {
    readRouteInsight(broken.payload as ESObject);
  } catch (_err) {
    countRejected = true;
  }
  assert(countRejected, 'turn count mismatch is rejected');

  let clock = initialDrillClock();
  assert(clock.rate === 10 && !clock.playing, 'default rehearsal rate');
  clock = drillToggle(clock, profile.duration_s);
  assert(clock.playing && clock.seconds === 0, 'play starts at zero');
  clock = drillTick(clock, 0.1, profile.duration_s);
  assert(Math.abs(clock.seconds - 1) < 1e-9 && clock.playing, 'tick applies playback rate');
  clock = drillTick(clock, 5, profile.duration_s);
  assert(Math.abs(clock.seconds - 6) < 1e-9, 'wall delta is capped at 0.5s');
  clock = drillScrub(clock, profile.waypoint_times[1].elapsed_s, profile.duration_s);
  assert(!clock.playing && clock.seconds === profile.waypoint_times[1].elapsed_s, 'scrub pauses');
  clock = drillSetRate(clock, 7);
  assert(clock.rate === 10, 'unknown rate is ignored');
  clock = drillSetRate(clock, 30);
  assert(clock.rate === 30, 'known rate is kept');
  const ended = drillTick({ seconds: profile.duration_s - 0.1, playing: true, rate: 1, speed: null }, 0.2, profile.duration_s);
  assert(!ended.playing && ended.seconds === profile.duration_s, 'playback stops at the end');
  const restarted = drillToggle(ended, profile.duration_s);
  assert(restarted.playing && restarted.seconds === 0, 'play from the end resets');
  assert(drillReset(restarted).seconds === 0 && !drillReset(restarted).playing, 'reset');
  assert(drillSetSpeed(clock, 0.1).speed === null, 'speed below the protocol range is ignored');
  assert(drillSetSpeed(clock, 5).speed === 5 && !drillSetSpeed(clock, 5).playing, 'speed override pauses');

  const midway = sampleDrill(profile, profile.duration_s / 2);
  assert(Math.abs(midway.distance_m - profile.length_m / 2) < 1e-6, 'time knots interpolate distance');
  assert(midway.point !== null && Math.abs(midway.fraction - 0.5) < 1e-6, 'fraction follows distance');
  assert(rehearsalInstant(null, 3) === null, 'no departure stays relative');
  assert(rehearsalInstant('2026-12-06T00:00:00Z', 7) === '2026-12-06T00:00:07.000Z', 'rehearsal instant');
  assert(elapsedLabel(65) === '01:05', 'elapsed label');

  const target: RoutePointFocus = {
    route_id: profile.route_id,
    inspection_digest: profile.inspection_digest,
    waypoint: 2,
  };
  assert(canFocusRoutePoint(target, profile, profile.route_id, false), 'matching digest can focus');
  assert(!canFocusRoutePoint(target, profile, profile.route_id, true), 'live telemetry cannot focus a rehearsal point');
  assert(!canFocusRoutePoint({ ...target, inspection_digest: 'b'.repeat(64) }, profile, profile.route_id, false),
    'digest mismatch disables focus');
  assert(!canFocusRoutePoint({ ...target, route_id: 'other' }, profile, profile.route_id, false),
    'route mismatch disables focus');
  assert(!canFocusRoutePoint({ ...target, waypoint: 9 }, profile, profile.route_id, false),
    'waypoint outside the timetable disables focus');
  assert(FOCUS_DISABLED_HINT.indexOf('工单路线') >= 0, 'disabled hint');

  const evidence = evidenceForFocus(profile, target, profile.route_id);
  assert(evidence !== null && evidence.drawOnEnu, 'ENU evidence can be drawn');
  assert(evidence !== null && evidence.shortcut !== null && evidence.shortcut.length === 2, 'shortcut is the direct segment');
  assert(evidence !== null && evidence.path.length === 3, 'original polyline keeps the turn');
  assert(evidence !== null && evidence.shortcut !== null && evidence.shortcut[0][0] === points[0][0] &&
    evidence.shortcut[1][0] === points[2][0], 'shortcut joins the waypoints around the turn');
  assert(evidence !== null && evidence.reason.indexOf(profile.turns[0].reason) === 0, 'turn reason is shown');
  assert(evidence !== null && evidence.basis === profile.building_basis.reason, 'building basis text is shown');
  const geographic = evidenceForFocus({ ...profile, frame: 'WGS84' }, target, profile.route_id);
  assert(geographic !== null && !geographic.drawOnEnu, 'WGS84 evidence is not drawn on the ENU canvas');

  let snapshot = applyProfile(initialSnapshot(), profile.route_id, route.task_id, read);
  assert(snapshot.profile !== null && snapshot.clock.seconds === 0 && snapshot.evidence === null, 'loading resets playback');
  snapshot = { ...snapshot, clock: { ...snapshot.clock, seconds: 12, playing: true } };
  const focused = focusSnapshot(snapshot, target);
  assert(focused.ok && !focused.snapshot.clock.playing, 'locate pauses');
  assert(focused.snapshot.clock.seconds === profile.waypoint_times[1].elapsed_s, 'locate seeks the waypoint');
  assert(focused.snapshot.evidence?.waypoint === 2, 'locate keeps the sketch');
  const kept = applyProfile(focused.snapshot, profile.route_id, route.task_id, read);
  assert(kept.clock.seconds === focused.snapshot.clock.seconds && kept.evidence !== null, 'same digest keeps the seek');
  const cleared = applyProfile(focused.snapshot, 'other', route.task_id, refused);
  assert(cleared.profile === null && cleared.evidence === null && cleared.clock.seconds === 0, 'mismatch clears the seek');
  const stale = focusSnapshot(cleared, target);
  assert(!stale.ok && stale.notice === FOCUS_CHANGED_NOTICE, 'stale focus explains the mismatch');
  assert(insightRequestForEnu('v1', null, 'src', [[0, 0]], null) === null, 'one waypoint is not a route');

  console.log('drill insight tests passed');
}

try {
  main();
} catch (err) {
  console.error(err);
  process.exit(1);
}
