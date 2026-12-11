import type { AssistantContext, EventItem, Telemetry, TerrainChange } from './assistant_types';
import type { LocalAlert } from './types';

/** 与控制台相同的明确演示上下文；不是手机传感器或 PX4 实测遥测。 */
export function createDemoContext(alerts: LocalAlert[], terrain: TerrainChange | null = null): AssistantContext {
  const telemetry: Telemetry = {
    battery: 83.4,
    voltage: 24.4,
    current: 8.6,
    energyWh: 212.8,
    altitude: 123.6,
    speed: 12.4,
    climb: 0.3,
    heading: 42,
    pitch: -2.4,
    roll: 0.7,
    rssi: -68,
    satellites: 17,
    hdop: 0.8,
    rtt: 42,
    rotors: [6869, 6558, 6672, 6659],
    motorTemp: 61,
    coverage: 65,
    scanned: 19,
    totalCells: 29,
    distanceToTarget: 1240,
    obstacleDistance: 32.8
  };
  const events: EventItem[] = [];
  const limit = Math.min(100, alerts.length);
  for (let i = 0; i < limit; i++) {
    events.push({
      id: alerts[i].id.slice(0, 100),
      time: alerts[i].at.slice(0, 40),
      type: 'warning',
      title: alerts[i].title.slice(0, 200),
      detail: (alerts[i].scope + '：' + alerts[i].detail).slice(0, 1000)
    });
  }
  return {
    is_simulated: true,
    sampled_at: new Date().toISOString(),
    task_id: 'T-S1-01',
    selected_task_id: null,
    route_id: 'S1-01-baseline',
    progress: 0.43,
    telemetry_mode: 'demo',
    telemetry: telemetry,
    live_telemetry: null,
    terrain: terrain,
    events: events
  };
}

/**
 * 与网页控制台相同的 90 格合成 DEM 增量算法，仅用于演示风险工具链路。
 * 保留当前网格，第二次注入计算的是相对前次的变化；不读取手机或飞行器传感器。
 */
export class DemoTerrainModel {
  private heights: number[] = [];
  private revision: number = 0;

  constructor() {
    for (let y = 0; y <= 90; y++) {
      for (let x = 0; x <= 90; x++) {
        this.heights.push(demoBaseHeight(x * 3000 / 90, y * 3000 / 90));
      }
    }
  }

  inject(): TerrainChange {
    this.revision += 1;
    let count = 0;
    let maxDelta = 0;
    let minX = 3000;
    let minY = 3000;
    let maxX = 0;
    let maxY = 0;
    for (let y = 52; y <= 63; y++) {
      for (let x = 63; x <= 74; x++) {
        const bulge = 26 * Math.exp(-((x - 68) * (x - 68) + (y - 57) * (y - 57)) / 20) *
          (this.revision % 2 === 1 ? 1 : 0.4);
        const height = demoBaseHeight(x * 3000 / 90, y * 3000 / 90) + bulge;
        const index = y * 91 + x;
        const delta = Math.abs(height - this.heights[index]);
        this.heights[index] = height;
        maxDelta = Math.max(maxDelta, delta);
        if (delta >= 2) {
          count += 1;
          minX = Math.min(minX, x * 3000 / 90);
          minY = Math.min(minY, y * 3000 / 90);
          maxX = Math.max(maxX, x * 3000 / 90);
          maxY = Math.max(maxY, y * 3000 / 90);
        }
      }
    }
    return {
      revision: this.revision,
      count: count,
      maxDelta: maxDelta,
      source: 'DEMO · 合成DEM增量（鸿蒙本地演示）',
      capturedAt: new Date().toISOString(),
      bounds: count === 0 ? null : { minX: minX, minY: minY, maxX: maxX, maxY: maxY }
    };
  }
}

function demoBaseHeight(x: number, y: number): number {
  const mountain = 185 * Math.exp(-((x - 2750) * (x - 2750) / 410000 +
    (y - 2620) * (y - 2620) / 230000));
  const hill = 95 * Math.exp(-((x - 260) * (x - 260) / 220000 +
    (y - 2600) * (y - 2600) / 290000));
  return 7 + mountain + hill + 3.5 * Math.sin(x / 260) * Math.cos(y / 300);
}
