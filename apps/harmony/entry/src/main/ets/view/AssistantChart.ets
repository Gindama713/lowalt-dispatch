import type { ChartSpec } from '../model/assistant_types';

/** Agent 图表只画服务端工具返回的数值，不补造缺失数据。 */
@Component
export struct AssistantChart {
  @Prop chart: ChartSpec | null = null;
  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private context: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private widthPx: number = 320;
  private heightPx: number = 220;
  private ready: boolean = false;

  build() {
    Canvas(this.context)
      .width('100%')
      .height(220)
      .backgroundColor('#F7FAF8')
      .borderRadius(8)
      .onReady(() => {
        this.ready = true;
        this.draw();
      })
      .onAreaChange((_old: Area, area: Area) => {
        this.widthPx = typeof area.width === 'number' ? area.width : 320;
        this.heightPx = typeof area.height === 'number' ? area.height : 220;
        this.draw();
      })
  }

  private draw(): void {
    if (!this.ready || this.chart === null || this.chart.data.length === 0) {
      return;
    }
    const ctx = this.context;
    ctx.clearRect(0, 0, this.widthPx, this.heightPx);
    ctx.fillStyle = '#F7FAF8';
    ctx.fillRect(0, 0, this.widthPx, this.heightPx);
    if (this.chart.type === 'pie') {
      this.drawPie();
    } else if (this.chart.type === 'line') {
      this.drawLine();
    } else {
      this.drawBars();
    }
  }

  private drawBars(): void {
    if (this.chart === null) {
      return;
    }
    const data = this.chart.data;
    const left = 36;
    const bottom = 58;
    const plotW = Math.max(1, this.widthPx - left - 16);
    const plotH = Math.max(1, this.heightPx - bottom - 18);
    let max = 0;
    for (let i = 0; i < data.length; i++) {
      max = Math.max(max, Math.abs(data[i].value));
    }
    max = Math.max(max, 0.0001);
    const slot = plotW / data.length;
    const ctx = this.context;
    for (let i = 0; i < data.length; i++) {
      const height = Math.abs(data[i].value) / max * plotH;
      ctx.fillStyle = '#0B6E4F';
      ctx.fillRect(left + i * slot + slot * 0.18, 18 + plotH - height, slot * 0.64, height);
      ctx.fillStyle = '#31433D';
      ctx.font = '10px sans-serif';
      ctx.fillText(String(data[i].value), left + i * slot + 3, 12 + plotH - height);
      ctx.fillText(shortLabel(data[i].label), left + i * slot + 3, this.heightPx - 30);
    }
    ctx.fillStyle = '#52655E';
    ctx.fillText(this.chart.unit, 8, 14);
  }

  private drawLine(): void {
    if (this.chart === null) {
      return;
    }
    const data = this.chart.data;
    const left = 36;
    const top = 24;
    const plotW = Math.max(1, this.widthPx - left - 20);
    const plotH = Math.max(1, this.heightPx - 76);
    let min = data[0].value;
    let max = data[0].value;
    for (let i = 1; i < data.length; i++) {
      min = Math.min(min, data[i].value);
      max = Math.max(max, data[i].value);
    }
    const range = Math.max(0.0001, max - min);
    const ctx = this.context;
    ctx.strokeStyle = '#D5E0DA';
    ctx.lineWidth = 1;
    ctx.strokeRect(left, top, plotW, plotH);
    ctx.beginPath();
    for (let i = 0; i < data.length; i++) {
      const x = left + (data.length === 1 ? plotW / 2 : i * plotW / (data.length - 1));
      const y = top + (max - data[i].value) / range * plotH;
      if (i === 0) {
        ctx.moveTo(x, y);
      } else {
        ctx.lineTo(x, y);
      }
    }
    ctx.strokeStyle = '#355C7D';
    ctx.lineWidth = 2;
    ctx.stroke();
    for (let i = 0; i < data.length; i++) {
      const x = left + (data.length === 1 ? plotW / 2 : i * plotW / (data.length - 1));
      const y = top + (max - data[i].value) / range * plotH;
      ctx.beginPath();
      ctx.arc(x, y, 3, 0, Math.PI * 2);
      ctx.fillStyle = '#0B6E4F';
      ctx.fill();
      if (i === 0 || i === data.length - 1 || data.length <= 6) {
        ctx.fillStyle = '#31433D';
        ctx.font = '10px sans-serif';
        ctx.fillText(shortLabel(data[i].label), Math.min(this.widthPx - 60, x), this.heightPx - 30);
      }
    }
    ctx.fillStyle = '#52655E';
    ctx.fillText('范围 ' + String(min) + '–' + String(max) + ' ' + this.chart.unit, 8, 14);
  }

  private drawPie(): void {
    if (this.chart === null) {
      return;
    }
    const data = this.chart.data;
    let total = 0;
    for (let i = 0; i < data.length; i++) {
      total += data[i].value;
    }
    if (total <= 0) {
      return;
    }
    const colors: string[] = ['#0B6E4F', '#355C7D', '#B54708', '#7C3AED', '#C43E3E', '#52796F'];
    const cx = this.widthPx * 0.32;
    const cy = this.heightPx * 0.48;
    const radius = Math.min(74, this.heightPx * 0.34);
    let angle = -Math.PI / 2;
    const ctx = this.context;
    for (let i = 0; i < data.length; i++) {
      const next = angle + data[i].value / total * Math.PI * 2;
      ctx.beginPath();
      ctx.moveTo(cx, cy);
      ctx.arc(cx, cy, radius, angle, next);
      ctx.closePath();
      ctx.fillStyle = colors[i % colors.length];
      ctx.fill();
      angle = next;
      ctx.fillStyle = colors[i % colors.length];
      ctx.fillRect(this.widthPx * 0.62, 22 + i * 26, 10, 10);
      ctx.fillStyle = '#31433D';
      ctx.font = '11px sans-serif';
      ctx.fillText(shortLabel(data[i].label) + ' ' + String(data[i].value), this.widthPx * 0.62 + 16, 32 + i * 26);
    }
  }
}

function shortLabel(value: string): string {
  return value.length > 12 ? value.slice(0, 11) + '…' : value;
}
