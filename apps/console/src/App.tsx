import {
  ACTIVE_SNAPSHOT_STORAGE_KEY,
  flysafeOverviewPoints,
  geojsonFromRegions,
  regionsFromSnapshot,
  type AirspaceCheckData,
  type AirspaceRegion,
  type ConstraintSnapshotData,
} from "./navigation/airspace";
import type { FeatureCollection } from "geojson";
import { DispatchPanel, rememberedDispatchTask } from "./DispatchPanel";
import { FlightTimeline, useFlightPreview } from "./FlightTimeline";
import "./agent-workspace.css";
import type { RoutePointFocus } from "./assistant/presentation";
import { useTheme } from "./portal/Theme";
import {
  NavigationHUD,
  NavigationWorkspace,
  useNavigation,
  xyRoute,
} from "./navigation/Navigation";
import { parseRoutes, routeMetrics, type NavRoute } from "./navigation/engine";
import { AirspaceLegend } from "./navigation/AirspacePanel";
import {
  RealRoutingPanel,
  useRealRouting,
  type ArchivedRouteVersion,
  type StoredRealRoute,
  type RouteEvidenceOverlay,
  extractConflictSegments,
} from "./RealRouting";
import {
  useCallback,
  useEffect,
  useId,
  useMemo,
  useRef,
  useState,
  type PointerEvent,
  type ReactNode,
} from "react";
import {
  Activity,
  ArrowDownToLine,
  ArrowDownRight,
  ArrowRight,
  ArrowUpRight,
  AudioLines,
  Bell,
  Box,
  Check,
  CheckCheck,
  ChevronDown,
  ChevronRight,
  CircleHelp,
  Cloud,
  CloudRain,
  CloudSun,
  Command,
  Compass,
  Download,
  Droplets,
  Expand,
  Eye,
  EyeOff,
  FileText,
  Focus,
  Gauge,
  Globe2,
  Grip,
  Layers3,
  LayoutDashboard,
  Link2,
  Map,
  MapPin,
  Maximize2,
  Minus,
  MoreHorizontal,
  Mountain,
  Navigation,
  Orbit,
  PanelRightClose,
  Pause,
  Play,
  Plus,
  Radar,
  Radio,
  RefreshCw,
  RotateCcw,
  Route,
  Satellite,
  ScanLine,
  Settings2,
  ShieldCheck,
  SlidersHorizontal,
  Sparkles,
  SquareTerminal,
  Target,
  Thermometer,
  Timer,
  TriangleAlert,
  Wifi,
  Wind,
  X,
  Zap,
} from "lucide-react";
import MapSurface, {
  type MapSurfaceHandle,
  type MapSurfaceKind,
} from "./MapSurface";
import LocationPanel from "./LocationPanel";
import { TerminalMap } from "./TerminalMap";
import {
  Drone,
  LiveLocalTrack,
  LiveTelemetryDetails,
} from "./LiveTelemetryPanel";
import EventFeed, { replayEvents } from "./EventFeed";
import RadarDisplay from "./RadarDisplay";
import Onboarding from "./Onboarding";
import RouteReview, { type ReviewRoute } from "./RouteReview";
import {
  enuToLngLat,
  formatCoordinates,
  loadGeoMission,
  validGeoPlace,
  validLngLat,
  type GeoMission,
  type GeoPlace,
  type LngLat,
} from "./geo";
import "./enhancements.css";
import "./weather-hud.css";
import { Attitude, MarginChart, Sparkline } from "./Charts";
import { demoPatch, TerrainModel } from "./terrain";
import {
  fetchRadarFrame,
  fetchWeather,
  fetchWindField,
  windRegionFor,
  hasRadarCoverage,
  weatherCodeLabel,
  WEATHER_REFRESH_MS,
  windDirectionLabel,
  type RadarFrame,
  type WeatherSnapshot,
  type WindField,
} from "./weather";
import { WIND_COLORS } from "./WindLayer";
import { useFlight, useLiveTelemetry } from "./useFlight";
import Assistant from "./assistant/Assistant";
import type { AssistantDraft, PreviewRoute } from "./assistant/types";
import type {
  Basemap,
  EventItem,
  Layers,
  PanelId,
  TerrainChange,
  TerrainPatch,
  ViewMode,
} from "./types";

const metric = (value: number | null | undefined, digits = 1) =>
  value?.toFixed(digits) ?? "—";

/** 把 Promise.allSettled 的 rejection 归一成可展示的中文提示。 */
const errorText = (reason: unknown, fallback: string) =>
  reason instanceof Error && reason.message ? reason.message : fallback;

const initialEvents: EventItem[] = [
  {
    id: "e3",
    time: "13:44:26",
    type: "success",
    title: "航线校验流程演示",
    detail: "模拟校验回执 · 非安全性结论",
  },
  {
    id: "e2",
    time: "13:44:24",
    type: "info",
    title: "任务数据已载入",
    detail: "T-S1-01 · 冻结几何基线，详情见算法记录",
  },
  {
    id: "e1",
    time: "13:44:22",
    type: "info",
    title: "演示遥测流已就绪",
    detail: "合成参数 · 未连接 PX4 / 华为云",
  },
];
const panelNames: Record<PanelId, string> = {
  mission: "任务概览",
  instruments: "飞行仪表",
  analysis: "航线分析",
  events: "事件流",
  perception: "感知与搜索",
};
const defaultPanels: Record<PanelId, boolean> = {
  mission: true,
  instruments: true,
  analysis: true,
  events: true,
  perception: true,
};
type WeatherStatus = "idle" | "loading" | "ok" | "error";
/** 公开气象/雷达在界面内的完整状态（全部免 key、演示参考）。 */
type WeatherState = {
  snapshot: WeatherSnapshot | null;
  status: WeatherStatus;
};
const initialWeather: WeatherState = {
  snapshot: null,
  status: "idle",
};
type WeatherLayer = "off" | "wind" | "radar";
const weatherTime = (value: string | number) =>
  new Date(value).toLocaleString("zh-CN", {
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    hour12: false,
  });
type TaskDraft = {
  name: string;
  payload: string;
  origin: string;
  destination: string;
  priority: string;
  geo?: GeoMission;
};
function loadDrafts(): TaskDraft[] {
  try {
    const value = JSON.parse(localStorage.getItem("aeris-drafts-v1") || "[]");
    return Array.isArray(value)
      ? value
          .filter(
            (d) =>
              d &&
              ["name", "payload", "origin", "destination", "priority"].every(
                (k) => typeof d[k] === "string" && d[k].length <= 200,
              ),
          )
          .slice(0, 100)
      : [];
  } catch {
    return [];
  }
}
const time = () =>
  new Date().toLocaleTimeString("zh-CN", {
    hour12: false,
    timeZone: "Asia/Shanghai",
  });
function loadPreferences() {
  try {
    const stored = JSON.parse(localStorage.getItem("aeris-console-v1") || "{}");
    return {
      panels: {
        ...defaultPanels,
        ...Object.fromEntries(
          Object.keys(defaultPanels).map((k) => [
            k,
            typeof stored.panels?.[k] === "boolean" ? stored.panels[k] : true,
          ]),
        ),
      },
      mode: stored.mode === "2d" ? ("2d" as const) : ("3d" as const),
    };
  } catch {
    return { panels: defaultPanels, mode: "3d" as const };
  }
}

function IconButton({
  children,
  label,
  onClick,
  active = false,
  className = "",
  ...rest
}: {
  children: ReactNode;
  label: string;
  onClick?: () => void;
  active?: boolean;
  className?: string;
  disabled?: boolean;
}) {
  return (
    <button
      type="button"
      className={`icon-button ${active ? "is-active" : ""} ${className}`}
      aria-label={label}
      title={label}
      onClick={onClick}
      {...rest}
    >
      {children}
    </button>
  );
}
function PanelTitle({
  title,
  subtitle,
  children,
}: {
  title: string;
  subtitle?: string;
  children?: ReactNode;
}) {
  return (
    <div className="panel-title">
      <h2>
        {title}
        {subtitle && <span>{subtitle}</span>}
      </h2>
      {children}
    </div>
  );
}
function Rotor({
  index,
  rpm,
  playing,
}: {
  index: number;
  rpm: number;
  playing: boolean;
}) {
  return (
    <div className="rotor">
      <svg viewBox="0 0 58 58" aria-hidden="true">
        <circle cx="29" cy="29" r="25" fill="none" stroke="#2b333d" />
        <circle
          cx="29"
          cy="29"
          r="22"
          fill="none"
          stroke="#776a9d"
          strokeDasharray="2 7"
          opacity=".5"
        />
        <g
          className={playing ? "rotor-spin" : ""}
          style={{ animationDirection: index % 2 ? "reverse" : "normal" }}
        >
          {[0, 120, 240].map((angle) => (
            <path
              key={angle}
              d="M29 28 C24 22 24 12 28 8 C33 12 34 22 29 28"
              fill="#aeb4c4"
              transform={`rotate(${angle} 29 29)`}
            />
          ))}
        </g>
        <circle cx="29" cy="29" r="3" fill="#c3b0ff" />
      </svg>
      <span>M{index + 1}</span>
      <strong>{rpm.toLocaleString("en-US")}</strong>
    </div>
  );
}

/**
 * 任务区公开气象 HUD。
 * 单点天气与地图叠加层各自显示来源和数据时间。
 */
function WeatherHud({
  state,
  open,
  targetLabel,
  target,
  layer,
  wind,
  windView,
  windError,
  radarLabel,
  onToggle,
  onRetry,
  onShowWind,
}: {
  state: WeatherState;
  open: boolean;
  targetLabel: string;
  target: LngLat;
  layer: WeatherLayer;
  wind: WindField | null;
  windView: boolean;
  windError: string;
  radarLabel: string;
  onToggle: () => void;
  onRetry: () => void;
  onShowWind: () => void;
}) {
  const snapshot = state.snapshot;
  const panel = useRef<HTMLElement>(null);
  const toggleId = useId();
  const [position, setPosition] = useState<{ x: number; y: number } | null>(
    null,
  );
  const [dragging, setDragging] = useState(false);
  const drag = useRef<{ id: number; x: number; y: number } | null>(null);

  const clampPosition = useCallback((x: number, y: number) => {
    const element = panel.current;
    const stage = element?.parentElement;
    const gutter = 10;
    return {
      x: Math.max(
        gutter,
        Math.min(
          x,
          (stage?.clientWidth ?? 0) - (element?.offsetWidth ?? 0) - gutter,
        ),
      ),
      y: Math.max(
        gutter,
        Math.min(
          y,
          (stage?.clientHeight ?? 0) - (element?.offsetHeight ?? 0) - gutter,
        ),
      ),
    };
  }, []);

  useEffect(() => {
    const element = panel.current;
    const stage = element?.parentElement;
    if (!element || !stage) return;
    const observer = new ResizeObserver(() => {
      if (!stage.clientWidth || !stage.clientHeight || !element.offsetWidth)
        return;
      setPosition((current) => {
        if (!current) return current;
        const next = clampPosition(current.x, current.y);
        return next.x === current.x && next.y === current.y ? current : next;
      });
    });
    observer.observe(element);
    observer.observe(stage);
    return () => observer.disconnect();
  }, [clampPosition]);

  function finishDrag(event: PointerEvent<HTMLButtonElement>) {
    if (drag.current?.id !== event.pointerId) return;
    drag.current = null;
    setDragging(false);
  }

  const visibilityKm =
    snapshot?.visibilityM == null
      ? "—"
      : (snapshot.visibilityM / 1000).toFixed(1);
  const windLabel = windDirectionLabel(snapshot?.windDirDeg ?? null);
  const loading = state.status === "loading";
  return (
    <section
      ref={panel}
      className={`weather-hud weather-hud-movable glass ${open ? "" : "collapsed"} ${
        state.status === "error" ? "has-error" : ""
      } ${loading ? "is-loading" : ""}`}
      aria-label="任务区公开气象"
      data-position={position ? "moved" : "default"}
      data-dragging={dragging || undefined}
      style={position ? { left: position.x, top: position.y } : undefined}
    >
      <header className="weather-hud-head">
        <button
          type="button"
          className="weather-hud-grip"
          aria-label="移动天气卡片"
          title="拖动或用方向键移动，Home 键复位"
          onPointerDown={(event) => {
            if (!event.isPrimary || event.button !== 0) return;
            const rect = panel.current?.getBoundingClientRect();
            if (!rect) return;
            drag.current = {
              id: event.pointerId,
              x: event.clientX - rect.left,
              y: event.clientY - rect.top,
            };
            event.currentTarget.setPointerCapture(event.pointerId);
            setDragging(true);
          }}
          onPointerMove={(event) => {
            const offset = drag.current;
            if (offset?.id !== event.pointerId) return;
            const bounds =
              panel.current?.parentElement?.getBoundingClientRect();
            if (!bounds) return;
            setPosition(
              clampPosition(
                event.clientX - bounds.left - offset.x,
                event.clientY - bounds.top - offset.y,
              ),
            );
          }}
          onPointerUp={finishDrag}
          onPointerCancel={finishDrag}
          onLostPointerCapture={finishDrag}
          onKeyDown={(event) => {
            const arrows: Record<string, [number, number]> = {
              ArrowLeft: [-16, 0],
              ArrowRight: [16, 0],
              ArrowUp: [0, -16],
              ArrowDown: [0, 16],
            };
            const delta = arrows[event.key];
            const element = panel.current;
            if (!element || (!delta && event.key !== "Home")) return;
            event.preventDefault();
            event.stopPropagation();
            setPosition(
              delta
                ? clampPosition(
                    element.offsetLeft + delta[0],
                    element.offsetTop + delta[1],
                  )
                : null,
            );
          }}
        >
          <Grip size={15} aria-hidden="true" />
          <span className="weather-hud-title">
            <CloudSun size={16} aria-hidden="true" />{" "}
            <span>
              任务区气象<small>公开数据</small>
            </span>
          </span>
        </button>
        <div className="weather-hud-actions">
          {loading && (
            <span className="weather-sync" aria-label="正在刷新天气">
              <RefreshCw size={11} />
            </span>
          )}
          {position && (
            <button
              type="button"
              className="weather-hud-reset"
              onClick={() => {
                setPosition(null);
                panel.current
                  ?.querySelector<HTMLButtonElement>(".weather-hud-grip")
                  ?.focus();
              }}
              aria-label="将天气卡片移回右侧"
              title="复位到地图右侧"
            >
              <RotateCcw size={15} aria-hidden="true" />
            </button>
          )}
          <button
            type="button"
            className="weather-hud-toggle"
            onClick={onToggle}
            aria-label={open ? "折叠天气卡片" : "展开天气卡片"}
            aria-expanded={open}
            aria-controls={toggleId}
          >
            <ChevronDown size={16} aria-hidden="true" />
          </button>
        </div>
      </header>
      <div className="weather-hud-body" id={toggleId}>
        {open && (
          <div className="weather-point" title={targetLabel}>
            <span>{targetLabel}</span>
            <small>
              {target[1].toFixed(4)}°, {target[0].toFixed(4)}°
            </small>
          </div>
        )}
        {!open ? (
          <div className="weather-hud-compact">
            <Wind size={12} />
            {metric(snapshot?.windSpeedMs)} m/s · {windLabel}
            {state.status === "error" && (
              <span className="weather-mini-error">数据不可用</span>
            )}
          </div>
        ) : state.status === "error" && !snapshot ? (
          <div className="weather-empty" role="status">
            <TriangleAlert size={14} />
            <span>天气数据不可用</span>
            <button onClick={onRetry}>重试</button>
          </div>
        ) : (state.status === "loading" || state.status === "idle") &&
          !snapshot ? (
          <div className="weather-empty" role="status">
            <RefreshCw size={14} />
            <span>正在获取任务区气象…</span>
          </div>
        ) : (
          <>
            <div className="weather-hero">
              <span
                className="weather-wind-arrow"
                style={{ transform: `rotate(${snapshot?.windDirDeg ?? 0}deg)` }}
                aria-hidden="true"
              >
                <Wind size={16} />
              </span>
              <div className="weather-hero-main">
                <strong>
                  {metric(snapshot?.windSpeedMs)}
                  <small>m/s</small>
                </strong>
                <span>
                  {windLabel} · 来向 {metric(snapshot?.windDirDeg, 0)}°
                </span>
              </div>
              <div className="weather-temp">
                <strong>
                  {metric(snapshot?.temperatureC)}
                  <small>°C</small>
                </strong>
                <span>{weatherCodeLabel(snapshot?.code ?? null)}</span>
              </div>
            </div>
            <div className="weather-grid">
              <div>
                <span>
                  <Wind size={10} /> 阵风
                </span>
                <strong>
                  {metric(snapshot?.gustMs)}
                  <small>m/s</small>
                </strong>
              </div>
              <div>
                <span>
                  <Eye size={10} /> 能见度
                </span>
                <strong>
                  {visibilityKm}
                  <small>km</small>
                </strong>
              </div>
              <div>
                <span>
                  <Cloud size={10} /> 云量
                </span>
                <strong>
                  {metric(snapshot?.cloudPct, 0)}
                  <small>%</small>
                </strong>
              </div>
              <div>
                <span>
                  <Droplets size={10} /> 降水
                </span>
                <strong>
                  {metric(snapshot?.precipMm, 2)}
                  <small>mm</small>
                </strong>
              </div>
            </div>
            {state.status === "error" && (
              <div className="weather-stale" role="status">
                显示上次数据 · 刷新失败
                <button onClick={onRetry} aria-label="重试天气数据">
                  <RefreshCw size={11} />
                </button>
              </div>
            )}
            <footer className="weather-hud-foot">
              <span>Open-Meteo · 10 米模型风</span>
              {snapshot && (
                <time dateTime={snapshot.validAt}>
                  {weatherTime(snapshot.validAt)}
                </time>
              )}
            </footer>
          </>
        )}
        {layer === "wind" && (
          <div className="weather-layer-key">
            <div className="weather-layer-heading">
              <span>
                <Wind size={11} /> 长三角 · 10 米模型风
              </span>
              {!windView && <button onClick={onShowWind}>查看区域</button>}
            </div>
            {!windView ? (
              <small>切到任务区域总览可看风场。</small>
            ) : windError ? (
              <span role="status">
                {windError} <button onClick={onRetry}>重试</button>
              </span>
            ) : !wind ? (
              <span role="status">正在加载区域风场…</span>
            ) : (
              <>
                <div
                  className="weather-wind-scale"
                  style={{
                    background: `linear-gradient(to right, ${WIND_COLORS.map((c, i) => `${c} ${[0, 20, 40, 70, 100][i]}%`).join(",")})`,
                  }}
                />
                <div className="weather-wind-ticks">
                  <span>0</span>
                  <span>2</span>
                  <span>4</span>
                  <span>7</span>
                  <span>10+ m/s</span>
                </div>
                <small>CMA GRAPES · {weatherTime(wind.validAt)}</small>
              </>
            )}
          </div>
        )}
        {layer === "radar" && (
          <div className="weather-layer-key" role="status">
            <div className="weather-layer-heading">
              <span>
                <Radar size={11} /> RainViewer 雷达回波
              </span>
            </div>
            <small>{radarLabel}</small>
          </div>
        )}
      </div>
    </section>
  );
}

