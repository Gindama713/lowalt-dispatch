import { useEffect, useMemo, useState } from "react";
import { LocateFixed, Pause, Play, RotateCcw } from "lucide-react";
import { api } from "./portal/api";
import { guide, sampleAlong, type NavRoute } from "./navigation/engine";
import type { LngLat } from "./geo";
import type { Feature } from "geojson";
import "./flight-timeline.css";

type TimedPoint = {
  waypoint: number;
  point: LngLat;
  distance_m: number;
  elapsed_s: number;
  at: string | null;
};
type Insight = {
  status: string;
  reason?: string;
  route_id: string;
  inspection_digest: string;
  building_basis: {
    status: string;
    scene_id?: string;
    fetched_at?: string;
    reason: string;
  };
  building_features: Feature[];
  length_m: number;
  duration_s: number;
  departure_at: string | null;
  arrival_at: string | null;
  timing_source: string;
  time_knots: { distance_m: number; elapsed_s: number }[];
  waypoint_times: TimedPoint[];
  turn_count: number;
  turns: {
    waypoint: number;
    elapsed_s: number;
    reason: string;
    angle_deg: number;
    direction: string;
    before_waypoint: number;
    after_waypoint: number;
    building_ids: string[];
  }[];
};

const clock = (at: string | null) =>
  at
    ? new Date(at).toLocaleTimeString("zh-CN", {
        timeZone: "Asia/Shanghai",
        hour12: false,
      })
    : "待定起飞时刻";
const elapsedLabel = (seconds: number) =>
  `${Math.floor(seconds / 60)
    .toString()
    .padStart(2, "0")}:${Math.floor(seconds % 60)
    .toString()
    .padStart(2, "0")}`;

export function useFlightPreview(
  route: NavRoute | null,
  intakeId: string | null,
  scheduledFor: string | null,
  enabled: boolean,
) {
  const [saved, setSaved] = useState<{ key: string; profile: Insight } | null>(
    null,
  );
  const [error, setError] = useState("");
  const [seconds, setSeconds] = useState(0);
  const [playing, setPlaying] = useState(false);
  const [rate, setRate] = useState(10);
  const [speed, setSpeed] = useState<number | null>(null);
  const key = useMemo(
    () => JSON.stringify([enabled && route, intakeId, scheduledFor, speed]),
    [enabled, route, intakeId, scheduledFor, speed],
  );
  const profile = enabled && saved?.key === key ? saved.profile : null;
  useEffect(() => {
    setPlaying(false);
    setSeconds(0);
    setError("");
    if (!enabled || !route) return;
    const abort = new AbortController();
    api<Insight>(
      "/assistant/navigation/insight",
      {
        route_id: route.id,
        task_id: route.task_id,
        frame: route.frame,
        source: route.source,
        waypoints: route.waypoints.map((p) => [p.x, p.y]),
        intake_id: intakeId,
        scheduled_for: scheduledFor,
        preview_speed_mps: speed,
      },
      "POST",
      abort.signal,
    )
      .then((profile) => {
        if (
          profile.status !== "ok" ||
          !(profile.duration_s > 0) ||
          !profile.time_knots?.length ||
          !profile.waypoint_times?.length
        )
          throw new Error(profile.reason || "没有可播放的航线时序");
        if (!abort.signal.aborted) setSaved({ key, profile });
      })
      .catch((e) => {
        if (!abort.signal.aborted)
          setError(e instanceof Error ? e.message : "航线时序不可用");
      });
    return () => abort.abort();
  }, [key]);
  useEffect(() => {
    if (!profile || !playing) return;
    let previous = performance.now();
    const timer = window.setInterval(() => {
      const now = performance.now();
      const delta = document.hidden
        ? 0
        : Math.min(0.5, (now - previous) / 1000) * rate;
      previous = now;
      setSeconds((old) => Math.min(profile.duration_s, old + delta));
    }, 100);
    return () => clearInterval(timer);
  }, [profile, playing, rate]);
  useEffect(() => {
    if (profile && seconds >= profile.duration_s) setPlaying(false);
  }, [profile, seconds]);
  let distance = 0;
  if (profile) {
    const knots = profile.time_knots;
    const i = Math.max(
      0,
      knots.findIndex(
        (p, i) => i < knots.length - 1 && knots[i + 1].elapsed_s >= seconds,
      ),
    );
    const a = knots[i],
      b = knots[Math.min(i + 1, knots.length - 1)];
    distance =
      a.distance_m +
      (b.distance_m - a.distance_m) *
        Math.max(
          0,
          Math.min(
            1,
            (seconds - a.elapsed_s) / Math.max(1e-9, b.elapsed_s - a.elapsed_s),
          ),
        );
  }
  const fraction = profile ? distance / profile.length_m : 0;
  const point = route && profile ? sampleAlong(route, fraction) : null;
  const guidance =
    route && point
      ? guide(route, {
          point,
          frame: route.frame,
          altitude_ref: route.altitude_ref,
          speed: null,
          heading: null,
          battery: null,
        })
      : null;
  const index = profile
    ? Math.min(
        profile.waypoint_times.length - 2,
        Math.max(
          0,
          profile.waypoint_times.findIndex(
            (p, i) =>
              i < profile.waypoint_times.length - 1 &&
              profile.waypoint_times[i + 1].distance_m >= distance,
          ),
        ),
      )
    : 0;
  const position: LngLat | null = point ? [point.x, point.y] : null;
  const at = profile?.departure_at
    ? new Date(Date.parse(profile.departure_at) + seconds * 1000).toISOString()
    : null;
  return {
    profile,
    error,
    seconds,
    setSeconds,
    playing,
    setPlaying,
    rate,
    setRate,
    speed,
    setSpeed,
    fraction,
    position,
    index,
    at,
    guidance,
  };
}

