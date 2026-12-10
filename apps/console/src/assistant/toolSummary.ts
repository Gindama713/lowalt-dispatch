import type { ToolTrace } from "./types";

const finite = (value: unknown): value is number =>
  typeof value === "number" && Number.isFinite(value);
export function toolSummary(trace: ToolTrace): string {
  if (trace.status === "running") return "正在读取或计算，请等待工具返回。";
  const r = trace.result;
  if (trace.status === "error")
    return String(r?.reason ?? "调用已停止、超时或失败，没有完整结果。");
  if (!r) return "没有可用的结果记录。";
  if (
    [
      "unavailable",
      "blocked",
      "error",
      "route_mismatch",
      "needs_map_pin",
    ].includes(String(r.status))
  )
    return String(
      r.reason ??
        r.summary ??
        r.note ??
        "缺少可用依据，请核对数据与输入后重试。",
    );
  if (trace.name === "resolve_real_place") {
    if (Array.isArray(r.point) && r.point.length === 2 && r.point.every(finite))
      return `识别地点：${String(r.name ?? "所选地点")}\nWGS84：${r.point.map((n) => n.toFixed(6)).join(", ")}\n请核对是否为预期校区或实际起降点。`;
    if (Array.isArray(r.candidates) && r.candidates.length)
      return `找到 ${r.candidates.length} 个地点候选，需确认具体地点后规划。`;
  }
  if (trace.name === "search_project_docs" && Array.isArray(r.excerpts)) {
    const headings = r.excerpts
      .slice(0, 2)
      .map((e) =>
        e && typeof e === "object" ? String(e.heading ?? e.path ?? "") : "",
      )
      .filter(Boolean);
    return r.excerpts.length
      ? `检索到 ${r.excerpts.length} 条文档依据${headings.length ? `：${headings.join("、")}` : ""}。可在回答下方查看来源章节。`
      : "没有检索到匹配依据，当前问题尚不能由项目文档确认。";
  }
  if (
    trace.name === "explain_route_details" &&
    finite(r.length_m) &&
    finite(r.duration_s) &&
    finite(r.turn_count)
  )
    return `当前路线 ${(r.length_m / 1000).toFixed(2)} km，预计 ${(r.duration_s / 60).toFixed(1)} min，计数转向 ${r.turn_count} 次。\n耗时依据：${String(r.timing_source ?? "未记录")}。`;
  if (trace.name === "get_airspace_zones" && finite(r.enforced_zone_count))
    return `本次快照包含 ${r.enforced_zone_count} 个参与避让区域。\n快照：${String(r.snapshot_id ?? "未绑定")}；此记录不构成官方空域放行。`;
  if (
    trace.name === "create_task_intake" &&
    r.intake &&
    typeof r.intake === "object"
  ) {
    const item = r.intake as Record<string, unknown>;
    const route = item.real_route as Record<string, unknown> | undefined;
    return `工单已保存。${route?.status === "pending" ? "路线正在后台计算，阶段记录会继续更新。" : route?.status === "ok" ? "已保存几何路线，可打开地图查看。" : "路线结果待核实，请查看工单中的缺口。"}`;
  }
  return String(
    r.summary ??
      r.reason ??
      r.note ??
      "工具已返回业务数据；可展开核对调用参数与原始结果。",
  ).slice(0, 450);
}