export default function App({
  embedded = false,
  readOnly = false,
  initialLive = false,
  initialMapKind,
}: {
  embedded?: boolean;
  readOnly?: boolean;
  initialLive?: boolean;
  initialMapKind?: MapSurfaceKind;
}) {
  const { theme } = useTheme();
  const preferences = useRef(loadPreferences()).current;
  const [panels, setPanels] = useState<Record<PanelId, boolean>>(
    preferences.panels,
  );
  const [mode, setMode] = useState<ViewMode>(preferences.mode);
  const [playing, setPlaying] = useState(true);
  const [focus, setFocus] = useState(false);
  const [assistantOpen, setAssistantOpen] = useState(false);
  const [assistantPreview, setAssistantPreview] = useState<PreviewRoute | null>(
    null,
  );
  const [assistantFocus, setAssistantFocus] = useState("");
  const [dispatchTaskId, setDispatchTaskId] = useState(rememberedDispatchTask);
  const [drawer, setDrawer] = useState<
    | "panels"
    | "tasks"
    | "events"
    | "settings"
    | "help"
    | "new"
    | "routes"
    | "dispatch"
    | null
  >(null);
  const [layers, setLayers] = useState<Layers>({
    buildings: true,
    terrain: true,
    restrictions: true,
    routes: true,
    scan: true,
    hillshade: true,
  });
  const [showLayers, setShowLayers] = useState(false);
  const [baselineReview, setBaselineReview] = useState<ReviewRoute | null>(
    null,
  );
  useEffect(() => {
    const abort = new AbortController();
    fetch("/demo-scene.json", { signal: abort.signal })
      .then((r) => {
        if (!r.ok) throw new Error("场景不可用");
        return r.json();
      })
      .then((data) => {
        if (
          !Array.isArray(data.margin_profile) ||
          !data.margin_profile.length ||
          !Array.isArray(data.validation_checks)
        )
          return;
        if (
          data.margin_profile.some(
            (p: { s_m: number; margin_wh: number }) =>
              !Number.isFinite(p.s_m) || !Number.isFinite(p.margin_wh),
          )
        )
          return;
        setBaselineReview({
          id: "S1-01-baseline",
          task_id: "T-S1-01",
          title: "冻结基线",
          version: data.metadata.revision.slice(0, 12),
          algorithm: "astar_static",
          energy_wh: data.energy_wh,
          site: "",
          checks: data.validation_checks,
          waypoints: data.route,
          samples: data.margin_profile,
          source: data.metadata.source,
          captured_at: data.metadata.generated_at,
          is_simulated: true,
        });
      })
      .catch(() => {});
    return () => abort.abort();
  }, []);
  const [reviewRoute, setReviewRoute] = useState<ReviewRoute | null>(null);
  const [taskRoute, setTaskRoute] = useState<{
    route_id: string;
    waypoints: [number, number][];
    navigation?: NavRoute;
  } | null>(null);
  const [mapKind, setMapKind] = useState<MapSurfaceKind>(() => {
    if (initialMapKind) return initialMapKind;
    const param = new URLSearchParams(window.location.search).get("map");
    if (param === "shenzhen") return "shenzhen";
    return "world";
  });
  useEffect(() => {
    if (initialMapKind) setMapKind(initialMapKind);
  }, [initialMapKind]);
  const [terminalMap, setTerminalMap] = useState(
    () => new URLSearchParams(window.location.search).get("map") === "terminal",
  );
  const [showGeographic, setShowGeographic] = useState(false);
  const [demoVisible, setDemoVisible] = useState(true);
  const [realTerrain, setRealTerrain] = useState(false);
  const [basemap, setBasemap] = useState<Basemap>("dark");
  const [weather, setWeather] = useState<WeatherState>(initialWeather);
  const [weatherOpen, setWeatherOpen] = useState(false);
  const [weatherNonce, setWeatherNonce] = useState(0);
  const [weatherLayer, setWeatherLayer] = useState<WeatherLayer>("off");
  const [windView, setWindView] = useState(false);
  const windMoving = useRef(false);
  const [windOverviewRequested, setWindOverviewRequested] = useState(false);
  const [windField, setWindField] = useState<WindField | null>(null);
  const [windError, setWindError] = useState("");
  const [radar, setRadar] = useState<RadarFrame | null>(null);
  const [radarError, setRadarError] = useState(false);
  const [radarCoverage, setRadarCoverage] = useState<
    "unknown" | "covered" | "uncovered"
  >("unknown");
  const [mapStatus, setMapStatus] = useState("连接真实底图");
  const [locationOpen, setLocationOpen] = useState(false);
  const [selectedPlace, setSelectedPlace] = useState<GeoPlace | null>(null);
  const [geoMission, setGeoMission] = useState<GeoMission>(loadGeoMission);
  const [intakeSelection, setIntakeSelection] = useState<{
    id: string;
    points: string;
  } | null>(null);
  const selectedIntakeId =
    intakeSelection?.points ===
    JSON.stringify([geoMission.origin?.point, geoMission.destination?.point])
      ? intakeSelection.id
      : null;
  const [planningRegions, setPlanningRegions] = useState<AirspaceRegion[]>([]);
  const [nationalFlysafe, setNationalFlysafe] =
    useState<FeatureCollection | null>(null);
  const [nationalFlysafeKey, setNationalFlysafeKey] = useState("");
  const [nationalFlysafeNote, setNationalFlysafeNote] = useState("");
  const [activeSnapshot, setActiveSnapshot] =
    useState<ConstraintSnapshotData | null>(null);
  const [corridorBusy, setCorridorBusy] = useState(false);
  const [realSchedule, setRealSchedule] = useState<string | null>(null);
  const [autoRealRequest, setAutoRealRequest] = useState<{
    mission: GeoMission;
    scheduledFor: string | null;
    payloadKg?: number | null;
  } | null>(null);
  const [terrainModel] = useState(() => new TerrainModel());
  const [motionReduced, setMotionReduced] = useState(() => {
    try {
      return (
        localStorage.getItem("aeris-motion") === "reduced" ||
        window.matchMedia("(prefers-reduced-motion: reduce)").matches
      );
    } catch {
      return false;
    }
  });
  const [onboarding, setOnboarding] = useState(false);
  const [ready, setReady] = useState(false);
  const [mapError, setMapError] = useState("");
  const [manualEvents, setEvents] = useState(initialEvents);
  const [toast, setToast] = useState("");
  const [terrain, setTerrain] = useState<TerrainChange | null>(null);
  const [terrainAuto, setTerrainAuto] = useState(false);
  const [clock, setClock] = useState(time());
  const [coordinate, setCoordinate] = useState<LngLat>(
    enuToLngLat([1284, 1460]),
  );
  const [drafts, setDrafts] = useState<TaskDraft[]>(loadDrafts);
  const [socketUrl, setSocketUrl] = useState("");
  const [socketState, setSocketState] = useState<
    "offline" | "connecting" | "online"
  >("offline");
  const socket = useRef<WebSocket | null>(null);
  const map = useRef<MapSurfaceHandle>(null);
  const fileInput = useRef<HTMLInputElement>(null);
  const dialog = useRef<HTMLElement>(null);
  const revision = useRef(0);
  const [liveMode, setLiveMode] = useState(
    () =>
      initialLive ||
      new URLSearchParams(window.location.search).get("telemetry") === "live",
  );
  const {
    telemetry: t,
    progress,
    tick,
    setProgress,
  } = useFlight(playing && !liveMode);
  const {
    frame: liveFrame,
    history: liveHistory,
    status: liveStatus,
  } = useLiveTelemetry(liveMode);
  const readings = liveMode ? liveFrame : t;
  const liveSource =
    liveFrame?.source === "sim:px4_sitl" || liveFrame?.source === "fc:px4_sitl"
      ? "PX4 SITL"
      : (liveFrame?.source ?? "M4");
  const liveStatusText = {
    connecting: "正在连接遥测",
    waiting: "等待遥测",
    live: "实时",
    stale: "遥测已过期",
    offline: "遥测连接中断",
  }[liveStatus];
  const position = liveFrame?.position;
  const localTrackAvailable = liveMode && position?.frame !== "WGS84";
  const showLocalTrack =
    localTrackAvailable && !showGeographic && !locationOpen;
  const showTerminal = terminalMap && !liveMode && !locationOpen;
  const coordinates =
    liveMode && liveStatus === "live" && position?.frame === "WGS84"
      ? [position.lon_deg, position.lat_deg]
      : null;
  const livePoint = validLngLat(coordinates) ? coordinates : null;
  const altitudeLabel = liveMode
    ? { agl: "离地高度", amsl: "海拔高度", rel_takeoff: "相对起飞点高度" }[
        liveFrame?.altitude_ref ?? "rel_takeoff"
      ]
    : "相对高度";
  const events = useMemo(
    () =>
      [
        ...manualEvents.filter(
          (e) => !initialEvents.some((initial) => initial.id === e.id),
        ),
        ...replayEvents(progress),
        ...manualEvents.filter((e) =>
          initialEvents.some((initial) => initial.id === e.id),
        ),
      ].slice(0, 100),
    [manualEvents, progress],
  );

  const weatherTarget =
    geoMission.origin?.point ??
    selectedPlace?.point ??
    enuToLngLat([1284, 1460]);
  const [weatherLng, weatherLat] = weatherTarget;
  const windRegion = useMemo(
    () => windRegionFor([weatherLng, weatherLat]),
    [weatherLng, weatherLat],
  );
  const windRegionKey = JSON.stringify(windRegion);
  useEffect(() => {
    setWindField(null);
    if (weatherLayer === "wind") setWindOverviewRequested(true);
  }, [windRegionKey, weatherLayer]);
  const weatherTargetLabel = geoMission.origin
    ? `起点 · ${geoMission.origin.name}`
    : (selectedPlace?.name ?? "演示城区 · 上海");
  const weatherMapVisible =
    !showTerminal && !showLocalTrack && (liveMode || mapKind === "world");
  const showWeatherHud =
    weatherMapVisible && !locationOpen && (!focus || weatherLayer !== "off");
  const weatherExpanded = showWeatherHud && weatherOpen;
  useEffect(() => {
    const controller = new AbortController();
    const load = async () => {
      setWeather((w) => ({ ...w, status: "loading" }));
      try {
        const snapshot = await fetchWeather(
          weatherLng,
          weatherLat,
          controller.signal,
        );
        if (!controller.signal.aborted) setWeather({ snapshot, status: "ok" });
      } catch {
        if (!controller.signal.aborted)
          setWeather((w) => ({ ...w, status: "error" }));
      }
    };
    setWeather(initialWeather);
    if (!weatherMapVisible) return;
    void load();
    const timer = window.setInterval(() => void load(), WEATHER_REFRESH_MS);
    return () => {
      window.clearInterval(timer);
      controller.abort();
    };
  }, [weatherLng, weatherLat, weatherNonce, weatherMapVisible]);
  const windCache = useRef<{
    field: WindField;
    loadedAt: number;
    regionKey: string;
  } | null>(null);
  useEffect(() => {
    if (weatherLayer !== "wind" || !weatherMapVisible || !windView) return;
    const controller = new AbortController();
    const load = async () => {
      if (windMoving.current) return;
      const cached = windCache.current;
      if (
        cached &&
        cached.regionKey === windRegionKey &&
        Date.now() - cached.loadedAt < WEATHER_REFRESH_MS
      ) {
        setWindField(cached.field);
        setWindError("");
        return;
      }
      try {
        const field = await fetchWindField(controller.signal, windRegion);
        if (controller.signal.aborted) return;
        windCache.current = {
          field,
          loadedAt: Date.now(),
          regionKey: windRegionKey,
        };
        setWindField(field);
        setWindError("");
      } catch (error) {
        if (!controller.signal.aborted)
          setWindError(errorText(error, "区域风场暂不可用"));
      }
    };
    void load();
    const timer = window.setInterval(() => void load(), WEATHER_REFRESH_MS);
    return () => {
      window.clearInterval(timer);
      controller.abort();
    };
  }, [weatherLayer, weatherMapVisible, windView, weatherNonce, windRegionKey]);
  useEffect(() => {
    if (weatherLayer !== "radar" || !weatherMapVisible) return;
    const controller = new AbortController();
    const load = async () => {
      try {
        const frame = await fetchRadarFrame(controller.signal);
        if (controller.signal.aborted) return;
        setRadar(frame);
        setRadarError(false);
      } catch {
        if (!controller.signal.aborted) setRadarError(true);
      }
    };
    void load();
    const timer = window.setInterval(() => void load(), 10 * 60 * 1000);
    return () => {
      window.clearInterval(timer);
      controller.abort();
    };
  }, [weatherLayer, weatherMapVisible, weatherNonce]);
  const radarHost = radar?.host;
  useEffect(() => {
    setRadarCoverage("unknown");
    if (weatherLayer !== "radar" || !weatherMapVisible || !radarHost) return;
    const controller = new AbortController();
    void hasRadarCoverage(
      radarHost,
      [weatherLng, weatherLat],
      controller.signal,
    ).then(
      (covered) => {
        if (!controller.signal.aborted)
          setRadarCoverage(covered ? "covered" : "uncovered");
      },
      () => {},
    );
    return () => controller.abort();
  }, [
    radarHost,
    weatherLayer,
    weatherMapVisible,
    weatherLng,
    weatherLat,
    weatherNonce,
  ]);
  const radarLabel = radar
    ? `${weatherTime(radar.time * 1000)} 帧 · ${radarError ? "刷新失败" : radarCoverage === "covered" ? "查询点有覆盖" : radarCoverage === "uncovered" ? "查询点无覆盖" : "查询点覆盖待确认"}`
    : radarError
      ? "雷达数据暂不可用"
      : "正在加载雷达…";
  useEffect(() => {
    if (!windOverviewRequested) return;
    map.current?.showWindRegion();
    setWindOverviewRequested(false);
  }, [windOverviewRequested]);
  const showWindRegion = () => {
    setMapKind("world");
    setTerminalMap(false);
    setShowGeographic(true);
    setLocationOpen(false);
    setMode("2d");
    setWindOverviewRequested(true);
  };
  const selectWeatherLayer = (layer: WeatherLayer) => {
    setWeatherLayer(layer);
    setShowLayers(false);
    if (layer === "off") return;
    setLocationOpen(false);
    setWeatherOpen(true);
    if (layer === "wind" && (!weatherMapVisible || !windView || mode === "3d"))
      showWindRegion();
  };
  const mapWeather = {
    windRegion,
    radarTiles: weatherLayer === "radar" ? (radar?.tiles ?? null) : null,
    wind: weatherLayer === "wind" ? windField : null,
  };

  const notify = useCallback((message: string) => setToast(message), []);
  const showRealRoute = useCallback(
    (route: NavRoute) => {
      setAssistantPreview(null);
      setTaskRoute(null);
      setReviewRoute(null);
      setDemoVisible(false);
      setPlaying(false);
      setTerminalMap(false);
      setMapKind("world");
      setShowGeographic(true);
      map.current?.overview(route.waypoints.map((p) => [p.x, p.y]));
      notify("已生成真实建筑足迹避障航线；空域与飞行性能仍须核对");
    },
    [notify],
  );
  const realRouting = useRealRouting(
    geoMission,
    showRealRoute,
    planningRegions,
    activeSnapshot,
    selectedIntakeId,
  );
  const flight = useFlightPreview(
    realRouting.route,
    selectedIntakeId,
    realSchedule,
    !liveMode,
  );

  // Restore server-persisted active ConstraintSnapshot across page refreshes & server restarts.
  useEffect(() => {
    let savedId: string | null = null;
    try {
      savedId = localStorage.getItem(ACTIVE_SNAPSHOT_STORAGE_KEY);
    } catch {
      savedId = null;
    }
    if (!savedId) return;
    const controller = new AbortController();
    fetch(`/api/assistant/airspace/snapshots/${encodeURIComponent(savedId)}`, {
      signal: controller.signal,
    })
      .then((res) => (res.ok ? res.json() : null))
      .then((snap: ConstraintSnapshotData | null) => {
        if (controller.signal.aborted || !snap) return;
        setActiveSnapshot(snap);
        setPlanningRegions(regionsFromSnapshot(snap));
      })
      .catch(() => {
        /* Offline or mocked browser tests keep empty initial state. */
      });
    return () => controller.abort();
  }, []);

  const flysafeOrigin = geoMission.origin?.point.join(",") ?? "";
  const flysafeDestination = geoMission.destination?.point.join(",") ?? "";
  const flysafePreserveRef = useRef<string | null>(null);
  flysafePreserveRef.current = activeSnapshot?.snapshot_id ?? null;
  const planningRegionsRef = useRef(planningRegions);
  planningRegionsRef.current = planningRegions;
  const applyAirspaceSnapshot = useCallback(
    (snap: ConstraintSnapshotData) => {
      const incoming = regionsFromSnapshot(snap);
      const keepShown =
        planningRegionsRef.current.length > 0 &&
        (snap.source_status === "unavailable" || incoming.length === 0);
      if (keepShown) {
        setActiveSnapshot((prev) =>
          prev
            ? {
                ...prev,
                failure_reason: snap.failure_reason || prev.failure_reason,
              }
            : prev,
        );
        return;
      }
      setActiveSnapshot(snap);
      setPlanningRegions(incoming);
      if (!incoming.length) return;
      setDemoVisible(false);
      setMapKind("world");
      setShowGeographic(true);
      setLayers((current) => ({ ...current, restrictions: true }));
      const focus = flysafeOverviewPoints(
        geoMission.origin?.point,
        geoMission.destination?.point,
        incoming,
      );
      if (focus.length) map.current?.overview(focus);
      try {
        localStorage.setItem(ACTIVE_SNAPSHOT_STORAGE_KEY, snap.snapshot_id);
      } catch {
        /* Ignore storage errors. */
      }
    },
    [geoMission.destination?.point, geoMission.origin?.point],
  );
  useEffect(() => {
    if (!flysafeOrigin || !flysafeDestination || realRouting.busy) return;
    const origin = flysafeOrigin.split(",").map(Number);
    const destination = flysafeDestination.split(",").map(Number);
    if (origin.length !== 2 || destination.length !== 2) return;
    const controller = new AbortController();
    const timer = window.setTimeout(() => {
      const parsedBuf = Number(realRouting.zoneBufferM);
      const zoneBufferM =
        Number.isFinite(parsedBuf) && parsedBuf >= 0 && parsedBuf <= 500
          ? parsedBuf
          : 0;
      void fetch("/api/assistant/airspace/flysafe", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "X-Aeris-Request": "1",
        },
        signal: controller.signal,
        body: JSON.stringify({
          origin,
          destination,
          zone_buffer_m: zoneBufferM,
          scheduled_for: realSchedule,
          preserve_snapshot_id: flysafePreserveRef.current,
        }),
      })
        .then((res) => (res.ok ? res.json() : null))
        .then((data: { snapshot?: ConstraintSnapshotData | null } | null) => {
          if (controller.signal.aborted || !data?.snapshot) return;
          applyAirspaceSnapshot(data.snapshot);
        })
        .catch(() => {
          /* Disabled, offline, or aborted. Do not invent zones. */
        });
    }, 600);
    return () => {
      window.clearTimeout(timer);
      controller.abort();
    };
  }, [
    flysafeOrigin,
    flysafeDestination,
    realRouting.busy,
    realRouting.zoneBufferM,
    realSchedule,
    applyAirspaceSnapshot,
  ]);

  useEffect(() => {
    let cancelled = false;
    const adopt = (data: {
      status?: string;
      note?: string;
      fetched_at?: string | null;
      zone_count?: number;
      incomplete?: boolean;
      features?: FeatureCollection;
    }) => {
      const features = data.features?.features;
      if (Array.isArray(features) && features.length && data.features) {
        setNationalFlysafe(data.features);
        setNationalFlysafeKey(
          `${data.fetched_at ?? ""}|${data.zone_count ?? features.length}|${data.incomplete ? 1 : 0}`,
        );
        setNationalFlysafeNote(data.note || "");
      } else if (
        data.note &&
        data.status !== "disabled" &&
        data.status !== "empty"
      ) {
        setNationalFlysafeNote(data.note);
      }
    };
    const headers = { "X-Aeris-Request": "1" };
    void fetch("/api/assistant/airspace/flysafe/national", { headers })
      .then((res) => (res.ok ? res.json() : null))
      .then((data) => {
        if (cancelled || !data) return;
        adopt(data);
        if (data.status === "disabled") return;
        return fetch("/api/assistant/airspace/flysafe/national", {
          method: "POST",
          headers: { ...headers, "Content-Type": "application/json" },
          body: JSON.stringify({ force: false }),
        });
      })
      .then((res) => (res && "ok" in res ? (res.ok ? res.json() : null) : null))
      .then((data) => {
        if (cancelled || !data) return;
        adopt(data);
      })
      .catch(() => {
        /* Keep whatever overlay is already on the map. */
      });
    return () => {
      cancelled = true;
    };
  }, []);

  useEffect(() => {
    const snap = realRouting.result?.constraint_snapshot;
    if (
      !snap ||
      (snap.source_status !== "manufacturer_reference" &&
        snap.source_status !== "unavailable")
    ) {
      return;
    }
    applyAirspaceSnapshot(snap);
  }, [realRouting.result, applyAirspaceSnapshot]);

  const syncAirspaceToServer = useCallback(
    async (
      regions: AirspaceRegion[],
      mode: "replace" | "known_empty" | "clear" = "replace",
    ): Promise<ConstraintSnapshotData | null> => {
      try {
        const parsedBuf = Number(realRouting.zoneBufferM);
        const zoneBufferM =
          Number.isFinite(parsedBuf) && parsedBuf >= 0 && parsedBuf <= 500
            ? parsedBuf
            : 0;
        const response = await fetch("/api/assistant/airspace/snapshot", {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            "X-Aeris-Request": "1",
          },
          body: JSON.stringify({
            mode,
            geojson: mode === "replace" ? geojsonFromRegions(regions) : null,
            zone_buffer_m: zoneBufferM,
            scheduled_for: realSchedule,
            set_active: true,
          }),
        });
        if (!response.ok) return null;
        const snap = (await response.json()) as ConstraintSnapshotData;
        setActiveSnapshot(snap);
        try {
          if (mode === "clear") {
            localStorage.removeItem(ACTIVE_SNAPSHOT_STORAGE_KEY);
          } else {
            localStorage.setItem(ACTIVE_SNAPSHOT_STORAGE_KEY, snap.snapshot_id);
          }
        } catch {
          /* Storage may be unavailable in private mode. */
        }
        return snap;
      } catch {
        return null;
      }
    },
    [realRouting.zoneBufferM, realSchedule],
  );

  const addCorridorSimulationZone = useCallback(async () => {
    if (!geoMission.origin || !geoMission.destination || corridorBusy) return;
    setCorridorBusy(true);
    try {
      const parsedBuf = Number(realRouting.zoneBufferM);
      const zoneBufferM =
        Number.isFinite(parsedBuf) && parsedBuf >= 0 && parsedBuf <= 500
          ? parsedBuf
          : 0;
      const waypoints = realRouting.route?.waypoints.map((p) => [p.x, p.y]);
      const response = await fetch(
        "/api/assistant/airspace/simulate-corridor",
        {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            "X-Aeris-Request": "1",
          },
          body: JSON.stringify({
            origin: geoMission.origin.point,
            destination: geoMission.destination.point,
            waypoints: waypoints && waypoints.length >= 2 ? waypoints : null,
            append: planningRegions.length > 0,
            zone_buffer_m: zoneBufferM,
            scheduled_for: realSchedule,
          }),
        },
      );
      const data = await response.json();
      if (!response.ok) {
        throw new Error(
          typeof data.detail === "string"
            ? data.detail
            : "无法生成演练禁飞区快照",
        );
      }
      const snap = data.snapshot as ConstraintSnapshotData;
      const nextRegions = regionsFromSnapshot(snap);
      setActiveSnapshot(snap);
      setPlanningRegions(nextRegions);
      setLayers((curr) => ({ ...curr, restrictions: true, routes: true }));
      try {
        localStorage.setItem(ACTIVE_SNAPSHOT_STORAGE_KEY, snap.snapshot_id);
      } catch {
        /* Ignore storage errors. */
      }
      const conflictCount = data.route_check?.conflicts?.length ?? 0;
      notify(
        conflictCount > 0
          ? `已加入演练限制区（快照 ${snap.snapshot_id}）：原路线检出 ${conflictCount} 处冲突（已标红），请点击重新规划`
          : `已加入演练限制区（快照 ${snap.snapshot_id}），请点击计算航线`,
      );
    } catch (err) {
      notify(err instanceof Error ? err.message : "演练禁飞区生成失败");
    } finally {
      setCorridorBusy(false);
    }
  }, [
    geoMission,
    corridorBusy,
    realRouting.zoneBufferM,
    realRouting.route,
    planningRegions.length,
    realSchedule,
    notify,
  ]);
  const realPlanningMode =
    !liveMode &&
    Boolean(
      autoRealRequest ||
        selectedIntakeId ||
        (geoMission.origin && geoMission.destination) ||
        realRouting.busy ||
        realRouting.result ||
        realRouting.error,
    );
  useEffect(() => {
    if (realPlanningMode) {
      setPlaying(false);
      setDemoVisible(false);
    }
  }, [realPlanningMode]);
  useEffect(() => {
    if (autoRealRequest)
      void realRouting.compute(
        autoRealRequest.mission,
        autoRealRequest.scheduledFor,
        autoRealRequest.payloadKg,
      );
  }, [autoRealRequest, realRouting.compute]);
  useEffect(() => {
    // Works in both standalone and embedded (portal) rendering: the intake link
    // always points at /airspace?intake=...
    const intakeId = new URLSearchParams(window.location.search).get("intake");
    if (!intakeId) return;
    const controller = new AbortController();
    fetch(`/api/assistant/intakes/${encodeURIComponent(intakeId)}`, {
      signal: controller.signal,
    })
      .then((response) => {
        if (!response.ok) throw new Error("工单读取失败");
        return response.json();
      })
      .then(
        (item: {
          intake_id?: string;
          origin?: { name?: string; point?: number[]; crs?: string };
          destination?: { name?: string; point?: number[]; crs?: string };
          scheduled_for?: string | null;
          payload_kg?: number | null;
          constraint_snapshot?: ConstraintSnapshotData | null;
          airspace_check?: AirspaceCheckData | null;
          route_history?: ArchivedRouteVersion[];
          real_route?: (StoredRealRoute & { reason?: string | null }) | null;
        }) => {
          const place = (value: typeof item.origin) =>
            value?.point?.length === 2 && value.crs === "EPSG:4326"
              ? {
                  name: value.name ?? "工单地点",
                  point: [value.point[0], value.point[1]] as [number, number],
                  source: "map_click" as const,
                  capturedAt: new Date().toISOString(),
                }
              : null;
          const origin = place(item.origin);
          const destination = place(item.destination);
          if (!origin || !destination) {
            notify("该工单地点还没有经纬度，请先在工单里地图选点");
            return;
          }
          setGeoMission({ origin, destination });
          setIntakeSelection({
            id: intakeId,
            points: JSON.stringify([origin.point, destination.point]),
          });
          setRealSchedule(item.scheduled_for ?? null);
          // Restore the intake's server-saved ConstraintSnapshot onto map & workspace
          // whenever the browser doesn't already hold a newer explicit workspace override.
          let existingPointer: string | null = null;
          try {
            existingPointer = localStorage.getItem(ACTIVE_SNAPSHOT_STORAGE_KEY);
          } catch {
            existingPointer = null;
          }
          if (
            item.constraint_snapshot &&
            item.constraint_snapshot.source_status !== "not_loaded" &&
            !existingPointer
          ) {
            setActiveSnapshot(item.constraint_snapshot);
            setPlanningRegions(regionsFromSnapshot(item.constraint_snapshot));
            try {
              localStorage.setItem(
                ACTIVE_SNAPSHOT_STORAGE_KEY,
                item.constraint_snapshot.snapshot_id,
              );
            } catch {
              /* Ignore storage errors. */
            }
          }
          setDemoVisible(false);
          setPlaying(false);
          setTerminalMap(false);
          setMapKind("world");
          setShowGeographic(true);
          setLayers((current) => ({
            ...current,
            routes: true,
            restrictions: true,
          }));
          // The map may still be initialising; retry once after it mounts.
          const focus = () =>
            map.current?.overview([origin.point, destination.point]);
          focus();
          window.setTimeout(focus, 900);

          const stored = item.real_route;
          if (
            stored?.status === "ok" &&
            realRouting.hydrate(
              stored,
              item.scheduled_for ?? null,
              item.payload_kg,
              { origin, destination },
              item.constraint_snapshot ?? null,
              item.airspace_check ?? null,
              item.route_history,
            )
          ) {
            setAutoRealRequest(null);
            notify("已载入工单和工单绑定的航线与空域约束快照");
            return;
          }
          if (stored?.status === "pending" && item.intake_id) {
            realRouting.observeProgress(
              (item as unknown as { planning_progress?: unknown })
                .planning_progress,
              true,
              controller.signal,
              item.intake_id,
            );
            notify("工单航线仍在后台计算，完成后会自动显示");
            let tries = 0;
            const timer = window.setInterval(() => {
              tries += 1;
              if (tries > 60) {
                window.clearInterval(timer);
                realRouting.stopObservingProgress(item.intake_id!);
                notify("后台航线仍未完成，可稍后刷新或点「计算真实避障航线」");
                return;
              }
              fetch(
                `/api/assistant/intakes/${encodeURIComponent(item.intake_id!)}`,
                {
                  signal: controller.signal,
                },
              )
                .then((response) => (response.ok ? response.json() : null))
                .then((latest) => {
                  const route = latest?.real_route;
                  if (
                    route &&
                    !realRouting.observeProgress(
                      latest.planning_progress,
                      route.status === "pending",
                      controller.signal,
                      item.intake_id!,
                    )
                  ) {
                    window.clearInterval(timer);
                    return;
                  }
                  if (route?.status === "ok") {
                    window.clearInterval(timer);
                    if (
                      latest.constraint_snapshot &&
                      latest.constraint_snapshot.source_status !== "not_loaded"
                    ) {
                      setActiveSnapshot(latest.constraint_snapshot);
                      setPlanningRegions(
                        regionsFromSnapshot(latest.constraint_snapshot),
                      );
                    }
                    realRouting.hydrate(
                      route,
                      latest.scheduled_for ?? null,
                      latest.payload_kg,
                      { origin, destination },
                      latest.constraint_snapshot ?? null,
                      latest.airspace_check ?? null,
                      latest.route_history,
                    );
                    notify("工单航线已计算完成");
                  } else if (
                    route?.status === "unavailable" ||
                    route?.status === "no_route"
                  ) {
                    window.clearInterval(timer);
                    notify("工单航线计算失败：" + (route.reason || "未知原因"));
                  }
                })
                .catch(() => undefined);
            }, 4000);
            controller.signal.addEventListener("abort", () =>
              window.clearInterval(timer),
            );
            return;
          }
          setAutoRealRequest({
            mission: { origin, destination },
            scheduledFor: item.scheduled_for ?? null,
            payloadKg: item.payload_kg ?? null,
          });
          notify("已载入工单起终点，正在获取真实建筑与道路并计算避障航线");
        },
      )
      .catch((error: unknown) => {
        if (controller.signal.aborted) return;
        notify(error instanceof Error ? error.message : "工单读取失败");
      });
    return () => controller.abort();
  }, [embedded, notify]);
  useEffect(() => {
    if (!embedded || initialLive) return;
    const query = new URLSearchParams(window.location.search);
    const taskId = query.get("task");
    const planId = query.get("planTask");
    if (!taskId && !planId) return;
    const controller = new AbortController();
    const path = planId
      ? `/api/planning/tasks/${encodeURIComponent(planId)}/routes`
      : `/api/dispatch/tasks/${encodeURIComponent(taskId!)}`;
    fetch(path, { signal: controller.signal })
      .then(async (response) => {
        if (!response.ok)
          throw new Error("任务航线读取失败，请返回任务详情核对");
        const data = await response.json();
        const route = planId ? data.at(-1) : data.result?.route;
        if (!route?.waypoints?.length)
          throw new Error("该任务尚无可展示的航线，请在任务详情查看处理原因");
        if (controller.signal.aborted) return;
        setTaskRoute({
          route_id: route.plan_version || "task-route",
          waypoints: route.waypoints.map((p: { x_m: number; y_m: number }) => [
            p.x_m,
            p.y_m,
          ]),
          navigation: (() => {
            try {
              const waypoints = route.waypoints as {
                x_m: number;
                y_m: number;
                alt_m?: number;
                alt_ref?: string;
              }[];
              const altitudeRef = waypoints[0].alt_ref;
              const sameRef = Boolean(
                altitudeRef &&
                  waypoints.every((p) => p.alt_ref === altitudeRef),
              );
              return {
                ...parseRoutes({
                  id: route.plan_version || "task-route",
                  title: "任务返回航线",
                  frame: "ENU",
                  altitude_ref: sameRef ? altitudeRef : null,
                  source: "本地任务API · 合成场景",
                  is_simulated: true,
                  task_id: taskId || planId,
                  plan_version: route.plan_version ?? null,
                  waypoints: waypoints.map((p) => ({
                    x: p.x_m,
                    y: p.y_m,
                    altitude: sameRef ? p.alt_m : null,
                  })),
                })[0],
                display_anchor: "demo" as const,
              };
            } catch {
              return undefined;
            }
          })(),
        });
        if (taskId) {
          setDispatchTaskId(taskId);
          localStorage.setItem("aeris-local-task", taskId);
        }
        setLayers((l) => ({ ...l, routes: true }));
        setDemoVisible(true);
        setPlaying(false);
      })
      .catch((error) => {
        if (!controller.signal.aborted)
          notify(error instanceof Error ? error.message : "无法加载任务航线");
      });
    return () => controller.abort();
  }, [embedded, initialLive, notify]);
  const addEvent = useCallback(
    (title: string, detail: string, type: EventItem["type"] = "info") =>
      setEvents((e) =>
        [
          { id: crypto.randomUUID(), time: time(), title, detail, type },
          ...e,
        ].slice(0, 100),
      ),
    [],
  );
  const togglePanel = useCallback(
    (key: PanelId) => setPanels((p) => ({ ...p, [key]: !p[key] })),
    [],
  );
  const navigationRoutes = useMemo(
    () => [
      ...(realRouting.route ? [realRouting.route] : []),
      ...(taskRoute
        ? [
            taskRoute.navigation ??
              xyRoute(
                taskRoute.route_id,
                "任务航线几何预览",
                taskRoute.waypoints,
                "任务API · 高度/任务标识待核对",
              ),
          ]
        : []),
      ...(assistantPreview
        ? [
            xyRoute(
              assistantPreview.route_id,
              "助手几何预览",
              assistantPreview.waypoints,
              assistantPreview.source,
            ),
          ]
        : []),
    ],
    [taskRoute, assistantPreview, realRouting.route],
  );
  const nav = useNavigation({
    onRealCandidates: (route) => {
      const firstPt: LngLat = [route.waypoints[0].x, route.waypoints[0].y];
      const lastPt: LngLat = [
        route.waypoints[route.waypoints.length - 1].x,
        route.waypoints[route.waypoints.length - 1].y,
      ];
      const sameEndpoints =
        geoMission.origin &&
        geoMission.destination &&
        Math.hypot(
          geoMission.origin.point[0] - firstPt[0],
          geoMission.origin.point[1] - firstPt[1],
        ) < 1e-5 &&
        Math.hypot(
          geoMission.destination.point[0] - lastPt[0],
          geoMission.destination.point[1] - lastPt[1],
        ) < 1e-5;
      const place = (p: (typeof route.waypoints)[number]): GeoPlace => ({
        name: p.label,
        point: [p.x, p.y],
        source: "coordinates",
        capturedAt: new Date().toISOString(),
      });
      const mission = sameEndpoints
        ? geoMission
        : {
            origin: place(route.waypoints[0]),
            destination: place(route.waypoints[route.waypoints.length - 1]),
          };
      if (!sameEndpoints) setGeoMission(mission);
      setAutoRealRequest({ mission, scheduledFor: realSchedule });
      notify("正在按当前路线起终点与服务端约束快照重新规划");
    },
    regions: planningRegions,
    setRegions: setPlanningRegions,
    activeSnapshot,
    onSyncAirspace: syncAirspaceToServer,
    liveMode,
    liveFrame,
    liveStatus,
    history: liveHistory,
    progress,
    rehearsal: flight.profile
      ? {
          routeId: flight.profile.route_id,
          fraction: flight.fraction,
          remaining: flight.profile.duration_s - flight.seconds,
        }
      : null,
    external: navigationRoutes,
    terrain,
    notify,
    onEvent: addEvent,
    readOnly,
    onActivate: () => {
      setTerminalMap(false);
      setMapKind("world");
      setLocationOpen(false);
      setWeatherOpen(false);
      setShowLayers(false);
      setDemoVisible(false);
      setLayers((v) => ({ ...v, routes: true }));
    },
  });
  const navigationActive =
    (nav.open || nav.enabled) && nav.route?.id !== "demo-scene";
  const activePlanningRoute = navigationActive
    ? nav.route
    : (navigationRoutes[0] ?? null);
  const planningContext =
    !liveMode &&
    (realPlanningMode ||
      !!assistantPreview ||
      !!taskRoute ||
      !!navigationActive);
  const planningFrame = activePlanningRoute?.frame ?? "WGS84";
  const contextIntakeId =
    activePlanningRoute?.id === realRouting.route?.id ? selectedIntakeId : null;
  const flightVisible =
    !liveMode &&
    mapKind === "world" &&
    !showTerminal &&
    !!flight.profile &&
    activePlanningRoute?.id === realRouting.route?.id;
  const [focusedRoutePoint, setFocusedRoutePoint] =
    useState<RoutePointFocus | null>(null);
  const [inspectedPlanningPhase, setInspectedPlanningPhase] = useState<
    string | null
  >(null);
  useEffect(
    () => setInspectedPlanningPhase(null),
    [
      realRouting.result,
      realRouting.busy,
      activePlanningRoute?.id,
      activeSnapshot?.digest,
    ],
  );
  useEffect(() => {
    if (realRouting.busy) {
      flight.setPlaying(false);
      nav.setFollow(false);
    }
  }, [realRouting.busy, flight.setPlaying, nav.setFollow]);
  const planningMapFocus = useMemo(() => {
    if (liveMode) return null;
    const steps = realRouting.planningProgress.length
      ? realRouting.planningProgress
      : (realRouting.result?.planning_progress ?? []);
    const phase = realRouting.busy ? steps.at(-1)?.key : inspectedPlanningPhase;
    if (!phase) return null;
    const step = steps.find((s) => s.key === phase);
    if (!step) return null;
    return {
      phase,
      conflicts: realRouting.busy
        ? []
        : extractConflictSegments(
            realRouting.route?.waypoints.map((p) => [p.x, p.y]) ?? [],
            realRouting.result?.airspace_check,
          ),
      busy: realRouting.busy,
      detail: step.detail,
      snapshot: realRouting.busy
        ? realRouting.planningSnapshot
        : (realRouting.result?.constraint_snapshot ?? null),
      samples: realRouting.busy
        ? []
        : (realRouting.result?.weather.samples ?? [])
            .filter((s) => s.point && validLngLat(s.point))
            .map((s) => ({
              point: s.point!,
              status: s.status,
              wind: s.values.wind_direction_10m,
            })),
    };
  }, [
    realRouting.planningProgress,
    realRouting.result,
    realRouting.planningSnapshot,
    realRouting.busy,
    inspectedPlanningPhase,
    realRouting.route,
    liveMode,
  ]);
  useEffect(
    () => setFocusedRoutePoint(null),
    [flight.profile, liveMode, activePlanningRoute?.id],
  );
  const canFocusRoutePoint = (target: RoutePointFocus) =>
    !!(
      !liveMode &&
      flight.profile &&
      activePlanningRoute?.id === realRouting.route?.id &&
      target.route_id === flight.profile.route_id &&
      target.inspection_digest === flight.profile.inspection_digest &&
      target.waypoint >= 1 &&
      target.waypoint <= flight.profile.waypoint_times.length
    );
  const routeEvidence = useMemo<RouteEvidenceOverlay | null>(() => {
    const profile = flight.profile;
    if (
      !focusedRoutePoint ||
      !profile ||
      liveMode ||
      focusedRoutePoint.route_id !== profile.route_id ||
      focusedRoutePoint.inspection_digest !== profile.inspection_digest ||
      activePlanningRoute?.id !== realRouting.route?.id
    )
      return null;
    const index = focusedRoutePoint.waypoint - 1;
    const point = profile.waypoint_times[index];
    if (!point) return null;
    const turn = profile.turns.find(
      (t) => t.waypoint === focusedRoutePoint.waypoint,
    );
    const before = turn ? turn.before_waypoint - 1 : Math.max(0, index - 1);
    const after = turn
      ? turn.after_waypoint - 1
      : Math.min(profile.waypoint_times.length - 1, index + 1);
    return {
      waypoint: point.waypoint,
      point: point.point,
      path: profile.waypoint_times.slice(before, after + 1).map((p) => p.point),
      shortcut: turn
        ? [
            profile.waypoint_times[before].point,
            profile.waypoint_times[after].point,
          ]
        : null,
      buildings: {
        type: "FeatureCollection",
        features: (profile.building_features ?? []).filter((f) =>
          turn?.building_ids.includes(String(f.properties?.id)),
        ),
      },
      reason: turn?.reason ?? "航点时序定位；此点没有单独的转向依据。",
      source:
        profile.building_basis?.status === "ok"
          ? `建筑快照 ${profile.building_basis.scene_id} · ${profile.building_basis.fetched_at ?? ""}`
          : (profile.building_basis?.reason ?? "建筑依据未核实"),
    };
  }, [
    focusedRoutePoint,
    flight.profile,
    liveMode,
    activePlanningRoute?.id,
    realRouting.route?.id,
  ]);
  useEffect(() => {
    if (routeEvidence && mapKind === "world" && !showTerminal)
      map.current?.overview(routeEvidence.path);
  }, [routeEvidence, mapKind, showTerminal, mode]);
  useEffect(() => {
    if (!flightVisible) flight.setPlaying(false);
  }, [flightVisible, flight.setPlaying]);
  const displayedReview =
    reviewRoute ?? (!liveMode && !planningContext ? baselineReview : null);
  useEffect(() => {
    if (
      !nav.enabled ||
      !nav.follow ||
      !nav.overlay.aircraft ||
      showLocalTrack ||
      showTerminal ||
      mapKind !== "world" ||
      locationOpen
    )
      return;
    const zoom = nav.nearAction
      ? 16.6
      : nav.guidance && nav.guidance.remaining < 300
        ? 16
        : nav.guidance && nav.guidance.along < 100
          ? 16
          : 14.9;
    map.current?.navigate(
      nav.overlay.aircraft,
      zoom,
      mode === "3d" ? (nav.overlay.heading ?? 0) : 0,
      mode === "3d" ? 55 : 0,
    );
  }, [
    nav.enabled,
    nav.follow,
    nav.overlay.aircraft,
    nav.nearAction,
    nav.guidance?.nextIndex,
    mode,
    showLocalTrack,
    showTerminal,
    mapKind,
    locationOpen,
  ]);
  useEffect(() => {
    nav.setFollow(false);
  }, [locationOpen, weatherLayer, mapKind, showTerminal]);
  useEffect(() => {
    if (
      nav.enabled &&
      (mapKind === "terrain" || mapKind === "shenzhen" || showTerminal)
    ) {
      nav.setEnabled(false);
      nav.setFollow(false);
      notify(
        mapKind === "shenzhen"
          ? "已暂停导航参考；深圳三维是艺术场景，不是当前 WGS84 航线，飞控任务未受影响"
          : "已暂停导航参考；地形实验和终端视图保留原场景，飞控任务未受影响",
      );
    }
  }, [nav.enabled, mapKind, showTerminal]);
  const navigationOverview = () => {
    nav.setFollow(false);
    const points = [...nav.overlay.active, ...nav.overlay.comparison];
    if (points.length && !showLocalTrack) {
      map.current?.overview(points);
      notify("已显示参考航线全览");
    } else notify("局部ENU航线未做地理标定，请在局部轨迹与导航数据中查看");
  };
  const selectPlace = useCallback((place: GeoPlace) => {
    setSelectedPlace(place);
    setCoordinate(place.point);
    setLocationOpen(true);
    setAssistantFocus("");
    map.current?.flyTo(place.point);
  }, []);
  useEffect(() => {
    try {
      localStorage.setItem("aeris-geo-mission-v1", JSON.stringify(geoMission));
    } catch {
      /* Export still available. */
    }
  }, [geoMission]);
  useEffect(() => {
    try {
      localStorage.setItem("aeris-motion", motionReduced ? "reduced" : "full");
    } catch {
      /* Optional preference. */
    }
  }, [motionReduced]);
  const applyTerrain = useCallback(
    (patch: TerrainPatch) => {
      try {
        if (!map.current) throw new Error("地图尚未就绪");
        const result = map.current.applyTerrain(patch);
        revision.current = result.revision;
        setTerrain(result);
        if (result.count)
          addEvent(
            "识别到地形高程变化",
            `${result.count} 个网格超过2 m阈值 · 最大 Δ ${result.maxDelta.toFixed(1)} m · ${result.source}`,
            "warning",
          );
        else
          addEvent("地形增量已更新", `版本 ${result.revision} · 未超过2 m阈值`);
        notify(
          result.count
            ? `已定位 ${result.count} 个变化网格`
            : "地形更新完成，无显著变化",
        );
      } catch (error) {
        notify(error instanceof Error ? error.message : "地形数据处理失败");
      }
    },
    [addEvent, notify],
  );
  const simulateTerrain = useCallback(
    () => applyTerrain(demoPatch(revision.current + 1)),
    [applyTerrain],
  );
  useEffect(() => {
    const timer = setInterval(() => setClock(time()), 1000);
    return () => clearInterval(timer);
  }, []);
  useEffect(() => {
    if (!toast) return;
    const timer = setTimeout(() => setToast(""), 3600);
    return () => clearTimeout(timer);
  }, [toast]);
  useEffect(() => {
    try {
      localStorage.setItem(
        "aeris-console-v1",
        JSON.stringify({ panels, mode }),
      );
    } catch {
      /* Private mode may disable persistence. */
    }
  }, [panels, mode]);
  useEffect(() => {
    try {
      localStorage.setItem("aeris-drafts-v1", JSON.stringify(drafts));
    } catch {
      /* Snapshot export remains available when storage is disabled. */
    }
  }, [drafts]);
  useEffect(() => {
    if (!playing || !terrainAuto || !ready) return;
    const timer = setInterval(simulateTerrain, 8000);
    return () => clearInterval(timer);
  }, [playing, terrainAuto, ready, simulateTerrain]);
  useEffect(() => () => socket.current?.close(), []);
  useEffect(() => {
    if (!drawer) return;
    const previous = document.activeElement as HTMLElement | null;
    const frame = requestAnimationFrame(() =>
      dialog.current
        ?.querySelector<HTMLElement>("button,input,select")
        ?.focus(),
    );
    const trapFocus = (event: KeyboardEvent) => {
      if (event.key !== "Tab") return;
      const elements = [
        ...(dialog.current?.querySelectorAll<HTMLElement>(
          "button:not(:disabled),input:not(:disabled),select:not(:disabled),a[href]",
        ) || []),
      ].filter((e) => !e.hidden && e.offsetParent !== null);
      const first = elements[0],
        last = elements[elements.length - 1];
      if (event.shiftKey && document.activeElement === first) {
        event.preventDefault();
        last?.focus();
      } else if (!event.shiftKey && document.activeElement === last) {
        event.preventDefault();
        first?.focus();
      }
    };
    document.addEventListener("keydown", trapFocus);
    const siblings = [
      ...document.querySelectorAll<HTMLElement>(
        ".topbar,.rail,.main,.assistant-panel,.assistant-launcher",
      ),
    ];
    siblings.forEach((element) => {
      element.inert = true;
    });
    return () => {
      cancelAnimationFrame(frame);
      siblings.forEach((element) => {
        element.inert = false;
      });
      document.removeEventListener("keydown", trapFocus);
      previous?.focus();
    };
  }, [drawer]);
  useEffect(() => {
    const keydown = (event: KeyboardEvent) => {
      if (event.key === "Escape") {
        setDrawer(null);
        setShowLayers(false);
        setFocus(false);
        setAssistantOpen(false);
      }
      if (
        drawer ||
        (event.target as HTMLElement).closest("input,textarea,select") ||
        event.metaKey ||
        event.ctrlKey ||
        event.altKey
      )
        return;
      if (event.key.toLowerCase() === "f") setFocus((v) => !v);
      if (event.key.toLowerCase() === "a" && !readOnly)
        setAssistantOpen((v) => !v);
      if (event.key.toLowerCase() === "l") {
        setMapKind("world");
        setLocationOpen((v) => !v);
      }
      if (event.key === "?") setOnboarding((v) => !v);
      if (event.key.toLowerCase() === "v") {
        setTerminalMap(false);
        setMode((v) => (v === "3d" ? "2d" : "3d"));
      }
      if (event.code === "Space") {
        if ((event.target as HTMLElement).closest("button")) return;
        event.preventDefault();
        if (flightVisible && flight.profile) {
          flight.setSeconds((v) => (v >= flight.profile!.duration_s ? 0 : v));
          flight.setPlaying((v) => !v);
        } else if (!planningContext) setPlaying((v) => !v);
      }
      if (["1", "2", "3", "4", "5"].includes(event.key))
        togglePanel(
          (
            [
              "mission",
              "instruments",
              "analysis",
              "events",
              "perception",
            ] as PanelId[]
          )[Number(event.key) - 1],
        );
    };
    window.addEventListener("keydown", keydown);
    return () => window.removeEventListener("keydown", keydown);
  }, [
    togglePanel,
    drawer,
    readOnly,
    flightVisible,
    flight.profile,
    planningContext,
    flight.setSeconds,
    flight.setPlaying,
  ]);

  const exportSnapshot = () => {
    const body = {
      schema_version: "aeris-ui-0.1",
      exported_at: new Date().toISOString(),
      provenance: {
        is_simulated: liveMode
          ? (liveFrame?.is_simulated ?? null)
          : planningContext
            ? (activePlanningRoute?.is_simulated ?? null)
            : true,
        source: liveMode
          ? (liveFrame?.source ?? null)
          : planningContext
            ? (activePlanningRoute?.source ?? "planning")
            : "frontend demo",
        captured_at: liveMode ? (liveFrame?.captured_at ?? null) : null,
        telemetry_mode: liveMode
          ? "live"
          : planningContext
            ? "planning"
            : "demo",
        telemetry_status: liveMode ? liveStatus : null,
      },
      active_route: activePlanningRoute,
      telemetry: planningContext && !liveMode ? null : readings,
      terrain: planningContext || liveMode ? null : terrain,
      events: planningContext && !liveMode ? [] : events,
      progress: liveMode || planningContext ? null : progress,
      drafts,
      geographic_mission: {
        crs: "EPSG:4326",
        ...geoMission,
        intake_id: selectedIntakeId,
        route_status: realRouting.busy
          ? "pending"
          : realRouting.route
            ? "planned"
            : realRouting.error
              ? "unavailable"
              : "not_planned",
        route_version: realRouting.routeVersion,
        route: realRouting.route,
        rehearsal: flightVisible
          ? {
              route_id: flight.profile?.route_id,
              elapsed_s: flight.seconds,
              at: flight.at,
              point: flight.position,
              distance_fraction: flight.fraction,
              timing_source: flight.profile?.timing_source,
              is_simulated: true,
            }
          : null,
        constraint_snapshot:
          realRouting.result?.constraint_snapshot ?? activeSnapshot ?? null,
        airspace_check: realRouting.snapshotStale
          ? realRouting.liveRecheck
          : (realRouting.result?.airspace_check ?? null),
        snapshot_stale: realRouting.snapshotStale,
        previous_version: realRouting.previousComparison,
        scene_id: realRouting.result?.scene_id ?? null,
        planning_result: realRouting.result,
        scene: realRouting.scene,
        basemap: mapStatus,
        demo_anchor_is_georeferenced: false,
      },
      comparison: reviewRoute
        ? {
            id: reviewRoute.id,
            source: reviewRoute.source,
            is_simulated: true,
            captured_at: reviewRoute.captured_at,
          }
        : null,
    };
    const url = URL.createObjectURL(
      new Blob([JSON.stringify(body, null, 2)], { type: "application/json" }),
    );
    const anchor = document.createElement("a");
    anchor.href = url;
    anchor.download = `aeris-${liveMode ? "TELEMETRY" : "DEMO"}-${Date.now()}.json`;
    document.body.append(anchor);
    anchor.click();
    anchor.remove();
    // Give the browser time to start the download before releasing its source.
    window.setTimeout(() => URL.revokeObjectURL(url), 30_000);
    notify(
      liveMode
        ? "已导出遥测快照，含采样时间和来源"
        : "已导出演示快照，含数据来源标识",
    );
  };
  const connectTerrain = () => {
    if (socket.current) {
      socket.current.close();
      socket.current = null;
      setSocketState("offline");
      return;
    }
    try {
      const url = new URL(socketUrl);
      if (
        !["ws:", "wss:"].includes(url.protocol) ||
        (url.protocol === "ws:" &&
          !["localhost", "127.0.0.1", "[::1]"].includes(url.hostname)) ||
        url.username ||
        url.password
      )
        throw new Error("远程地形流请使用 wss://，本机可用 ws://");
      setTerrainAuto(false);
      setSocketState("connecting");
      const ws = new WebSocket(url);
      socket.current = ws;
      ws.onopen = () => {
        setSocketState("online");
        addEvent(
          "地形数据流已连接",
          "等待 terrain.patch 数据；飞行仪表仍为演示数据",
        );
      };
      ws.onmessage = (event) => {
        try {
          if (typeof event.data !== "string" || event.data.length > 1000000)
            throw new Error();
          const data = JSON.parse(event.data);
          if (data.type !== "terrain.patch") throw new Error();
          applyTerrain(data.patch);
        } catch {
          notify("已忽略不合法的地形数据消息");
        }
      };
      ws.onerror = () => notify("地形流连接失败，请检查地址和服务状态");
      ws.onclose = () => {
        if (socket.current === ws) {
          socket.current = null;
          setSocketState("offline");
        }
      };
    } catch (error) {
      notify(error instanceof Error ? error.message : "连接失败");
      setSocketState("offline");
    }
  };

  const saveAssistantDraft = (draft: AssistantDraft) => {
    if (!draft.origin || !draft.destination || draft.payload_kg === null)
      return false;
    const value: TaskDraft = {
      name: draft.name,
      payload: String(draft.payload_kg),
      origin: draft.origin,
      destination: draft.destination,
      priority: draft.priority === "P1" ? "P1 · 应急" : "P2 · 常规",
    };
    if (drafts.length >= 100) {
      notify("任务草稿已达100条，请先导出整理");
      return false;
    }
    if (drafts.some((d) => JSON.stringify(d) === JSON.stringify(value))) {
      notify("任务空间已有相同草稿");
      return true;
    }
    setDrafts((previous) => [...previous, value]);
    notify("已确认保存到任务空间，尚未下发");
    return true;
  };

  return (
    <div
      data-console-mode={liveMode ? "telemetry" : "airspace"}
      className={`app ${nav.enabled && nav.open ? "navigation-active" : ""} ${embedded ? "console-embedded" : ""} ${readOnly ? "console-readonly" : ""} ${focus ? "focus-mode" : ""} ${playing ? "" : "paused"} ${assistantOpen ? "assistant-open" : ""} ${motionReduced ? "motion-reduced" : ""} ${locationOpen ? "locating" : ""}`}
    >
      <header className="topbar">
        <a className="brand" href="#" aria-label="AERIS 低空智能调度台">
          <span className="brand-mark">
            <Orbit size={25} />
          </span>
          <span>
            AERIS<span className="brand-period">.</span>
            <small>低空智能调度</small>
          </span>
        </a>
        <div className="top-divider" />
        <nav className="top-nav" aria-label="主导航">
          <button className="active" onClick={() => setDrawer(null)}>
            态势总览
          </button>
          <button onClick={() => setDrawer("tasks")}>
            任务空间<span>{String(1 + drafts.length).padStart(2, "0")}</span>
          </button>
          <button onClick={() => setDrawer("events")}>飞行记录</button>
        </nav>
        <div className="top-right">
          <button
            className="environment"
            aria-label="实时遥测"
            aria-pressed={liveMode}
            title={liveMode ? "切换到演示回放" : "切换到 M4 实时遥测"}
            onClick={() => {
              if (!liveMode) setMapKind("world");
              setLiveMode(!liveMode);
            }}
          >
            <span className="status-dot" />{" "}
            {liveMode
              ? "LIVE"
              : planningContext
                ? `${planningFrame} 规划`
                : "DEMO"}{" "}
            <span className="environment-label">
              {liveMode
                ? "实时遥测"
                : planningContext
                  ? "几何参考"
                  : "演示数据"}
            </span>
          </button>
          <time className="clock">
            {clock}
            <small>UTC+8</small>
          </time>
          <span className="top-divider" />
          <IconButton label="通知与事件" onClick={() => setDrawer("events")}>
            <Bell size={17} />
            <i className="notification-dot" />
          </IconButton>
          <button
            className="avatar"
            title="flora-0627 · 本地演示工作区"
            onClick={() => setDrawer("settings")}
          >
            F
          </button>
        </div>
      </header>

      <aside className="rail" aria-label="工具栏">
        <div className="rail-top">
          <IconButton
            label="态势总览"
            active
            onClick={() => {
              setDrawer(null);
              setFocus(false);
            }}
          >
            <LayoutDashboard size={20} />
          </IconButton>
          <IconButton
            label="任务空间"
            active={drawer === "tasks"}
            onClick={() => setDrawer("tasks")}
          >
            <Route size={20} />
          </IconButton>
          <IconButton
            label="地形数据设置"
            active={drawer === "settings"}
            onClick={() => setDrawer("settings")}
          >
            <Layers3 size={20} />
          </IconButton>
          <IconButton
            label="飞行事件"
            active={drawer === "events"}
            onClick={() => setDrawer("events")}
          >
            <Activity size={20} />
          </IconButton>
          <span className="rail-line" />
          <span className="assistant-rail-button">
            <IconButton
              label="调度助手 A"
              active={assistantOpen}
              onClick={() => setAssistantOpen((v) => !v)}
            >
              <Sparkles size={20} />
            </IconButton>
          </span>
          <IconButton
            label="组件管理"
            active={drawer === "panels"}
            onClick={() => setDrawer("panels")}
          >
            <SlidersHorizontal size={20} />
          </IconButton>
        </div>
        <div className="rail-bottom">
          <IconButton label="快捷键与说明" onClick={() => setDrawer("help")}>
            <CircleHelp size={19} />
          </IconButton>
          <IconButton label="设置" onClick={() => setDrawer("settings")}>
            <Settings2 size={19} />
          </IconButton>
          <span className="rail-version">V.01</span>
        </div>
      </aside>

      <main className="main">
        {readOnly && (
          <div className="read-only-banner">
            当前为观察员视图，可以查看态势与遥测；创建、规划和执行权限由管理员分配。
          </div>
        )}
        <div className="page-heading">
          <div>
            <div className="eyebrow">
              <span /> {initialLive ? "运行监测" : "空域工作台"}
            </div>
            <h1>{initialLive ? "设备与遥测" : "空域态势"}</h1>
          </div>
          <div className="heading-actions">
            <button
              className="button subtle"
              onClick={() => setDrawer("panels")}
            >
              <SlidersHorizontal size={14} /> 组件管理 <kbd>1–5</kbd>
            </button>
            <button
              className="button subtle export-button"
              onClick={exportSnapshot}
            >
              <ArrowDownToLine size={14} /> 导出快照
            </button>
            {!readOnly && (
              <button
                className="button primary new-task-button"
                onClick={() => setDrawer("new")}
              >
                <Plus size={16} /> 新建任务
              </button>
            )}
            <button
              className="button subtle"
              hidden={readOnly}
              onClick={() => setDrawer("dispatch")}
            >
              <Link2 size={15} /> 本地任务联调
            </button>
            {liveMode && !focus && (
              <a
                className="button subtle telemetry-details-link"
                href="#live-telemetry-details"
              >
                <Activity size={14} /> 遥测明细与趋势{" "}
                <ArrowDownRight size={12} />
              </a>
            )}
          </div>
        </div>

        {planningContext ? (
          <section className="summary-strip" aria-label="规划航线状态概览">
            <div className="summary-current">
              <div>
                <strong>{planningFrame} 航线参考</strong>
                <small>
                  {activePlanningRoute?.source ?? "等待生成规划路线"}
                </small>
              </div>
            </div>
            <div className="summary-item">
              <span>航线长度</span>
              <strong>
                {activePlanningRoute
                  ? `${(routeMetrics(activePlanningRoute).length / 1000).toFixed(2)} km`
                  : "未生成"}
              </strong>
            </div>
            <div className="summary-item">
              <span>坐标基准</span>
              <strong>
                {planningFrame === "ENU" ? "局部仿真坐标" : "WGS84 经纬度"}
              </strong>
            </div>
            <div className="summary-item">
              <span>航路预报</span>
              <strong>
                {realRouting.result?.weather.status === "ok"
                  ? "已获取"
                  : "未完整获取"}
              </strong>
            </div>
            <div className="summary-safe">
              <div>
                真实飞行未判定<small>空域及实机参数待核对</small>
              </div>
            </div>
          </section>
        ) : (
          <section className="summary-strip" aria-label="任务状态概览">
            <div className="summary-current">
              <span className="tiny-drone">
                <Drone size={21} />
              </span>
              <div>
                <strong>
                  {liveMode ? liveSource : "AER-01"}{" "}
                  <span>
                    {liveMode
                      ? liveFrame?.is_simulated
                        ? "仿真遥测"
                        : "遥测"
                      : "四旋翼 · 仿真机"}
                  </span>
                </strong>
                <small>
                  {(!liveMode || liveStatus === "live") && (
                    <span className="status-dot" />
                  )}{" "}
                  {liveMode
                    ? liveStatusText
                    : playing
                      ? "演示巡航中"
                      : "演示已暂停"}{" "}
                  <span className="muted">
                    /{" "}
                    {liveMode
                      ? (liveFrame?.flight_mode ?? "—")
                      : "AUTO.MISSION"}
                  </span>
                </small>
              </div>
            </div>
            <div className="summary-item">
              <span>
                {liveMode
                  ? "电量 / 电压"
                  : planningContext
                    ? "AI 工单"
                    : "任务编号"}
              </span>
              <strong>
                {liveMode ? (
                  <>
                    {metric(liveFrame?.battery)}
                    <small>%</small>
                    <small> / {metric(liveFrame?.voltage)} V</small>
                  </>
                ) : planningContext ? (
                  <>
                    {geoMission.origin?.name ?? "起点"} →{" "}
                    {geoMission.destination?.name ?? "终点"} <i>AI 工单</i>
                  </>
                ) : (
                  <>
                    T-S1-01 <i>BASELINE</i>
                  </>
                )}
              </strong>
            </div>
            <div className="summary-item">
              <span>
                {liveMode ? "地速" : planningContext ? "真实航线" : "航程进度"}
              </span>
              <strong>
                {liveMode ? (
                  <>
                    {metric(liveFrame?.speed)} <small>m/s</small>
                  </>
                ) : planningContext ? (
                  <>
                    {realRouting.route?.waypoints.length ?? 0}{" "}
                    <small>航点</small>
                  </>
                ) : (
                  <>
                    {(progress * 3.67).toFixed(2)} <small>/ 3.67 km</small>
                  </>
                )}
              </strong>
            </div>
            <div className="summary-item">
              <span>
                {liveMode ? (
                  "俯仰 / 横滚"
                ) : (
                  <>
                    剩余航时 <small>示例</small>
                  </>
                )}
              </span>
              <strong>
                {liveMode ? (
                  <>
                    {metric(liveFrame?.pitch)}° <small>/</small>{" "}
                    {metric(liveFrame?.roll)}°
                  </>
                ) : (
                  <>
                    08<span className="colon">:</span>42 <small>min</small>
                  </>
                )}
              </strong>
            </div>
            <div className="summary-item link-summary">
              <span>{liveMode ? "遥测状态" : "云边链路"}</span>
              <strong>
                <Radio size={14} />{" "}
                {liveMode ? (
                  liveStatusText
                ) : (
                  <>
                    演示连接 <small>{t.rtt} ms</small>
                  </>
                )}
              </strong>
            </div>
            <div className="summary-safe">
              <ShieldCheck size={16} />
              <div>
                备降约束可视化<small>示例数据 · 未作安全判定</small>
              </div>
            </div>
          </section>
        )}

        <div
          className={`workspace ${panels.instruments && !focus && !planningContext ? "" : "no-instruments"} ${planningContext ? "real-planning" : ""}`}
        >
          <section className="map-panel panel" aria-label="地图与航线">
            <div className="map-toolbar">
              <div className="map-title">
                <span className="live-dot" />
                <strong>{showLocalTrack ? "局部轨迹" : "空域态势"}</strong>
                <span className="map-breadcrumb">
                  {showTerminal
                    ? "LOCAL ENU / ASCII"
                    : showLocalTrack
                      ? (position?.frame ?? "局部定位")
                      : mapKind === "shenzhen"
                        ? "深圳湾艺术场景 / 非测绘坐标"
                        : mapKind === "world"
                          ? basemap === "satellite"
                            ? "ESRI WORLD IMAGERY / WGS84"
                            : "CARTO POSITRON / WGS84"
                          : "地形实验 / ENU · 3 × 3 km"}
                </span>
              </div>
              <div className="map-toolbar-actions">
                <button
                  className={`map-surface-toggle ${nav.open ? "selected" : ""}`}
                  aria-label="飞行导航"
                  aria-expanded={nav.open}
                  onClick={() => nav.setOpen((v) => !v)}
                >
                  <Navigation size={14} />
                  <span>导航</span>
                </button>
                <button
                  className={`map-wind-button map-locate-button${weatherLayer === "wind" && weatherMapVisible ? " selected" : ""}`}
                  aria-label="风场"
                  aria-pressed={weatherLayer === "wind" && weatherMapVisible}
                  title={
                    weatherLayer === "wind" && weatherMapVisible && windView
                      ? "关闭风场"
                      : "查看区域风场"
                  }
                  onClick={() =>
                    selectWeatherLayer(
                      weatherLayer === "wind" && weatherMapVisible && windView
                        ? "off"
                        : "wind",
                    )
                  }
                >
                  <Wind size={13} /> <span>风场</span>
                </button>
                <button
                  className={`map-locate-button ${locationOpen ? "selected" : ""}`}
                  aria-label="地点定位 L"
                  onClick={() => {
                    setMapKind("world");
                    setLocationOpen((v) => !v);
                  }}
                  title="地点定位 L"
                >
                  <MapPin size={13} />
                  <span>地点定位</span>
                </button>
                {mapKind === "world" && !showLocalTrack && (
                  <button
                    className={`map-surface-toggle basemap-toggle ${
                      basemap === "satellite" ? "selected" : ""
                    }`}
                    aria-pressed={basemap === "satellite"}
                    aria-label="切换卫星实景底图"
                    title="主题底图 / 卫星实景（Esri World Imagery，免 key）"
                    onClick={() =>
                      setBasemap((value) =>
                        value === "satellite" ? "dark" : "satellite",
                      )
                    }
                  >
                    {basemap === "satellite" ? (
                      <Satellite size={13} />
                    ) : (
                      <Map size={13} />
                    )}
                    <span>
                      {basemap === "satellite" ? "卫星实景" : "日间街道"}
                    </span>
                  </button>
                )}
                {localTrackAvailable && !locationOpen && (
                  <button
                    className="map-surface-toggle live-map-toggle"
                    onClick={() => {
                      setShowGeographic((value) => !value);
                      setReady(false);
                      setMapError("");
                    }}
                  >
                    {showLocalTrack ? (
                      <Globe2 size={13} />
                    ) : (
                      <Compass size={13} />
                    )}
                    {showLocalTrack ? "真实底图" : "局部轨迹"}
                  </button>
                )}
                {!liveMode && (
                  <button
                    className="map-surface-toggle terminal-map-toggle"
                    aria-pressed={showTerminal}
                    aria-label="终端地图"
                    title="切换 ASCII 终端地图"
                    onClick={() => {
                      setTerminalMap(!showTerminal);
                      setLocationOpen(false);
                      setShowLayers(false);
                      setReady(false);
                      setMapError("");
                    }}
                  >
                    <SquareTerminal size={14} />
                    <span>终端地图</span>
                  </button>
                )}
                {!liveMode && (
                  <button
                    className={`map-surface-toggle ${mapKind === "shenzhen" ? "selected" : ""}`}
                    aria-label={
                      mapKind === "shenzhen" ? "退出深圳三维" : "深圳三维"
                    }
                    aria-pressed={mapKind === "shenzhen"}
                    title="深圳湾艺术三维。不是实测空域，也不替代天气、障碍物或禁飞验收"
                    onClick={() => {
                      setTerminalMap(false);
                      setMapKind((k) =>
                        k === "shenzhen" ? "world" : "shenzhen",
                      );
                      setLocationOpen(false);
                      setReady(false);
                      setMapError("");
                    }}
                  >
                    <Orbit size={13} />
                    <span>
                      {mapKind === "shenzhen" ? "退出深圳三维" : "深圳三维"}
                    </span>
                  </button>
                )}
                {!liveMode && (
                  <button
                    className="map-surface-toggle"
                    aria-label={mapKind === "terrain" ? "真实地图" : "地形实验"}
                    onClick={() => {
                      setTerminalMap(false);
                      setMapKind((k) =>
                        k === "terrain" ? "world" : "terrain",
                      );
                      setLocationOpen(false);
                      setMapError("");
                    }}
                    title="在真实地图与原始地形实验视图间切换"
                  >
                    {mapKind === "terrain" ? (
                      <>
                        <Globe2 size={13} />
                        <span>真实地图</span>
                      </>
                    ) : (
                      <>
                        <Mountain size={13} />
                        <span>地形实验</span>
                      </>
                    )}
                  </button>
                )}
                <div className="segmented" hidden={showLocalTrack}>
                  <button
                    className={!showTerminal && mode === "2d" ? "selected" : ""}
                    aria-pressed={!showTerminal && mode === "2d"}
                    onClick={() => {
                      setTerminalMap(false);
                      setMode("2d");
                    }}
                  >
                    2D
                  </button>
                  <button
                    className={!showTerminal && mode === "3d" ? "selected" : ""}
                    aria-pressed={!showTerminal && mode === "3d"}
                    onClick={() => {
                      setTerminalMap(false);
                      setMode("3d");
                    }}
                  >
                    <Box size={12} /> 3D
                  </button>
                </div>
                {!showLocalTrack && (
                  <IconButton
                    label="地图图层"
                    active={showLayers}
                    onClick={() => setShowLayers((v) => !v)}
                  >
                    <Layers3 size={15} />
                  </IconButton>
                )}
                <IconButton
                  label={focus ? "退出专注视图" : "专注视图 F"}
                  active={focus}
                  onClick={() => setFocus((v) => !v)}
                >
                  <Expand size={15} />
                </IconButton>
              </div>
              {showLayers && !showLocalTrack && (
                <div className="layer-menu glass">
                  <strong>地图图层</strong>
                  {(
                    Object.entries({
                      terrain: "地形与等高线",
                      buildings: "建筑体块",
                      routes: "航线与备降点",
                      restrictions: "限制区",
                      scan: "扫描波纹",
                    }) as [keyof Layers, string][]
                  )
                    .filter(([key]) => !showTerminal || key !== "scan")
                    .map(([key, name]) => (
                      <button
                        key={key}
                        aria-pressed={layers[key]}
                        onClick={() =>
                          setLayers((v) => ({ ...v, [key]: !v[key] }))
                        }
                      >
                        <span>{name}</span>
                        <span
                          className={`checkbox ${layers[key] ? "checked" : ""}`}
                        >
                          {layers[key] && <Check size={11} />}
                        </span>
                      </button>
                    ))}
                  {!showTerminal && (
                    <>
                      <button onClick={() => setDemoVisible((v) => !v)}>
                        <span>演示场景叠加</span>
                        <span
                          className={`checkbox ${demoVisible ? "checked" : ""}`}
                        >
                          {demoVisible && <Check size={11} />}
                        </span>
                      </button>
                      <button onClick={() => setRealTerrain((v) => !v)}>
                        <span>全球三维地形 · 在线DEM</span>
                        <span
                          className={`checkbox ${realTerrain ? "checked" : ""}`}
                        >
                          {realTerrain && <Check size={11} />}
                        </span>
                      </button>
                      <p>
                        在线地形是公开高程，非实时测绘。演示场景仅为固定锚点叠加。
                      </p>
                    </>
                  )}
                </div>
              )}
            </div>
            {showLocalTrack && (
              <LiveLocalTrack
                history={liveHistory}
                active={liveStatus === "live"}
                reference={
                  nav.enabled && !nav.problem && nav.route?.frame === "ENU"
                    ? nav.route.waypoints.map((p) => [p.x, p.y])
                    : undefined
                }
                target={
                  nav.guidance && nav.route?.frame === "ENU"
                    ? [
                        nav.route.waypoints[nav.guidance.nextIndex].x,
                        nav.route.waypoints[nav.guidance.nextIndex].y,
                      ]
                    : null
                }
              />
            )}
            {showTerminal && (
              <TerminalMap
                layers={layers}
                terrainModel={terrainModel}
                progress={progress}
                playing={playing && !motionReduced}
                preview={(assistantPreview || taskRoute)?.waypoints}
                comparison={reviewRoute?.waypoints}
              />
            )}
            <div className="map-stage" hidden={showLocalTrack || showTerminal}>
              {!showLocalTrack && !showTerminal && (
                <MapSurface
                  ref={map}
                  mode={mode}
                  basemap={basemap}
                  layers={layers}
                  progress={progress}
                  playing={playing}
                  onReady={() => {
                    setReady(true);
                    if (routeEvidence)
                      map.current?.overview(routeEvidence.path);
                  }}
                  onError={setMapError}
                  onPoint={(point) => {
                    selectPlace({
                      name: "地图选点",
                      point,
                      source: "map_click",
                      capturedAt: new Date().toISOString(),
                    });
                  }}
                  preview={assistantPreview || taskRoute}
                  comparison={reviewRoute}
                  kind={liveMode ? "world" : mapKind}
                  demoVisible={!liveMode && demoVisible}
                  liveMode={liveMode}
                  livePoint={livePoint}
                  realTerrain={realTerrain}
                  reducedMotion={motionReduced}
                  terrainModel={terrainModel}
                  mission={geoMission}
                  realRoute={realRouting.route?.waypoints.map((p) => [
                    p.x,
                    p.y,
                  ])}
                  realPreviousRoute={realRouting.mapPreviousRoute}
                  realConflictSegments={realRouting.mapConflictSegments}
                  realScene={realRouting.scene}
                  routeEvidence={routeEvidence}
                  planningFocus={planningMapFocus}
                  onClearPlanningFocus={() => setInspectedPlanningPhase(null)}
                  onClearRouteEvidence={() => setFocusedRoutePoint(null)}
                  selected={selectedPlace}
                  weather={mapWeather}
                  navigation={
                    flightVisible && flight.position && realRouting.route
                      ? {
                          ...nav.overlay,
                          active: realRouting.route.waypoints.map(
                            (p) => [p.x, p.y] as LngLat,
                          ),
                          aircraft: flight.position,
                          flown: [
                            [
                              ...realRouting.route.waypoints
                                .slice(0, flight.index + 1)
                                .map((p) => [p.x, p.y] as LngLat),
                              flight.position,
                            ],
                          ],
                          target:
                            flight.profile?.waypoint_times[flight.index + 1]
                              .point ?? null,
                          heading: flight.guidance?.bearing ?? null,
                        }
                      : nav.open || nav.enabled || nav.regions.length
                        ? nav.overlay
                        : null
                  }
                  nationalFlysafe={nationalFlysafe}
                  nationalFlysafeKey={nationalFlysafeKey}
                  onAirspaceSelect={(id) => {
                    nav.setSelectedRegion(id);
                    nav.setOpen(true);
                    nav.setTab("airspace");
                  }}
                  onManualMove={() => nav.setFollow(false)}
                  onWindView={setWindView}
                  onWindMove={(moving) => {
                    windMoving.current = moving;
                  }}
                  onStatus={setMapStatus}
                />
              )}
              {mapKind === "world" && (
                <LocationPanel
                  open={locationOpen}
                  onClose={() => setLocationOpen(false)}
                  selected={selectedPlace}
                  mission={geoMission}
                  onSelect={selectPlace}
                  onAssign={(key, place) => {
                    setGeoMission((m) => ({ ...m, [key]: place }));
                    if (place)
                      addEvent(
                        `已设置真实${key === "origin" ? "起点" : "终点"}`,
                        `${place.name} · WGS84 ${formatCoordinates(place.point)} · 未规划`,
                      );
                  }}
                  onTask={() => setDrawer("new")}
                  readOnly={readOnly}
                  onError={notify}
                />
              )}
              {onboarding && (
                <Onboarding
                  onClose={() => setOnboarding(false)}
                  onLocate={() => {
                    setMapKind("world");
                    setLocationOpen(true);
                  }}
                />
              )}
              {!ready && !mapError && (
                <div className="map-loading">
                  <Orbit size={25} className="spin-slow" />
                  <span>构建数字空域…</span>
                </div>
              )}
              {mapError && (
                <div className="map-loading" role="alert">
                  <TriangleAlert size={25} />
                  <span>{mapError}</span>
                </div>
              )}
              <div className="map-vignette" />
              <NavigationHUD nav={nav} />
              {!liveMode &&
                !showTerminal &&
                mapKind === "world" &&
                !routeEvidence &&
                !locationOpen && (
                  <RealRoutingPanel
                    routing={realRouting}
                    timing={flight.profile}
                    selectedPhase={inspectedPlanningPhase}
                    onPhase={(key) => {
                      setInspectedPlanningPhase(key);
                      nav.setFollow(false);
                      map.current?.overview(
                        realRouting.route?.waypoints.map((p) => [p.x, p.y]) ?? [
                          geoMission.origin!.point,
                          geoMission.destination!.point,
                        ],
                      );
                    }}
                    mission={geoMission}
                    scheduledFor={realSchedule}
                    onSchedule={setRealSchedule}
                    activeSnapshot={activeSnapshot}
                    onAddCorridorZone={
                      !readOnly
                        ? () => void addCorridorSimulationZone()
                        : undefined
                    }
                    corridorBusy={corridorBusy}
                    onOpenAirspacePanel={() => {
                      nav.setOpen(true);
                      nav.setTab("airspace");
                    }}
                  />
                )}
              {!showLocalTrack && !showTerminal && mapKind === "world" && (
                <AirspaceLegend nav={nav} />
              )}
              {!liveMode &&
                reviewRoute &&
                mapKind === "world" &&
                demoVisible &&
                layers.routes && (
                  <div className="review-map-label">
                    <Route size={11} />
                    历史方案对比 · {reviewRoute.id} · DEMO
                    <button
                      aria-label="关闭历史方案对比"
                      onClick={() => setReviewRoute(null)}
                    >
                      <X size={12} />
                    </button>
                  </div>
                )}
              {!liveMode && !assistantPreview && taskRoute && (
                <div className="assistant-preview-label">
                  <Route size={12} /> 任务航线 · {taskRoute.route_id} ·
                  ENU显示投影 / 仿真
                  <button
                    aria-label="关闭任务航线"
                    onClick={() => setTaskRoute(null)}
                  >
                    <X size={12} />
                  </button>
                </div>
              )}
              {!liveMode && assistantPreview && (
                <div className="assistant-preview-label">
                  <Sparkles size={12} /> 助手几何预览 · 不替换当前任务{" "}
                  <button
                    aria-label="关闭助手航线预览"
                    onClick={() => setAssistantPreview(null)}
                  >
                    <X size={12} />
                  </button>
                </div>
              )}
              {!liveMode && assistantFocus && (
                <div className="assistant-map-focus">
                  <MapPin size={11} />
                  {assistantFocus}
                </div>
              )}
              {!liveMode &&
                !planningContext &&
                panels.mission &&
                !focus &&
                !locationOpen && (
                  <div className="mission-card glass">
                    <div className="mission-card-top">
                      <span>当前任务</span>
                      <IconButton
                        label="隐藏任务概览 1"
                        onClick={() => togglePanel("mission")}
                      >
                        <Minus size={13} />
                      </IconButton>
                    </div>
                    <h3>应急医疗物资配送</h3>
                    <div className="mission-tags">
                      <span>优先级 P1</span>
                      <span>载荷 1.0 kg</span>
                    </div>
                    <div className="mission-stops">
                      <div>
                        <i className="stop-origin" />
                        <small>起点</small>
                        <strong>医疗物资中转站</strong>
                      </div>
                      <div>
                        <i className="stop-destination" />
                        <small>终点</small>
                        <strong>北区应急中心</strong>
                      </div>
                    </div>
                    <div className="mission-card-footer">
                      <span>几何基线</span>
                      <span>
                        {baselineReview?.waypoints.length ?? "—"} 航点{" "}
                        <ArrowUpRight size={11} />
                      </span>
                    </div>
                  </div>
                )}
              {!planningContext && (
                <button
                  className={`terrain-status glass ${terrain?.count ? "changed" : ""}`}
                  onClick={() => setDrawer("settings")}
                >
                  <span className="terrain-status-icon">
                    <ScanLine size={16} />
                  </span>
                  <span>
                    <strong>
                      地形变更监测 <span className="status-dot" />
                    </strong>
                    <small>
                      {terrain
                        ? `REV ${String(terrain.revision).padStart(3, "0")} · ${terrain.count} 网格变化`
                        : "DEM 增量比对 · 演示源"}
                    </small>
                  </span>
                  <ChevronRight size={13} />
                </button>
              )}
              {!liveMode && !planningContext && panels.perception && !focus && (
                <div
                  className={`perception-card glass${weatherExpanded ? " compact" : ""}`}
                >
                  <div className="mission-card-top">
                    <span>
                      <Radar size={12} /> 感知与搜索 <small>DEMO</small>
                    </span>
                    {weatherExpanded ? (
                      <IconButton
                        label="展开感知与搜索"
                        onClick={() => setWeatherOpen(false)}
                      >
                        <ChevronDown size={12} />
                      </IconButton>
                    ) : (
                      <IconButton
                        label="隐藏感知与搜索 5"
                        onClick={() => togglePanel("perception")}
                      >
                        <Minus size={12} />
                      </IconButton>
                    )}
                  </div>
                  {!weatherExpanded && (
                    <>
                      <RadarDisplay
                        heading={t.heading}
                        playing={playing && !motionReduced}
                      />
                      <div className="perception-coverage">
                        <strong>
                          {t.coverage}
                          <small>%</small>
                        </strong>
                        <span>
                          区域覆盖
                          <small>
                            {t.scanned} / {t.totalCells} 网格
                          </small>
                        </span>
                      </div>
                      <div className="coverage-track">
                        <i style={{ width: `${t.coverage}%` }} />
                      </div>
                      <div className="perception-metrics">
                        <div>
                          <span>目标距离</span>
                          <strong>
                            {t.distanceToTarget}
                            <small> m</small>
                          </strong>
                        </div>
                        <div>
                          <span>前方障碍</span>
                          <strong>
                            {t.obstacleDistance}
                            <small> m</small>
                          </strong>
                        </div>
                      </div>
                    </>
                  )}
                </div>
              )}

              {showWeatherHud && (
                <WeatherHud
                  state={weather}
                  open={weatherOpen}
                  target={weatherTarget}
                  targetLabel={weatherTargetLabel}
                  layer={weatherLayer}
                  wind={windField}
                  windView={windView}
                  windError={windError}
                  radarLabel={radarLabel}
                  onToggle={() => setWeatherOpen((v) => !v)}
                  onRetry={() => setWeatherNonce((v) => v + 1)}
                  onShowWind={showWindRegion}
                />
              )}
              {showLayers && (
                <div className="layer-menu glass">
                  <strong>地图图层</strong>
                  {(
                    Object.entries({
                      terrain: "地形与等高线",
                      buildings: "建筑体块",
                      routes: "航线与备降点",
                      restrictions: "限制区",
                      scan: "扫描波纹",
                    }) as [keyof Layers, string][]
                  ).map(([key, name]) => (
                    <button
                      key={key}
                      onClick={() =>
                        setLayers((v) => ({ ...v, [key]: !v[key] }))
                      }
                    >
                      <span>{name}</span>
                      <span
                        className={`checkbox ${layers[key] ? "checked" : ""}`}
                      >
                        {layers[key] && <Check size={11} />}
                      </span>
                    </button>
                  ))}
                  <button onClick={() => setDemoVisible((v) => !v)}>
                    <span>演示场景叠加</span>
                    <span
                      className={`checkbox ${demoVisible ? "checked" : ""}`}
                    >
                      {demoVisible && <Check size={11} />}
                    </span>
                  </button>
                  <button onClick={() => setRealTerrain((v) => !v)}>
                    <span>全球三维地形 · 在线DEM</span>
                    <span
                      className={`checkbox ${realTerrain ? "checked" : ""}`}
                    >
                      {realTerrain && <Check size={11} />}
                    </span>
                  </button>
                  <button
                    onClick={() =>
                      setLayers((v) => ({ ...v, hillshade: !v.hillshade }))
                    }
                    title="DEM 晕渲叠加，仅在开启在线三维地形时显示"
                  >
                    <span>地形晕渲 · 公开高程</span>
                    <span
                      className={`checkbox ${layers.hillshade ? "checked" : ""}`}
                    >
                      {layers.hillshade && <Check size={11} />}
                    </span>
                  </button>
                  <button
                    onClick={() => setBasemap("dark")}
                    aria-pressed={basemap === "dark"}
                  >
                    <span>日间街道 · CARTO Positron</span>
                    <span
                      className={`checkbox ${basemap === "dark" ? "checked" : ""}`}
                    >
                      {basemap === "dark" && <Check size={11} />}
                    </span>
                  </button>
                  <button
                    onClick={() => setBasemap("satellite")}
                    aria-pressed={basemap === "satellite"}
                  >
                    <span>卫星实景 · Esri</span>
                    <span
                      className={`checkbox ${basemap === "satellite" ? "checked" : ""}`}
                    >
                      {basemap === "satellite" && <Check size={11} />}
                    </span>
                  </button>
                  {weatherMapVisible &&
                    (
                      [
                        ["off", "关闭天气叠加"],
                        ["wind", "区域风场 · 跟随地点"],
                        ["radar", "降雨雷达 · RainViewer"],
                      ] as const
                    ).map(([layer, label]) => (
                      <button
                        key={layer}
                        aria-pressed={weatherLayer === layer}
                        onClick={() => selectWeatherLayer(layer)}
                      >
                        <span>{label}</span>
                        <span
                          className={`checkbox ${weatherLayer === layer ? "checked" : ""}`}
                        >
                          {weatherLayer === layer && <Check size={11} />}
                        </span>
                      </button>
                    ))}
                  <p>
                    在线地形为公开高程、非实时测绘；卫星影像来自 Esri World
                    Imagery。天气与雷达为 Open-Meteo / RainViewer 公开数据。
                  </p>
                </div>
              )}

              <div className="map-navigation">
                <IconButton
                  label="新手分步引导"
                  onClick={() => setOnboarding((v) => !v)}
                >
                  <CircleHelp size={16} />
                </IconButton>
                <div className="compass">
                  <span>N</span>
                  <Navigation size={19} />
                </div>
                <div className="map-zoom glass">
                  <IconButton
                    label="放大地图"
                    onClick={() => map.current?.zoom(0.82)}
                  >
                    <Plus size={16} />
                  </IconButton>
                  <IconButton
                    label="缩小地图"
                    onClick={() => map.current?.zoom(1.22)}
                  >
                    <Minus size={16} />
                  </IconButton>
                  <span />
                  <IconButton
                    label="重置视角"
                    onClick={() => map.current?.reset()}
                  >
                    <Focus size={16} />
                  </IconButton>
                </div>
              </div>
              <div className="map-footer">
                <div className="map-legend">
                  <span>
                    <i className="legend-route" />
                    基线航线
                  </span>
                  <span>
                    <i className="legend-planned" />
                    起终点直线 · 非规划
                  </span>
                  <span>
                    <i className="legend-zone" />
                    限制区范围
                  </span>
                  <span>
                    <i className="legend-site" />
                    备降点
                  </span>
                </div>
                <div className="map-coordinates">
                  {coordinate[0].toFixed(5)}° E <span>/</span>
                  {coordinate[1].toFixed(5)}° N
                </div>
              </div>
              {nationalFlysafeNote ? (
                <p
                  className="map-bottom-note"
                  role="status"
                  data-testid="flysafe-national-note"
                >
                  {nationalFlysafeNote}
                </p>
              ) : null}
              <div className="map-bottom-note">
                <span>
                  {!liveMode && demoVisible && layers.restrictions
                    ? "S1-01 回放 · 演示限制区均未生效"
                    : mapKind === "world"
                      ? basemap === "satellite"
                        ? "卫星实景 · Esri World Imagery · 航线/限制区/建筑叠加为演示"
                        : "真实底图 · 航线 / 限制区 / 建筑叠加为演示"
                      : "局部 ENU · 虚拟场景 · 地形／建筑高度为演示"}
                </span>
                <span>
                  {mode === "3d"
                    ? "左键平移 · 右键旋转 · 滚轮缩放"
                    : "正射视角 · 拖动平移 · 滚轮缩放"}
                </span>
              </div>
            </div>
            {liveMode ? (
              <div className="playback" aria-live="polite">
                <span className="playback-live">
                  {liveSource} · {liveStatusText}
                  {liveFrame?.is_simulated ? " · 仿真" : ""}
                </span>
                {liveFrame && (
                  <time
                    className="playback-time"
                    dateTime={liveFrame.captured_at}
                  >
                    {new Date(liveFrame.captured_at).toLocaleTimeString()}
                  </time>
                )}
                {position && position.frame !== "WGS84" && (
                  <small>
                    {position.frame} · {metric(position.x_m)} /{" "}
                    {metric(position.y_m)} / {metric(position.z_m)} m
                  </small>
                )}
              </div>
            ) : realRouting.route &&
              activePlanningRoute?.id === realRouting.route.id &&
              mapKind === "world" &&
              !showTerminal ? (
              <FlightTimeline
                flight={flight}
                onLocate={(point) => map.current?.flyTo(point)}
              />
            ) : (
              <div className="playback" hidden={planningContext}>
                <IconButton
                  label={playing ? "暂停演示 空格" : "继续演示 空格"}
                  active={!playing}
                  onClick={() => setPlaying((v) => !v)}
                >
                  {playing ? <Pause size={14} /> : <Play size={14} />}
                </IconButton>
                <span className="playback-time">
                  {Math.floor(progress * 8)
                    .toString()
                    .padStart(2, "0")}
                  :
                  {Math.floor((progress * 480) % 60)
                    .toString()
                    .padStart(2, "0")}
                </span>
                <input
                  type="range"
                  min="0"
                  max="0.99"
                  step="0.001"
                  value={progress}
                  aria-label="演示轨迹进度"
                  onChange={(e) => setProgress(Number(e.target.value))}
                  style={
                    {
                      "--range-progress": `${progress * 100}%`,
                    } as React.CSSProperties
                  }
                />
                <span className="playback-duration">08:00</span>
                <span className="playback-live">
                  <span className="status-dot" />
                  {playing ? "演示回放" : "已暂停"}
                </span>
                <button
                  className="playback-speed"
                  onClick={() => {
                    setProgress(0.43);
                    notify("已回到任务演示起点");
                  }}
                >
                  重置
                </button>
              </div>
            )}
          </section>

          {panels.instruments && !focus && !planningContext && (
            <aside className="instruments">
              <section className="panel telemetry-panel">
                <PanelTitle title="飞行遥测" subtitle="TELEMETRY">
                  <span className="panel-indicator">
                    {liveMode ? liveStatusText : "合成数据"}
                  </span>
                  <IconButton
                    label="隐藏飞行仪表 2"
                    onClick={() => togglePanel("instruments")}
                  >
                    <PanelRightClose size={14} />
                  </IconButton>
                </PanelTitle>
                <div className="flight-main-metrics">
                  <div>
                    <span>
                      {altitudeLabel} <small>ALT</small>
                    </span>
                    <strong>
                      {metric(readings?.altitude)}
                      <small>m</small>
                    </strong>
                    <span className="metric-trend">
                      <ArrowUpRight size={11} />
                      {metric(readings?.climb)} m/s
                    </span>
                  </div>
                  <div>
                    <span>
                      地速 <small>GND</small>
                    </span>
                    <strong>
                      {metric(readings?.speed)}
                      <small>m/s</small>
                    </strong>
                    <span className="metric-trend muted">
                      航向 {metric(readings?.heading, 0)}°
                      {liveMode ? "" : " NE"}
                    </span>
                  </div>
                </div>
                <div className="battery-block">
                  <div>
                    <span className="metric-label">
                      <Zap size={12} /> 电源状态
                    </span>
                    <strong>
                      <span data-testid="telemetry-battery">
                        {metric(readings?.battery)}
                      </span>
                      <small>%</small>
                    </strong>
                  </div>
                  <div className="battery-bars">
                    {Array.from({ length: 30 }, (_, i) => (
                      <i
                        key={i}
                        className={
                          i / 30 < (readings?.battery ?? 0) / 100
                            ? "filled"
                            : ""
                        }
                      />
                    ))}
                  </div>
                  <div className="battery-values">
                    <span>
                      电压{" "}
                      <b>
                        {metric(readings?.voltage)}
                        <small> V</small>
                      </b>
                    </span>
                    <span>
                      电流{" "}
                      <b>
                        {metric(readings?.current)}
                        <small> A</small>
                      </b>
                    </span>
                    <span>
                      能量{" "}
                      <b>
                        {metric(readings?.energyWh, 0)}
                        <small> Wh</small>
                      </b>
                    </span>
                  </div>
                </div>
                {liveMode ? (
                  <div className="metric-mode-line">
                    <span>
                      MODE <b>{liveFrame?.flight_mode ?? "—"}</b>
                    </span>
                    <span>
                      飞行{" "}
                      <b>
                        {liveFrame?.in_air == null
                          ? "—"
                          : liveFrame.in_air
                            ? "空中"
                            : "地面"}
                      </b>
                    </span>
                    <span>
                      GPS <b>{liveFrame?.gps_fix ?? "—"}</b>
                    </span>
                    {liveFrame?.task_id && (
                      <span>
                        任务 <b>{liveFrame.task_id}</b>
                      </span>
                    )}
                    {liveFrame?.plan_version && (
                      <span>
                        方案 <b>{liveFrame.plan_version}</b>
                      </span>
                    )}
                  </div>
                ) : (
                  <>
                    <div className="link-row">
                      <div>
                        <Wifi size={13} />
                        <span>
                          {t.rssi} <small>dBm</small>
                        </span>
                        <i className="signal-bars">
                          <b />
                          <b />
                          <b />
                          <b />
                          <b />
                        </i>
                      </div>
                      <span>
                        GNSS <b>{t.satellites}</b>
                        <span className="link-divider" />
                        HDOP <b>{t.hdop}</b>
                      </span>
                    </div>
                    <div className="metric-mode-line">
                      <span>
                        MODE <b>AUTO.MISSION</b>
                      </span>
                      <span>
                        GPS <b>3D FIX</b>
                      </span>
                      <span>
                        延迟 <b>{t.rtt} ms</b>
                      </span>
                      <span>
                        链路{" "}
                        <i className="metric-signal">
                          <i
                            style={{
                              width: `${Math.max(0, Math.min(100, (t.rssi + 100) * 2))}%`,
                            }}
                          />
                        </i>
                      </span>
                    </div>
                  </>
                )}
              </section>
              <section className="panel propulsion-panel">
                <PanelTitle title="姿态与动力" subtitle="FLIGHT SYSTEM">
                  <span className="status-dot" />
                </PanelTitle>
                <div className="flight-instruments">
                  <div className="attitude-group">
                    {readings?.pitch != null && readings.roll != null && (
                      <Attitude pitch={readings.pitch} roll={readings.roll} />
                    )}
                    <div className="attitude-values">
                      <span>
                        P <b>{metric(readings?.pitch)}°</b>
                      </span>
                      <span>
                        R{" "}
                        <b>
                          {(readings?.roll ?? 0) > 0 ? "+" : ""}
                          {metric(readings?.roll)}°
                        </b>
                      </span>
                    </div>
                  </div>
                  {!liveMode && (
                    <div className="rotors">
                      <div className="rotors-header">
                        旋翼转速 <span>RPM</span>
                      </div>
                      <div className="rotor-grid">
                        {t.rotors.map((rpm, i) => (
                          <Rotor
                            key={i}
                            index={i}
                            rpm={rpm}
                            playing={playing}
                          />
                        ))}
                      </div>
                    </div>
                  )}
                </div>
                {!liveMode && (
                  <div className="motor-wave">
                    <div>
                      <span>
                        <AudioLines size={12} /> 电机电流
                      </span>
                      <span>
                        {t.motorTemp}°C <i>温度示例</i>
                      </span>
                    </div>
                    <Sparkline color="#aeb9c9" phase={tick / 8} height={31} />
                  </div>
                )}
              </section>
            </aside>
          )}
        </div>

        <NavigationWorkspace
          nav={nav}
          onOverview={navigationOverview}
          onAreaOverview={(points) => {
            if (showLocalTrack || showTerminal || mapKind !== "world") {
              notify("请切换到真实地理地图后定位区域；局部坐标不套用真实空域");
              return;
            }
            map.current?.overview(points);
            notify("已显示该区域范围；请核对来源和时效");
          }}
          onAssistant={() => setAssistantOpen(true)}
          onPlayback={setPlaying}
          playing={playing}
        />
        {liveMode && !focus && (
          <LiveTelemetryDetails history={liveHistory} status={liveStatusText} />
        )}
        {!focus && !planningContext && (panels.analysis || panels.events) && (
          <div
            className={`bottom-grid ${!panels.analysis ? "events-only" : ""} ${!panels.events ? "analysis-only" : ""}`}
          >
            {panels.analysis && (
              <section className="panel margin-panel">
                <PanelTitle title="备降余量剖面" subtitle="DIVERSION MARGIN">
                  <span className="data-tag">
                    {displayedReview
                      ? "冻结算法剖面 · 示例参数"
                      : "当前路线未计算剖面"}
                  </span>
                  <button
                    className="chart-compare"
                    onClick={() => setDrawer("routes")}
                  >
                    <Route size={12} />
                    方案
                  </button>
                  <IconButton
                    label="隐藏航线分析 3"
                    onClick={() => togglePanel("analysis")}
                  >
                    <Minus size={13} />
                  </IconButton>
                </PanelTitle>
                <div className="margin-content">
                  <div className="margin-summary">
                    <span>候选方案最小余量</span>
                    <strong>
                      {displayedReview
                        ? displayedReview.samples.length
                          ? Math.min(
                              ...displayedReview.samples.map(
                                (p) => p.margin_wh,
                              ),
                            ).toFixed(2)
                          : "—"
                        : "—"}
                      <small>Wh</small>
                    </strong>
                    <div className="margin-chip">
                      <ShieldCheck size={11} />{" "}
                      {displayedReview
                        ? `${displayedReview.version} · ${displayedReview.checks.every((c) => c.passed) ? "示例参数通过" : "存在拒绝项"}`
                        : "暂无对应校验"}
                    </div>
                    <p>
                      <i /> 冻结算法样本
                    </p>
                  </div>
                  {!displayedReview || !displayedReview.samples.length ? (
                    <div className="review-no-profile">
                      当前路线暂无备降余量与独立校验结果；未借用演示曲线。
                    </div>
                  ) : (
                    <MarginChart progress={progress} review={displayedReview} />
                  )}
                </div>
              </section>
            )}
            {panels.events && (
              <section className="panel event-panel">
                <PanelTitle title="系统事件" subtitle="EVENT STREAM">
                  <span className="event-count">
                    {events.length.toString().padStart(2, "0")}
                  </span>
                  <IconButton
                    label="查看完整事件"
                    onClick={() => setDrawer("events")}
                  >
                    <ArrowUpRight size={14} />
                  </IconButton>
                  <IconButton
                    label="隐藏事件流 4"
                    onClick={() => togglePanel("events")}
                  >
                    <Minus size={13} />
                  </IconButton>
                </PanelTitle>
                <EventFeed
                  events={events}
                  onInspect={(event) => {
                    if (event.id.startsWith("replay-")) {
                      map.current?.focus([1500, 1500]);
                      setAssistantFocus("演示回放相关区域");
                    } else notify(event.detail);
                  }}
                />
                <div className="event-footer">
                  <span>
                    <span className="status-dot" /> 演示事件流
                  </span>
                  <button onClick={() => setDrawer("events")}>
                    全部事件 <ArrowRight size={11} />
                  </button>
                </div>
              </section>
            )}
          </div>
        )}
        <footer className="statusbar">
          <span>
            <span className="status-dot" />{" "}
            {liveMode
              ? "M4 TELEMETRY"
              : planningContext
                ? `${planningFrame} GEOMETRY`
                : "LOCAL DEMO"}{" "}
            <i />{" "}
            {liveMode
              ? "场景与备降剖面为示例"
              : planningContext
                ? "几何规划参考 · 空域与平台性能待核对"
                : "演示仪表不代表真实飞控遥测"}
          </span>
          <div>
            <span>
              {planningContext ? `${planningFrame} 规划坐标` : "地形阈值 ≥ 2 m"}
            </span>
            <span>{planningContext ? "未生成飞控指令" : "场景版本 V0.1"}</span>
            <button onClick={() => setDrawer("help")}>
              <Command size={11} /> 快捷键
            </button>
          </div>
        </footer>
      </main>

      {!readOnly && (
        <Assistant
          open={!readOnly && assistantOpen}
          onToggle={() => {
            if (!readOnly) setAssistantOpen((v) => !v);
          }}
          context={{
            is_simulated: true,
            sampled_at:
              liveMode && liveFrame
                ? liveFrame.captured_at
                : new Date().toISOString(),
            task_id: liveMode
              ? (liveFrame?.task_id ?? null)
              : planningContext
                ? contextIntakeId || activePlanningRoute?.task_id || null
                : "T-S1-01",
            selected_task_id: planningContext ? null : dispatchTaskId || null,
            selected_intake_id: planningContext ? contextIntakeId : null,
            airspace_snapshot_id:
              activeSnapshot?.snapshot_id ??
              realRouting.result?.constraint_snapshot?.snapshot_id ??
              null,
            active_route:
              planningContext && activePlanningRoute
                ? {
                    route_id: activePlanningRoute.id,
                    task_id: contextIntakeId || activePlanningRoute.task_id,
                    frame: activePlanningRoute.frame,
                    source: activePlanningRoute.source,
                    waypoints: activePlanningRoute.waypoints.map((p) => [
                      p.x,
                      p.y,
                    ]),
                    constraint_snapshot_id:
                      realRouting.result?.constraint_snapshot?.snapshot_id ??
                      activeSnapshot?.snapshot_id ??
                      null,
                    constraint_digest:
                      realRouting.result?.constraint_snapshot?.digest ??
                      activeSnapshot?.digest ??
                      null,
                  }
                : null,
            route_id: liveMode
              ? (liveFrame?.plan_version ?? null)
              : planningContext
                ? (activePlanningRoute?.id ?? null)
                : "S1-01-baseline",
            progress: flightVisible
              ? flight.fraction
              : liveMode || planningContext
                ? 0
                : progress,
            rehearsal_speed_mps: flightVisible ? flight.speed : null,
            rehearsal_departure: flightVisible ? realSchedule : null,
            telemetry_mode: liveMode
              ? "live"
              : planningContext
                ? "planning"
                : "demo",
            telemetry: liveMode || planningContext ? null : t,
            live_telemetry: liveMode ? liveFrame : null,
            terrain: liveMode || planningContext ? null : terrain,
            events: planningContext && !liveMode ? [] : events,
          }}
          onDraft={saveAssistantDraft}
          canFocusRoutePoint={canFocusRoutePoint}
          onRoutePoint={(target) => {
            if (!canFocusRoutePoint(target) || !flight.profile) {
              notify("当前路线或证据版本已变化，请重新解读航线。");
              return;
            }
            const point = flight.profile.waypoint_times[target.waypoint - 1];
            flight.setPlaying(false);
            flight.setSeconds(point.elapsed_s);
            nav.setFollow(false);
            setFocusedRoutePoint(target);
            setMapKind("world");
            setTerminalMap(false);
            setLocationOpen(false);
            setShowGeographic(true);
            notify(
              `已暂停并定位航点 ${target.waypoint}；地图与时间轴使用当前工单。`,
            );
          }}
          onFocus={(point, label) => {
            map.current?.focus(point);
            setCoordinate(enuToLngLat(point));
            setAssistantFocus(label);
          }}
          onRoute={(route) => {
            if (route) {
              realRouting.clear();
              setAutoRealRequest(null);
              setTaskRoute(null);
              setReviewRoute(null);
            }
            setAssistantPreview(route);
            if (route) {
              setLayers((l) => ({ ...l, routes: true }));
              map.current?.reset();
              setAssistantFocus("");
            }
          }}
          onPanel={(panel) => {
            setPanels((p) => ({ ...p, [panel]: true }));
            setFocus(false);
            if (panel === "events") setDrawer("events");
          }}
          onInjectTerrain={simulateTerrain}
          onEvent={(title, detail) => addEvent(title, detail)}
        />
      )}

      {focus && (
        <button className="focus-exit button" onClick={() => setFocus(false)}>
          <Maximize2 size={14} />
          退出专注视图 <kbd>F</kbd>
        </button>
      )}
      {toast && (
        <div className="toast" role="status">
          <Check size={15} />
          {toast}
          <button aria-label="关闭提示" onClick={() => setToast("")}>
            <X size={13} />
          </button>
        </div>
      )}
      <input
        type="file"
        accept=".json,application/json"
        hidden
        ref={fileInput}
        onChange={async (e) => {
          const file = e.target.files?.[0];
          if (!file) return;
          try {
            if (file.size > 1000000) throw new Error("地形补丁需小于1MB");
            applyTerrain(JSON.parse(await file.text()));
          } catch (error) {
            notify(error instanceof Error ? error.message : "文件读取失败");
          }
          e.target.value = "";
        }}
      />

      {drawer && (
        <div
          className="drawer-backdrop"
          onMouseDown={(e) => {
            if (e.target === e.currentTarget) setDrawer(null);
          }}
        >
          <aside
            ref={dialog}
            className="drawer"
            role="dialog"
            aria-modal="true"
            aria-label={
              {
                panels: "组件管理",
                tasks: "任务空间",
                events: "系统事件",
                settings: "数据与地形设置",
                help: "操作说明",
                new: "新建任务草稿",
                routes: "候选与历史方案",
                dispatch: "本地任务联调",
              }[drawer]
            }
          >
            <div className="drawer-header">
              <div>
                <span className="eyebrow">AERIS / WORKSPACE</span>
                <h2>
                  {
                    {
                      panels: "组件管理",
                      tasks: "任务空间",
                      events: "系统事件",
                      settings: "数据与地形设置",
                      help: "操作说明",
                      new: "新建任务草稿",
                      routes: "候选与历史方案",
                      dispatch: "本地任务联调",
                    }[drawer]
                  }
                </h2>
              </div>
              <IconButton label="关闭面板" onClick={() => setDrawer(null)}>
                <X size={19} />
              </IconButton>
            </div>
            <div className="drawer-body">
              {drawer === "dispatch" && !readOnly && (
                <DispatchPanel
                  taskId={dispatchTaskId}
                  setTaskId={setDispatchTaskId}
                />
              )}
              {drawer === "routes" && (
                <RouteReview
                  onSelect={(route) => {
                    setReviewRoute(route);
                    setDrawer(null);
                    setMapKind("world");
                    setDemoVisible(true);
                    setLayers((l) => ({ ...l, routes: true }));
                    map.current?.reset();
                  }}
                />
              )}
              {drawer === "panels" && (
                <>
                  <p className="drawer-intro">
                    让重要信息留在眼前。自由收起面板，获得更大的空域视野。
                  </p>
                  {(Object.entries(panelNames) as [PanelId, string][]).map(
                    ([key, label], i) => (
                      <button
                        className="setting-row"
                        key={key}
                        onClick={() => togglePanel(key)}
                      >
                        <span>
                          {label}
                          <small>快捷键 {i + 1}</small>
                        </span>
                        <span className={`switch ${panels[key] ? "on" : ""}`} />
                      </button>
                    ),
                  )}
                  <button
                    className="button full-width"
                    onClick={() => {
                      setPanels(defaultPanels);
                      setFocus(false);
                      notify("已恢复默认布局");
                    }}
                  >
                    恢复默认布局
                  </button>
                  <div className="info-card">
                    <Focus size={19} />
                    <strong>专注模式</strong>
                    <p>
                      按 F 隐藏辅助仪表与分析面板；按 Esc
                      恢复。布局会保存在本机。
                    </p>
                  </div>
                </>
              )}
              {drawer === "tasks" && (
                <>
                  <div className="drawer-section-label">
                    当前演示 <span>01</span>
                  </div>
                  <div className="task-card">
                    <span className="tag-purple">演示巡航中</span>
                    <h3>应急医疗物资配送</h3>
                    <p>
                      医疗物资中转站 <ArrowRight size={12} /> 北区应急中心
                    </p>
                    <div>
                      <span>T-S1-01</span>
                      <span>1.0 kg · AER-01</span>
                    </div>
                  </div>
                  <div className="drawer-section-label">
                    本地草稿{" "}
                    <span>{drafts.length.toString().padStart(2, "0")}</span>
                  </div>
                  {drafts.length ? (
                    drafts.map((d, i) => (
                      <div className="task-card" key={i}>
                        <span className="data-tag">尚未提交</span>
                        <h3>{d.name}</h3>
                        <p>
                          {d.origin} <ArrowRight size={12} /> {d.destination}
                        </p>
                        <div>
                          <span>载荷 {d.payload} kg</span>
                          <span>{d.priority} · 待规划</span>
                        </div>
                        {(validGeoPlace(d.geo?.origin) ||
                          validGeoPlace(d.geo?.destination)) && (
                          <div className="task-geo-coordinates">
                            <span>WGS84 · 真实选点</span>
                            {validGeoPlace(d.geo?.origin) && (
                              <small>
                                起：{formatCoordinates(d.geo.origin.point)}
                              </small>
                            )}
                            {validGeoPlace(d.geo?.destination) && (
                              <small>
                                终：{formatCoordinates(d.geo.destination.point)}
                              </small>
                            )}
                          </div>
                        )}
                      </div>
                    ))
                  ) : (
                    <div className="empty-state">
                      <FileText size={27} />
                      <p>还没有任务草稿</p>
                      <small>创建草稿后，等待后端规划和确认。</small>
                    </div>
                  )}
                  <button
                    className="button primary full-width"
                    hidden={readOnly}
                    onClick={() => setDrawer("new")}
                  >
                    <Plus size={15} /> 新建任务草稿
                  </button>
                </>
              )}
              {drawer === "new" && !readOnly && (
                <form
                  onSubmit={(e) => {
                    e.preventDefault();
                    const values = new FormData(e.currentTarget);
                    const name = String(values.get("name")).trim();
                    if (
                      !name ||
                      !String(values.get("origin")).trim() ||
                      !String(values.get("destination")).trim()
                    ) {
                      notify("请填写有效的任务名称和起终点");
                      return;
                    }
                    if (drafts.length >= 100) {
                      notify("本地最多保留100条草稿，请先导出整理");
                      return;
                    }
                    setDrafts((d) => [
                      ...d,
                      {
                        name,
                        payload: String(values.get("payload")),
                        origin: String(values.get("origin")).trim(),
                        destination: String(values.get("destination")).trim(),
                        priority: String(values.get("priority")),
                        geo: {
                          origin:
                            String(values.get("origin")).trim() ===
                            geoMission.origin?.name
                              ? geoMission.origin
                              : null,
                          destination:
                            String(values.get("destination")).trim() ===
                            geoMission.destination?.name
                              ? geoMission.destination
                              : null,
                        },
                      },
                    ]);
                    addEvent("已保存本地任务草稿", `${name} · 尚未规划或下发`);
                    notify("草稿已保存，尚未提交飞控");
                    setDrawer("tasks");
                  }}
                >
                  <p className="drawer-intro">
                    创建待确认的任务。当前为前端原型，保存操作不会控制无人机。
                  </p>
                  <label className="form-field">
                    任务名称
                    <input
                      name="name"
                      placeholder="例如：北区应急药品配送"
                      maxLength={80}
                      required
                    />
                  </label>
                  <label className="form-field">
                    起点
                    <input
                      name="origin"
                      aria-label="起点"
                      placeholder="请输入起点名称"
                      maxLength={120}
                      defaultValue={geoMission.origin?.name ?? ""}
                      required
                    />
                    {geoMission.origin && (
                      <small className="form-geo-coordinate">
                        WGS84 {formatCoordinates(geoMission.origin.point)}
                      </small>
                    )}
                  </label>
                  <label className="form-field">
                    终点
                    <input
                      name="destination"
                      aria-label="终点"
                      placeholder="请输入终点名称"
                      maxLength={120}
                      defaultValue={geoMission.destination?.name ?? ""}
                      required
                    />
                    {geoMission.destination && (
                      <small className="form-geo-coordinate">
                        WGS84 {formatCoordinates(geoMission.destination.point)}
                      </small>
                    )}
                  </label>
                  <div className="form-grid">
                    <label className="form-field">
                      载荷 / kg
                      <input
                        name="payload"
                        type="number"
                        min="0"
                        max="100"
                        step="0.1"
                        defaultValue="1"
                        required
                      />
                    </label>
                    <label className="form-field">
                      任务优先级
                      <select name="priority" aria-label="任务优先级">
                        <option>P1 · 应急</option>
                        <option>P2 · 常规</option>
                      </select>
                    </label>
                  </div>
                  <div className="notice">
                    <TriangleAlert size={16} />
                    <p>
                      地图选择的经纬度会随草稿保存。若更改地点名称，原坐标不再绑定；请回地图重新选点。草稿不会下发飞控。
                    </p>
                  </div>
                  <button className="button primary full-width" type="submit">
                    保存任务草稿 <ArrowRight size={14} />
                  </button>
                </form>
              )}
              {drawer === "events" && (
                <>
                  <p className="drawer-intro">
                    任务状态与地形变化时间线。当前事件均来自前端演示或手动接入的数据。
                  </p>
                  <EventFeed events={events} expanded />
                  <button
                    className="button full-width"
                    onClick={exportSnapshot}
                  >
                    <Download size={14} /> 导出演示记录 JSON
                  </button>
                </>
              )}
              {drawer === "settings" && (
                <>
                  <div className="source-card">
                    <span className="tag-purple">DEMO DATA</span>
                    <h3>透明的数据边界</h3>
                    <p>
                      航线来自仓库几何A*基线；仪表为合成遥测。地形与建筑高度为示意；备降余量读取冻结算法样本。卫星影像、公开DEM、天气与雷达来自第三方公开服务，仅作演示参考，不用于飞行决策。
                    </p>
                  </div>
                  <button
                    className="setting-row"
                    onClick={() => setMotionReduced((v) => !v)}
                  >
                    <span>
                      减少动态效果
                      <small>雷达、入场与运镜使用静态或即时呈现</small>
                    </span>
                    <span className={`switch ${motionReduced ? "on" : ""}`} />
                  </button>
                  <button
                    className="setting-row"
                    onClick={() => setRealTerrain((v) => !v)}
                  >
                    <span>
                      全球在线三维地形
                      <small>公开DEM，非实时测绘，与增量比对独立</small>
                    </span>
                    <span className={`switch ${realTerrain ? "on" : ""}`} />
                  </button>
                  <h3 className="section-subhead">
                    <Mountain size={15} /> 地形变化监测
                  </h3>
                  <p className="drawer-intro">
                    对比相邻高程网格，定位超过 2 m
                    的变化。支持导入DEM增量；不能仅凭地图识别现实地形。
                  </p>
                  <div className="terrain-revision">
                    <span>
                      当前版本{" "}
                      <strong>
                        REV {String(terrain?.revision ?? 0).padStart(3, "0")}
                      </strong>
                    </span>
                    <span>
                      最大高差{" "}
                      <strong>{terrain?.maxDelta.toFixed(1) ?? "0.0"} m</strong>
                    </span>
                  </div>
                  <button
                    className="button full-width"
                    disabled={!ready || socketState !== "offline"}
                    onClick={simulateTerrain}
                  >
                    <ScanLine size={15} /> 注入一次演示地形变化
                  </button>
                  <button
                    className="setting-row"
                    disabled={socketState !== "offline"}
                    onClick={() => setTerrainAuto((v) => !v)}
                  >
                    <span>
                      自动演示地形增量<small>每 8 秒更新 · 明确合成来源</small>
                    </span>
                    <span className={`switch ${terrainAuto ? "on" : ""}`} />
                  </button>
                  <button
                    className="button full-width"
                    disabled={!ready}
                    onClick={() => fileInput.current?.click()}
                  >
                    <ArrowDownToLine size={14} /> 导入地形补丁 JSON
                  </button>
                  <h3 className="section-subhead">
                    <Link2 size={15} /> 连接地形数据流
                  </h3>
                  <label className="form-field">
                    WebSocket 地址
                    <input
                      value={socketUrl}
                      onChange={(e) => setSocketUrl(e.target.value)}
                      placeholder="wss://your-service/terrain"
                      disabled={socketState !== "offline"}
                    />
                  </label>
                  <button
                    className="button full-width"
                    onClick={connectTerrain}
                  >
                    {socketState === "offline" ? (
                      <Radio size={14} />
                    ) : (
                      <X size={14} />
                    )}{" "}
                    {socketState === "offline"
                      ? "连接数据流"
                      : socketState === "connecting"
                        ? "连接中 · 点击取消"
                        : "断开数据流"}
                  </button>
                  <p className="fine-print">
                    仅更新地形，飞行遥测仍为演示。接口格式见前端README。
                  </p>
                  <h3 className="section-subhead">搜救与感知 · 演示</h3>
                  <div className="coverage-summary">
                    <div>
                      <strong>
                        {t.coverage}
                        <small>%</small>
                      </strong>
                      <span>区域覆盖率</span>
                    </div>
                    <div className="coverage-grid">
                      {Array.from({ length: t.totalCells }, (_, i) => (
                        <i key={i} className={i < t.scanned ? "covered" : ""} />
                      ))}
                    </div>
                  </div>
                  <div className="detail-row">
                    <span>扫描网格</span>
                    <strong>
                      {t.scanned} / {t.totalCells}
                    </strong>
                  </div>
                  <div className="detail-row">
                    <span>目标距离</span>
                    <strong>{t.distanceToTarget} m</strong>
                  </div>
                  <div className="detail-row">
                    <span>前方障碍距离</span>
                    <strong>{t.obstacleDistance} m</strong>
                  </div>
                  <div className="detail-row">
                    <span>电机温度</span>
                    <strong>{t.motorTemp} °C</strong>
                  </div>
                </>
              )}
              {drawer === "help" && (
                <>
                  <p className="drawer-intro">
                    为低空航线规划设计的桌面调度工作区。所有飞行操作当前均为演示，未接入真实飞机。
                  </p>
                  <button
                    className="button primary full-width"
                    onClick={() => {
                      setDrawer(null);
                      setOnboarding(true);
                    }}
                  >
                    启动新手分步引导 <ArrowRight size={14} />
                  </button>
                  <h3 className="section-subhead">键盘快捷键</h3>
                  {[
                    ["1—5", "显示或隐藏对应组件"],
                    ["V", "切换二维 / 三维视角"],
                    ["L", "打开地点定位"],
                    ["A", "打开调度助手"],
                    ["?", "新手分步引导"],
                    ["F", "进入或退出专注视图"],
                    ["Space", "暂停或继续演示"],
                    ["Esc", "关闭面板并退出专注视图"],
                  ].map(([key, label]) => (
                    <div className="detail-row" key={key}>
                      <span>{label}</span>
                      <kbd>{key}</kbd>
                    </div>
                  ))}
                  <h3 className="section-subhead">地图操作</h3>
                  <p className="drawer-intro">
                    左键平移、右键旋转、滚轮缩放。真实地图可点击选择WGS84坐标，设为任务起终点。原始地形视图保留在“地形实验”，其中点击不会保存真实目的地。
                  </p>
                  <div className="info-card">
                    <ShieldCheck size={20} />
                    <strong>每一份数据，都有来源。</strong>
                    <p>
                      图层和仪表仅用于演示交互。真实感知、能耗与备降安全结论，需要服务端数据和独立校验。
                    </p>
                  </div>
                </>
              )}
            </div>
          </aside>
        </div>
      )}
    </div>
  );
}
