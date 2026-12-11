import type { InsightRead, RoutePointFocus } from '../model/assistant_types';
import {
  applyProfile,
  canFocusRoutePoint,
  DrillClock,
  DrillSnapshot,
  focusSnapshot,
  initialSnapshot,
  RouteEvidenceSketch
} from '../model/drill_preview';

/** 地图页和助手页共用的规划演练进度。不写入遥测。 */
export class DrillSession {
  private static snapshot: DrillSnapshot = initialSnapshot();
  private static notice: string = '';

  static current(): DrillSnapshot {
    return DrillSession.snapshot;
  }

  static getClock(): DrillClock {
    return DrillSession.snapshot.clock;
  }

  static getEvidence(): RouteEvidenceSketch | null {
    return DrillSession.snapshot.evidence;
  }

  static getTaskId(): string {
    return DrillSession.snapshot.taskId;
  }

  static getRouteId(): string {
    return DrillSession.snapshot.routeId;
  }

  static consumeNotice(): string {
    const value = DrillSession.notice;
    DrillSession.notice = '';
    return value;
  }

  static apply(snapshot: DrillSnapshot): void {
    DrillSession.snapshot = snapshot;
  }

  static setClock(clock: DrillClock): void {
    const current = DrillSession.snapshot;
    DrillSession.snapshot = {
      routeId: current.routeId,
      taskId: current.taskId,
      profile: current.profile,
      clock: clock,
      evidence: current.evidence,
      message: current.message
    };
  }

  static replace(routeId: string, taskId: string, read: InsightRead): void {
    DrillSession.snapshot = applyProfile(DrillSession.snapshot, routeId, taskId, read);
  }

  static canFocus(target: RoutePointFocus): boolean {
    return canFocusRoutePoint(target, DrillSession.snapshot.profile, DrillSession.snapshot.routeId, false);
  }

  static focusWaypoint(target: RoutePointFocus): boolean {
    const result = focusSnapshot(DrillSession.snapshot, target);
    DrillSession.snapshot = result.snapshot;
    DrillSession.notice = result.notice;
    return result.ok;
  }
}