export function FlightTimeline({
  flight,
  onLocate,
}: {
  flight: ReturnType<typeof useFlightPreview>;
  onLocate: (point: LngLat) => void;
}) {
  const p = flight.profile;
  return (
    <section
      className="flight-timeline"
      aria-label="当前工单飞行时间轴"
      data-playing={flight.playing}
    >
      <header>
        <strong>
          <span className="flight-eyebrow">FLIGHT REHEARSAL</span>航线时序{" "}
          <span>规划演练 · 未下发</span>
        </strong>
        <span>
          {p
            ? `${(p.duration_s / 60).toFixed(1)} min · ${p.turn_count} 次转向`
            : "正在读取当前路线"}
        </span>
      </header>
      {!p ? (
        <p role="status">{flight.error || "生成各航点经过时刻…"}</p>
      ) : (
        <>
          <div className="flight-timeline-controls">
            <button
              type="button"
              aria-label={flight.playing ? "暂停规划演练" : "播放规划演练"}
              onClick={() => {
                if (flight.seconds >= p.duration_s) flight.setSeconds(0);
                flight.setPlaying(!flight.playing);
              }}
            >
              {flight.playing ? <Pause size={16} /> : <Play size={16} />}
            </button>
            <button
              type="button"
              aria-label="重置规划演练"
              onClick={() => {
                flight.setPlaying(false);
                flight.setSeconds(0);
              }}
            >
              <RotateCcw size={15} />
            </button>
            <time>
              {clock(flight.at)}
              <small>+{elapsedLabel(flight.seconds)}</small>
            </time>
            <input
              type="range"
              aria-label="当前工单飞行进度"
              min={0}
              max={p.duration_s}
              step="any"
              value={flight.seconds}
              onChange={(e) => {
                flight.setPlaying(false);
                flight.setSeconds(Number(e.target.value));
              }}
            />
            <label>
              回放倍速
              <select
                aria-label="规划回放倍速"
                value={flight.rate}
                onChange={(e) => flight.setRate(Number(e.target.value))}
              >
                {[1, 10, 30, 60].map((v) => (
                  <option key={v} value={v}>
                    {v}×
                  </option>
                ))}
              </select>
            </label>
            <button
              type="button"
              aria-label="定位演练飞机"
              onClick={() => flight.position && onLocate(flight.position)}
            >
              <LocateFixed size={16} />
            </button>
          </div>
          <div className="flight-timeline-status">
            <span>起飞 {clock(p.departure_at)}</span>
            <output data-testid="flight-preview-position">
              航段 {flight.index + 1} ·{" "}
              {flight.position?.map((v) => v.toFixed(6)).join(", ")} ·{" "}
              {(flight.fraction * 100).toFixed(1)}%
            </output>
            <span>预计到达 {clock(p.arrival_at)}</span>
          </div>
          <details>
            <summary>航点时刻与转向依据</summary>
            <p>{p.timing_source}。均为预计；不含实际执行回执。</p>
            <label>
              演练地速覆盖值 (m/s){" "}
              <input
                type="number"
                aria-label="演练地速假设"
                min={0.5}
                max={100}
                step={0.5}
                value={flight.speed ?? ""}
                placeholder="自动采用保存结果"
                onChange={(e) => {
                  const value =
                    e.target.value === "" ? null : Number(e.target.value);
                  if (
                    value === null ||
                    (Number.isFinite(value) && value >= 0.5 && value <= 100)
                  )
                    flight.setSpeed(value);
                }}
              />
            </label>
            <div className="flight-time-table">
              <table>
                <thead>
                  <tr>
                    <th>航点</th>
                    <th>预计经过</th>
                    <th>起飞后</th>
                    <th>坐标</th>
                  </tr>
                </thead>
                <tbody>
                  {p.waypoint_times.map((row) => (
                    <tr key={row.waypoint}>
                      <td>{row.waypoint}</td>
                      <td>{clock(row.at)}</td>
                      <td>+{elapsedLabel(row.elapsed_s)}</td>
                      <td>{row.point.map((v) => v.toFixed(6)).join(", ")}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </details>
        </>
      )}
    </section>
  );
}
