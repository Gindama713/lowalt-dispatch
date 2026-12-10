import type { RoutingResult } from "./RealRouting";
import type { NavRoute } from "./navigation/engine";
import { routeMetrics } from "./navigation/engine";

export type RouteTiming = {
  route_id: string;
  duration_s: number;
  turn_count: number;
  timing_source: string;
};
export function routeGaps(result: RoutingResult) {
  const gaps = new Map<string, { title: string; impact: string }>();
  for (const step of result.planning_progress ?? []) {
    if (["error", "unavailable"].includes(step.status))
      gaps.set(step.key, {
        title:
          (
            {
              weather: "沿线环境数据不完整",
              search: "几何寻路未完成",
              check: "航段校验未通过",
            } as Record<string, string>
          )[step.key] ?? "规划阶段存在缺口",
        impact: step.detail,
      });
  }
  if (result.weather?.status !== "ok")
    gaps.set("weather", {
      title: "沿线天气未完整获取",
      impact:
        (result.weather?.warnings?.slice(0, 2).join("；") ||
          "沿线天气未完整获取") +
        "；无法确认所有航段的风向条件，不能把缺失值当作零风。",
    });
  if (result.weather?.energy?.status !== "ok")
    gaps.set("energy", {
      title: "能耗与备降余量待核实",
      impact:
        result.weather?.energy?.reason ??
        "缺少完整天气或已标定机型依据，实际能耗与备降余量未判定。",
    });
  gaps.set("official", {
    title: "官方空域待人工核对",
    impact: "当前已知区域检查不能替代 UOM / NOTAM 及飞行许可核验。",
  });
  if (result.airspace_check?.passed_known_snapshot === false)
    gaps.set("airspace", {
      title: "路线存在已知区域冲突",
      impact: result.airspace_check.verdict_label,
    });
  if (result.airspace_check?.passed_known_snapshot == null)
    gaps.set("airspace", {
      title: "已知空域检查未判定",
      impact:
        result.airspace_check?.verdict_label ??
        "未绑定完整的空域检查结论，请查看约束快照。",
    });
  return [...gaps].map(([key, value]) => ({ key, ...value }));
}
export function RouteOutcome({
  result,
  route,
  timing,
  stale = false,
}: {
  result: RoutingResult;
  route: NavRoute;
  timing?: RouteTiming | null;
  stale?: boolean;
}) {
  const profile = timing?.route_id === route.id ? timing : null;
  const gaps = routeGaps(result);
  if (stale)
    gaps.unshift({
      key: "version",
      title: "当前约束版本已变化",
      impact:
        "当前路线尚未绑定最新约束，请重新规划；旧结论不能借作新版本放行依据。",
    });
  const length = routeMetrics(route).length;
  return (
    <section className="route-outcome" aria-label="当前路线结果">
      <header>
        <div>
          <span className="agent-kicker">ROUTE / OUTCOME</span>
          <strong>{stale ? "当前路线需要复核" : "几何路线已生成"}</strong>
        </div>
        <span className="route-outcome-tag">未下发</span>
      </header>
      <dl className="route-outcome-metrics">
        <div>
          <dt>航线长度</dt>
          <dd data-testid="outcome-distance">
            {(length / 1000).toFixed(2)}
            <small>km</small>
          </dd>
        </div>
        <div>
          <dt>预计航时</dt>
          <dd data-testid="outcome-duration">
            {profile ? (profile.duration_s / 60).toFixed(1) : "—"}
            <small>min</small>
          </dd>
        </div>
        <div>
          <dt>计数转向</dt>
          <dd data-testid="outcome-turns">
            {profile?.turn_count ?? "—"}
            <small>次</small>
          </dd>
        </div>
      </dl>
      <p className="route-outcome-basis">
        {profile
          ? profile.timing_source
          : "耗时与转向依据尚未加载，未借用其他路线的数值。"}
      </p>
      <p
        className="route-outcome-verdict"
        data-verdict={
          result.airspace_check?.passed_known_snapshot === true
            ? "passed"
            : result.airspace_check?.passed_known_snapshot === false
              ? "conflict"
              : "unknown"
        }
      >
        {result.airspace_check?.verdict_label ?? "空域检查未判定"}
      </p>
      <details className="route-gap-list">
        <summary>
          待核实 {gaps.length} 项 · {gaps[0]?.title}
        </summary>
        <ul>
          {gaps.map((gap) => (
            <li key={gap.key}>
              <strong>{gap.title}</strong>
              <p>{gap.impact}</p>
            </li>
          ))}
        </ul>
      </details>
    </section>
  );
}
