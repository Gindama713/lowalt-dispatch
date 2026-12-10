import { useEffect, useState } from "react";
import {
  Check,
  LoaderCircle,
  TriangleAlert,
  Route,
  ScanLine,
  Building2,
  ShieldCheck,
  Wind,
  Radio,
} from "lucide-react";
import "./planning-progress.css";

export type PlanningStep = {
  key: string;
  status: "running" | "completed" | "error" | "unavailable";
  detail: string;
  snapshot_id?: string;
  enforced_zone_ids?: string[];
  scene_id?: string | null;
};
const labels: Record<string, string> = {
  queue: "等待计算",
  airspace: "绑定空域约束",
  buildings: "加载建筑场景",
  search: "搜索避障航线",
  check: "复核实际航段",
  weather: "评估沿线环境",
  result: "发布规划结果",
};
export function readPlanningSteps(value: unknown): PlanningStep[] {
  if (!Array.isArray(value) || value.length > 12) return [];
  return value.filter(
    (p): p is PlanningStep =>
      p &&
      typeof p === "object" &&
      typeof p.key === "string" &&
      Object.hasOwn(labels, p.key) &&
      ["running", "completed", "error", "unavailable"].includes(p.status) &&
      typeof p.detail === "string" &&
      p.detail.length <= 1000 &&
      (p.snapshot_id === undefined ||
        (typeof p.snapshot_id === "string" && p.snapshot_id.length <= 160)) &&
      (p.enforced_zone_ids === undefined ||
        (Array.isArray(p.enforced_zone_ids) &&
          p.enforced_zone_ids.length <= 100 &&
          p.enforced_zone_ids.every(
            (id: unknown) => typeof id === "string" && id.length <= 160,
          ))) &&
      (p.scene_id == null ||
        (typeof p.scene_id === "string" && /^[a-f0-9]{16}$/.test(p.scene_id))),
  );
}
export function PlanningProgress({
  steps,
  note,
  onPhase,
  selectedPhase,
}: {
  steps: PlanningStep[];
  note?: string;
  onPhase?: (key: string) => void;
  selectedPhase?: string | null;
}) {
  if (!steps.length && !note) return null;
  const current =
    steps.find((step) => step.status === "running") ?? steps.at(-1);
  const phases = [
    "airspace",
    "buildings",
    "search",
    "check",
    "weather",
    "result",
  ];
  const CurrentIcon =
    {
      airspace: ScanLine,
      buildings: Building2,
      search: Route,
      check: ShieldCheck,
      weather: Wind,
      result: Route,
      queue: Radio,
    }[current?.key ?? "queue"] ?? Route;
  const completed = phases.filter(
    (key) => steps.find((step) => step.key === key)?.status === "completed",
  ).length;
  const gaps = phases.filter((key) =>
    ["error", "unavailable"].includes(
      steps.find((step) => step.key === key)?.status ?? "",
    ),
  ).length;
  const stateLabel =
    current?.status === "running"
      ? "正在计算"
      : current?.key === "result" && current.status === "completed"
        ? "结果已返回"
        : current?.status === "error"
          ? "计算受阻"
          : "阶段记录";
  return (
    <section
      className="planning-process"
      aria-label="航线规划过程"
      data-current-state={current?.status ?? "waiting"}
    >
      <header>
        <div>
          <span className="agent-kicker">ROUTE / INTELLIGENCE</span>
          <strong>航线规划过程</strong>
        </div>
        <small>
          <i />
          {stateLabel}
        </small>
      </header>
      {current && (
        <div className="planning-current" role="status">
          <div className="process-result-copy">
            <span className="process-caption">
              {current.key === "result" ? "COMPUTATION RESULT" : "ACTIVE STAGE"}
            </span>
            <strong>
              {current.key === "result" && current.status === "completed"
                ? "几何航线已生成"
                : labels[current.key]}
            </strong>
            <p title={current.detail}>{current.detail}</p>
          </div>
          <div
            className="process-instrument"
            role="img"
            aria-label={`${completed} 个阶段已完成，${gaps} 项数据或计算缺口`}
          >
            <svg viewBox="0 0 96 96" aria-hidden="true">
              <circle className="instrument-guide" cx="48" cy="48" r="44" />
              {phases.map((key, index) => (
                <circle
                  key={key}
                  cx="48"
                  cy="48"
                  r="36"
                  pathLength="360"
                  strokeDasharray="49 311"
                  transform={`rotate(${index * 60 - 84} 48 48)`}
                  data-segment-state={
                    steps.find((step) => step.key === key)?.status ?? "waiting"
                  }
                />
              ))}
              <circle className="instrument-inner" cx="48" cy="48" r="27" />
            </svg>
            <CurrentIcon size={25} strokeWidth={1.3} />
          </div>
        </div>
      )}
      <div className="process-outcomes">
        <div>
          <strong>
            {String(completed).padStart(2, "0")}
            <small> / 06</small>
          </strong>
          <span>阶段已完成</span>
        </div>
        <div data-has-gaps={gaps > 0}>
          <strong>{String(gaps).padStart(2, "0")}</strong>
          <span>待处理缺口</span>
        </div>
        <div>
          <strong className="process-mode">PLAN</strong>
          <span>仅规划 · 未下发</span>
        </div>
      </div>
      <div className="process-rail" aria-label="规划阶段概览">
        {phases.map((key, index) => {
          const phase = steps.find((s) => s.key === key);
          const content = (
            <>
              <span>
                {phase?.status === "completed" ? (
                  <Check size={12} />
                ) : phase?.status === "running" ? (
                  <LoaderCircle size={12} className="process-spinning" />
                ) : (
                  String(index + 1).padStart(2, "0")
                )}
              </span>
              <small>
                {["空域", "场景", "寻路", "校验", "环境", "结果"][index]}
              </small>
            </>
          );
          return onPhase ? (
            <button
              key={key}
              type="button"
              disabled={!phase}
              onClick={() => onPhase(key)}
              aria-pressed={selectedPhase === key}
              aria-label={`地图查看${labels[key]}`}
              data-phase-state={phase?.status ?? "waiting"}
              title={phase?.detail ?? "尚未执行"}
            >
              {content}
            </button>
          ) : (
            <div
              key={key}
              data-phase-state={phase?.status ?? "waiting"}
              title={phase?.detail ?? "尚未执行"}
            >
              {content}
            </div>
          );
        })}
      </div>
      <details>
        <summary>查看阶段记录（{steps.length}）</summary>
        <ol>
          {steps.map((step) => (
            <li key={step.key} data-state={step.status}>
              {step.status === "running" ? (
                <LoaderCircle className="process-spinning" size={15} />
              ) : step.status === "completed" ? (
                <Check size={15} />
              ) : (
                <TriangleAlert size={15} />
              )}
              <div>
                <strong>{labels[step.key]}</strong>
                <span>
                  {
                    {
                      running: "进行中",
                      completed: "已完成",
                      error: "未通过",
                      unavailable: "数据不完整",
                    }[step.status]
                  }
                </span>
                <p>{step.detail}</p>
              </div>
            </li>
          ))}
        </ol>
      </details>
      {note && <p role="status">{note}</p>}
    </section>
  );
}
export function IntakePlanningProgress({ id }: { id: string }) {
  const [steps, setSteps] = useState<PlanningStep[]>([]);
  const [note, setNote] = useState("读取工单规划状态…");
  useEffect(() => {
    const abort = new AbortController();
    let timer: ReturnType<typeof setTimeout>;
    const started = Date.now();
    setSteps([]);
    setNote("读取工单规划状态…");
    async function load() {
      try {
        const response = await fetch(
          `/api/assistant/intakes/${encodeURIComponent(id)}`,
          { signal: abort.signal },
        );
        if (!response.ok) throw new Error();
        const item = await response.json();
        if (abort.signal.aborted) return;
        const current = readPlanningSteps(
          item.planning_progress ??
            item.real_route?.planning_result?.planning_progress,
        );
        setSteps(current);
        const pending = item.real_route?.status === "pending";
        setNote(
          pending
            ? "后台计算中，完成后可打开地图查看实际航线。"
            : current.length
              ? "结果已保存；点击打开工单地图查看路线。"
              : "此工单未保存阶段记录；可重新计算查看过程。",
        );
        if (pending && Date.now() - started < 180_000)
          timer = setTimeout(load, 1500);
        else if (pending)
          setNote("停止自动刷新；后台结果尚未确认，可打开工单地图或稍后重试。");
      } catch {
        if (!abort.signal.aborted)
          setNote("规划状态读取失败，请打开工单地图刷新；未将断线显示为完成。");
      }
    }
    void load();
    return () => {
      abort.abort();
      clearTimeout(timer);
    };
  }, [id]);
  return <PlanningProgress steps={steps} note={note} />;
}

export async function readPlanningResponse(
  response: Response,
  onProgress: (steps: PlanningStep[]) => void,
) {
  if (!response.headers.get("content-type")?.includes("application/x-ndjson"))
    return response.json();
  if (!response.body) throw new Error("规划连接没有响应内容");
  const reader = response.body.getReader(),
    decoder = new TextDecoder();
  let buffer = "",
    size = 0,
    result: unknown;
  function consume(line: string) {
    if (!line.trim()) return;
    const packet = JSON.parse(line);
    if (packet.type === "progress") onProgress(readPlanningSteps(packet.steps));
    if (packet.type === "error")
      throw new Error(
        typeof packet.message === "string" ? packet.message : "规划失败",
      );
    if (packet.type === "result") result = packet.result;
  }
  try {
    while (true) {
      const { value, done } = await reader.read();
      if (done) break;
      size += value.byteLength;
      if (size > 4_000_000) throw new Error("规划响应过大");
      buffer += decoder.decode(value, { stream: true });
      let newline: number;
      while ((newline = buffer.indexOf("\n")) >= 0) {
        consume(buffer.slice(0, newline));
        buffer = buffer.slice(newline + 1);
      }
    }
    consume(buffer + decoder.decode());
    if (!result || typeof result !== "object")
      throw new Error("规划连接提前结束，尚未收到结果");
    return result;
  } finally {
    await reader.cancel().catch(() => {});
    reader.releaseLock();
  }
}
