import { router } from '@kit.ArkUI';
import { fileIo as fs } from '@kit.CoreFileKit';
import { AlertStore } from '../client/AlertStore';
import { AppHost } from '../client/AppHost';
import { AssistantClient } from '../client/AssistantClient';
import { DrillSession } from '../client/DrillSession';
import { MapBridge } from '../client/MapBridge';
import { SettingsStore } from '../client/SettingsStore';
import { createDemoContext, DemoTerrainModel } from '../model/assistant_context';
import { parseAssistantDraft } from '../model/assistant_parse';
import type { JsonObject, JsonValue } from '../model/json_types';
import type {
  AssistantDraft,
  AssistantHealth,
  AssistantMapPin,
  AssistantPacket,
  AssistantResult,
  Capabilities,
  ChoiceOption,
  Clarification,
  ClarificationQuestion,
  DocumentExcerpt,
  GeoPlace,
  HistoryItem,
  IntakeConfirmation,
  PresentationBlock,
  PreviewRoute,
  RoutePointFocus,
  TerrainChange,
  ToolTrace,
  TurnRequest
} from '../model/assistant_types';
import { toolLabel } from '../model/assistant_types';
import { showNumber, showText } from '../model/show';
import { AssistantBlockView } from '../view/AssistantBlocks';
import { Drone3DBackground } from '../view/Drone3DBackground';
import { TopBar } from '../view/TopBar';

interface ChatMessage {
  id: string;
  role: string;
  text: string;
  state: string;
  traces: ToolTrace[];
  result: AssistantResult | null;
  confirmation: IntakeConfirmation | null;
  requestId: string;
}

interface PlaceFocus {
  name: string;
  point: number[];
}

function enuPoint(value: JsonValue): number[] | null {
  if (!Array.isArray(value) || value.length !== 2) {
    return null;
  }
  const point = value as JsonValue[];
  if (typeof point[0] !== 'number' || typeof point[1] !== 'number' ||
    !Number.isFinite(point[0]) || !Number.isFinite(point[1]) ||
    point[0] < 0 || point[0] > 3000 || point[1] < 0 || point[1] > 3000) {
    return null;
  }
  return [point[0], point[1]];
}

function flightPoint(message: ChatMessage): number[] | null {
  if (message.result === null) {
    return null;
  }
  for (let i = 0; i < message.result.traces.length; i++) {
    const trace = message.result.traces[i];
    if (trace.name === 'get_flight_status') {
      return enuPoint(trace.result['point']);
    }
  }
  return null;
}

function placePoints(message: ChatMessage): PlaceFocus[] {
  const found: PlaceFocus[] = [];
  if (message.result === null) {
    return found;
  }
  for (let i = 0; i < message.result.traces.length; i++) {
    const trace = message.result.traces[i];
    if (trace.name !== 'list_places' || !Array.isArray(trace.result['places'])) {
      continue;
    }
    const rows = trace.result['places'] as JsonValue[];
    for (let j = 0; j < rows.length; j++) {
      if (rows[j] === null || typeof rows[j] !== 'object' || Array.isArray(rows[j])) {
        continue;
      }
      const place = rows[j] as JsonObject;
      const point = enuPoint(place['point']);
      if (typeof place['name'] === 'string' && point !== null) {
        found.push({ name: place['name'], point: point });
      }
    }
  }
  return found;
}

@Entry
@Component
struct AgentPage {
  @State messages: ChatMessage[] = [];
  @State input: string = '';
  @State draft: AssistantDraft | null = null;
  @State health: AssistantHealth | null = null;
  @State capabilities: Capabilities | null = null;
  @State connection: string = 'checking';
  @State busy: boolean = false;
  @State webSearch: boolean = false;
  @State errorText: string = '';
  @State savedSignature: string = '';
  @State expandedTrace: string = '';
  @State preview: PreviewRoute | null = null;
  @State confirmWhen: string = '';
  @State confirmPayload: string = '';
  @State confirmPriority: string = 'P2';
  @State originOverride: GeoPlace | null = null;
  @State destinationOverride: GeoPlace | null = null;
  @State candidateField: string = '';
  @State placeQuery: string = '';
  @State placeCandidates: GeoPlace[] = [];
  @State searchingPlace: boolean = false;
  @State clearArmed: boolean = false;
  @State terrain: TerrainChange | null = null;
  private client: AssistantClient | null = null;
  private terrainModel: DemoTerrainModel = new DemoTerrainModel();
  private scroller: Scroller = new Scroller();
  private confirmationSignature: string = '';
  private confirmationId: string = '';

  aboutToAppear(): void {
    try {
      this.client = new AssistantClient(SettingsStore.load().assistantBase);
      const saved = SettingsStore.readAssistantDraft();
      if (saved.length > 0) {
        this.draft = parseAssistantDraft(JSON.parse(saved));
        this.savedSignature = this.draft === null ? '' : JSON.stringify(this.draft);
      }
      this.refresh();
    } catch (err) {
      this.connection = 'offline';
      this.errorText = AlertStore.recordFromError('调度助手', err as Object);
    }
  }

  aboutToDisappear(): void {
    if (this.client !== null) {
      this.client.cancel();
    }
  }

  private refresh(): void {
    if (this.client === null) {
      return;
    }
    this.connection = 'checking';
    this.client.health().then((health: AssistantHealth) => {
      this.health = health;
      this.connection = 'online';
    }).catch((err: Object) => {
      this.connection = 'offline';
      this.errorText = AlertStore.recordFromError('助手连接', err);
    });
    this.client.capabilities().then((value: Capabilities) => {
      this.capabilities = value;
    }).catch((_err: Object) => {
      this.capabilities = null;
    });
  }

  private updateMessage(id: string, text: string, state: string, traces: ToolTrace[], result: AssistantResult | null): void {
    const next: ChatMessage[] = [];
    for (let i = 0; i < this.messages.length; i++) {
      const old = this.messages[i];
      if (old.id === id) {
        next.push({
          id: old.id,
          role: old.role,
          text: text,
          state: state,
          traces: traces,
          result: result,
          confirmation: old.confirmation,
          requestId: old.requestId
        });
      } else {
        next.push(old);
      }
    }
    this.messages = next;
  }

  private currentMessage(id: string): ChatMessage | null {
    for (let i = 0; i < this.messages.length; i++) {
      if (this.messages[i].id === id) {
        return this.messages[i];
      }
    }
    return null;
  }

  private send(value: string, confirmation: IntakeConfirmation | null = null, requestId: string = ''): void {
    const question = value.trim();
    if (this.client === null || this.busy || question.length === 0 || question.length > 3000) {
      return;
    }
    const actualRequestId = requestId.length === 0 ? newUuid() : requestId;
    const assistantId = newUuid();
    const history: HistoryItem[] = [];
    const done = this.messages.filter((item: ChatMessage) => item.state === 'done' && item.text.length > 0).slice(-14);
    for (let i = 0; i < done.length; i++) {
      history.push({ role: done[i].role, content: done[i].text.slice(0, 6000) });
    }
    const user: ChatMessage = {
      id: newUuid(),
      role: 'user',
      text: question,
      state: 'done',
      traces: [],
      result: null,
      confirmation: confirmation,
      requestId: actualRequestId
    };
    const pending: ChatMessage = {
      id: assistantId,
      role: 'assistant',
      text: '',
      state: 'pending',
      traces: [],
      result: null,
      confirmation: null,
      requestId: actualRequestId
    };
    this.messages = [...this.messages, user, pending].slice(-60);
    this.input = '';
    this.busy = true;
    this.errorText = '';
    this.clearArmed = false;
    const request: TurnRequest = {
      request_id: actualRequestId,
      text: question,
      history: history,
      draft: this.draft,
      context: createDemoContext(AlertStore.list(), this.terrain),
      web_search: this.webSearch,
      confirmation: confirmation
    };
    this.client.turn(request, (packet: AssistantPacket) => {
      const message = this.currentMessage(assistantId);
      if (message === null) {
        return;
      }
      const traces = [...message.traces];
      if (packet.type === 'tool_start') {
        traces.push({
          id: packet.id,
          name: packet.name,
          status: 'running',
          elapsed_ms: 0,
          source: '',
          arguments: {},
          result: {}
        });
      } else if (packet.type === 'tool_result' && packet.trace !== null) {
        for (let i = 0; i < traces.length; i++) {
          if (traces[i].id === packet.trace.id) {
            traces[i] = packet.trace;
          }
        }
      }
      this.updateMessage(assistantId, message.text, message.state, traces, message.result);
      this.scroller.scrollEdge(Edge.Bottom);
    }).then((result: AssistantResult) => {
      const message = this.currentMessage(assistantId);
      this.updateMessage(assistantId, result.text, 'done', result.traces, result);
      this.busy = false;
      this.connection = 'online';
      this.health = {
        provider: result.provider,
        status: 'ok',
        model_configured: result.provider === 'maas',
        dispatch_enabled: false,
        protocol: 'aeris-assistant-1'
      };
      if (result.draft !== null && JSON.stringify(result.draft) !== JSON.stringify(this.draft)) {
        this.clearPreview();
      }
      this.draft = result.draft;
      if (result.route !== null) {
        this.preview = result.route;
      }
      if (result.clarification !== null) {
        this.prepareConfirmation(result.clarification);
      }
      if (message !== null) {
        this.scroller.scrollEdge(Edge.Bottom);
      }
    }).catch((err: Object) => {
      const message = this.currentMessage(assistantId);
      const traces = message === null ? [] : message.traces.map((trace: ToolTrace) => {
        if (trace.status === 'running') {
          return {
            id: trace.id,
            name: trace.name,
            status: 'error',
            elapsed_ms: trace.elapsed_ms,
            source: trace.source,
            arguments: trace.arguments,
            result: trace.result
          } as ToolTrace;
        }
        return trace;
      });
      const reason = err instanceof Error ? err.message : '助手请求失败';
      this.updateMessage(assistantId, reason, 'error', traces, null);
      this.busy = false;
    });
  }

  private stop(): void {
    if (this.client !== null) {
      this.client.cancel();
    }
    this.busy = false;
    const next: ChatMessage[] = [];
    for (let i = 0; i < this.messages.length; i++) {
      const old = this.messages[i];
      if (old.state === 'pending') {
        next.push({
          id: old.id,
          role: old.role,
          text: '已停止本轮请求。若工单已经保存，可使用相同请求标识重试获取原结果。',
          state: 'error',
          traces: old.traces,
          result: old.result,
          confirmation: old.confirmation,
          requestId: old.requestId
        });
      } else {
        next.push(old);
      }
    }
    this.messages = next;
  }

  private retry(message: ChatMessage): void {
    const index = this.messages.indexOf(message);
    if (index > 0) {
      const previous = this.messages[index - 1];
      if (previous.role === 'user') {
        this.send(previous.text, previous.confirmation, previous.requestId);
      }
    }
  }

  private prepareConfirmation(data: Clarification): void {
    this.originOverride = null;
    this.destinationOverride = null;
    this.placeCandidates = [];
    this.candidateField = '';
    this.confirmWhen = data.scheduled_for === null ? '' : toUtc8Input(data.scheduled_for);
    const scheduledQuestion = data.questions.find((item) => item.field === 'scheduled_for');
    if (this.confirmWhen.length === 0 && scheduledQuestion !== undefined && scheduledQuestion.current !== null) {
      this.confirmWhen = toUtc8Input(scheduledQuestion.current);
    }
    this.confirmPayload = data.payload_kg === null ? '' : String(data.payload_kg);
    this.confirmPriority = data.priority === 'P1' ? 'P1' : 'P2';
  }

  private effectivePin(pin: AssistantMapPin): GeoPlace | null {
    const override = pin.field === 'origin' ? this.originOverride : this.destinationOverride;
    if (override !== null) {
      return override;
    }
    if (pin.point !== null && pin.crs === 'EPSG:4326') {
      return {
        name: pin.name,
        address: pin.address,
        point: pin.point,
        source: pin.source,
        capturedAt: ''
      };
    }
    return null;
  }

  private searchPlace(field: string, pin: AssistantMapPin): void {
    this.candidateField = field;
    this.placeQuery = pin.name;
    this.placeCandidates = [];
    this.runPlaceSearch();
  }

  private runPlaceSearch(): void {
    if (this.client === null || this.placeQuery.trim().length < 2 || this.searchingPlace) {
      return;
    }
    this.searchingPlace = true;
    this.errorText = '';
    this.client.searchPlaces(this.placeQuery).then((result) => {
      this.placeCandidates = result.places;
      this.searchingPlace = false;
      if (result.places.length === 0) {
        this.errorText = result.note.length > 0 ? result.note : '没有找到匹配地点，请改用更完整的名称。';
      }
    }).catch((err: Object) => {
      this.searchingPlace = false;
      this.errorText = AlertStore.recordFromError('地点搜索', err);
    });
  }

  private choosePlace(place: GeoPlace): void {
    if (this.candidateField === 'origin') {
      this.originOverride = place;
    } else {
      this.destinationOverride = place;
    }
    this.placeCandidates = [];
    this.candidateField = '';
  }

  private submitConfirmation(data: Clarification): void {
    let origin: GeoPlace | null = null;
    let destination: GeoPlace | null = null;
    for (let i = 0; i < data.map_pins.length; i++) {
      const pin = data.map_pins[i];
      if (pin.field === 'origin') {
        origin = this.effectivePin(pin);
      } else if (pin.field === 'destination') {
        destination = this.effectivePin(pin);
      }
    }
    const payload = Number(this.confirmPayload);
    if (origin === null || destination === null || !validLocalSchedule(this.confirmWhen) ||
      !Number.isFinite(payload) || payload < 0 || payload > 100) {
      this.errorText = '确认前需要完整时间、两个 WGS84 地点和 0–100 kg 载荷；系统不会猜缺失字段。';
      return;
    }
    const scheduled = this.confirmWhen + ':00+08:00';
    const text = '确认创建任务工单：' + origin.name + ' → ' + destination.name + '，' +
      this.confirmWhen.replace('T', ' ') + ' UTC+8，载荷 ' + String(payload) + ' 公斤，优先级 ' + this.confirmPriority + '。';
    const signature = JSON.stringify([origin.name, origin.point, destination.name, destination.point, scheduled, payload,
      this.confirmPriority]);
    if (signature !== this.confirmationSignature) {
      this.confirmationSignature = signature;
      this.confirmationId = newUuid();
    }
    const confirmation: IntakeConfirmation = {
      confirmation_id: this.confirmationId,
      text: text,
      origin: origin.name,
      destination: destination.name,
      origin_point: origin.point,
      destination_point: destination.point,
      scheduled_for: scheduled,
      payload_kg: payload,
      priority: this.confirmPriority
    };
    this.send(text, confirmation);
  }

  private updateDraft(field: string, value: string): void {
    if (this.draft === null) {
      return;
    }
    const next: AssistantDraft = {
      name: this.draft.name,
      origin: this.draft.origin,
      destination: this.draft.destination,
      payload_kg: this.draft.payload_kg,
      priority: this.draft.priority
    };
    if (field === 'name') {
      next.name = value;
    } else if (field === 'origin') {
      next.origin = value.length === 0 ? null : value;
    } else if (field === 'destination') {
      next.destination = value.length === 0 ? null : value;
    } else if (field === 'payload') {
      const parsed = Number(value);
      next.payload_kg = value.length > 0 && Number.isFinite(parsed) && parsed >= 0 && parsed <= 100 ? parsed : null;
    } else {
      next.priority = value === 'P1' ? 'P1' : 'P2';
    }
    this.draft = next;
    this.clearPreview();
  }

  private draftComplete(): boolean {
    return this.draft !== null && this.draft.name.trim().length > 0 && this.draft.origin !== null &&
      this.draft.origin.trim().length > 0 && this.draft.destination !== null && this.draft.destination.trim().length > 0 &&
      this.draft.payload_kg !== null;
  }

  private saveDraft(): void {
    if (this.draft === null || !this.draftComplete()) {
      return;
    }
    SettingsStore.writeAssistantDraft(JSON.stringify(this.draft));
    this.savedSignature = JSON.stringify(this.draft);
    this.errorText = '任务草稿已保存在本机。它不是正式 Task，也没有下发飞控。';
  }

  private showPreview(route: PreviewRoute): void {
    this.preview = route;
    MapBridge.setPreview(route);
    router.pushUrl({ url: 'pages/MapPage' });
  }

  private showFocus(point: number[], label: string): void {
    MapBridge.setFocus(point, label);
    router.pushUrl({ url: 'pages/MapPage' });
  }

  private locateRoutePoint(target: RoutePointFocus): void {
    if (!DrillSession.focusWaypoint(target)) {
      this.errorText = DrillSession.consumeNotice();
      return;
    }
    const evidence = DrillSession.getEvidence();
    if (evidence !== null && evidence.drawOnEnu) {
      MapBridge.setFocus(evidence.point, '航点 ' + String(evidence.waypoint) + ' · 规划演练');
    }
    router.pushUrl({
      url: 'pages/MapPage',
      params: { taskId: DrillSession.getTaskId(), routeId: target.route_id }
    });
  }

  private injectDemoTerrain(): void {
    this.terrain = this.terrainModel.inject();
    AlertStore.add('demo_terrain', '已注入演示地形变化', 'REV ' + String(this.terrain.revision) + ' · ' +
      String(this.terrain.count) + ' 个网格 · 最大 Δ ' + String(this.terrain.maxDelta) + ' m。非实测。', '调度助手');
    this.errorText = '演示地形 REV ' + String(this.terrain.revision) + ' 已就绪，可让 Agent 分析变化影响。';
  }

  private clearPreview(): void {
    this.preview = null;
    MapBridge.setPreview(null);
  }

  private clear(): void {
    if (!this.clearArmed) {
      this.clearArmed = true;
      return;
    }
    this.messages = [];
    this.draft = null;
    this.savedSignature = '';
    this.clearPreview();
    SettingsStore.writeAssistantDraft('');
    this.clearArmed = false;
  }

  private exportConversation(): void {
    try {
      const body = JSON.stringify({
        schema: 'aeris-assistant-1',
        is_simulated: true,
        exported_at: new Date().toISOString(),
        provider: this.health === null ? 'unconnected' : this.health.provider,
        messages: this.messages,
        draft: this.draft,
        dispatch_enabled: false
      }, null, 2);
      const path = AppHost.requireContext().filesDir + '/aeris-assistant-DEMO-' + String(Date.now()) + '.json';
      const file = fs.openSync(path, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
      fs.writeSync(file.fd, body);
      fs.closeSync(file);
      this.errorText = '对话与工具记录已导出到应用文件目录：' + path;
    } catch (err) {
      this.errorText = AlertStore.recordFromError('导出助手记录', err as Object);
    }
  }

  @Builder
  traceView(trace: ToolTrace) {
    Column() {
      Row() {
        Text(trace.status === 'running' ? '…' : trace.status === 'error' ? '!' : '✓')
          .fontSize(12)
          .fontColor(trace.status === 'error' ? '#B42318' : '#0B6E4F')
        Text(toolLabel(trace.name))
          .layoutWeight(1)
          .fontSize(12)
          .margin({ left: 6 })
        Text(trace.status === 'running' ? '处理中' : String(trace.elapsed_ms) + ' ms')
          .fontSize(11)
          .fontColor('#52655E')
      }
      .width('100%')
      .onClick(() => {
        this.expandedTrace = this.expandedTrace === trace.id ? '' : trace.id;
      })
      if (this.expandedTrace === trace.id) {
        Text(trace.source)
          .width('100%')
          .fontSize(11)
          .fontColor('#52655E')
          .margin({ top: 4 })
        Text(JSON.stringify({ arguments: trace.arguments, result: trace.result }, null, 2))
          .width('100%')
          .maxLines(18)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .fontSize(11)
          .fontFamily('monospace')
          .fontColor('#31433D')
          .backgroundColor('#F2F5F3')
          .padding(8)
          .borderRadius(6)
          .margin({ top: 4 })
      }
    }
    .width('100%')
    .padding(7)
    .margin({ top: 5 })
    .backgroundColor('#F7FAF8')
    .borderRadius(7)
  }

  @Builder
  documentView(doc: DocumentExcerpt) {
    Column() {
      Text(doc.heading)
        .width('100%')
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
      Text(doc.path + ' · 第 ' + String(doc.start_line) + '–' + String(doc.end_line) + ' 行 · ' + doc.revision)
        .width('100%')
        .fontSize(11)
        .fontColor('#52655E')
        .margin({ top: 3 })
      Text(doc.text)
        .width('100%')
        .fontSize(11)
        .lineHeight(17)
        .fontColor('#3D4A45')
        .margin({ top: 5 })
    }
    .width('100%')
    .padding(10)
    .margin({ top: 6 })
    .backgroundColor('#EEF3F8')
    .borderRadius(8)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  clarificationView(data: Clarification) {
    Column() {
      Text('待确认 · AI 任务工单')
        .width('100%')
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
      Text(data.summary)
        .width('100%')
        .fontSize(12)
        .lineHeight(18)
        .margin({ top: 6 })
      ForEach(data.questions, (question: ClarificationQuestion, index: number) => {
        Column() {
          Text(String(index + 1) + '. ' + question.question)
            .width('100%')
            .fontSize(12)
            .margin({ top: 5 })
          ForEach(question.options, (option: ChoiceOption) => {
            Button(option.label)
              .height(32)
              .margin({ top: 5 })
              .backgroundColor('#355C7D')
              .enabled(!this.busy)
              .onClick(() => {
                this.send(option.value);
              })
          }, (option: ChoiceOption) => option.label)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }, (question: ClarificationQuestion, index: number) => question.field + String(index))
      ForEach(data.map_pins, (pin: AssistantMapPin) => {
        Column() {
          Text((pin.field === 'origin' ? '起点' : '终点') + ' · ' + pin.name)
            .width('100%')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
          Text(this.effectivePin(pin) === null ? '尚无 WGS84 坐标，助手不会猜' :
            JSON.stringify(this.effectivePin(pin)!.point) + ' · ' + this.effectivePin(pin)!.source)
            .width('100%')
            .fontSize(11)
            .fontColor('#52655E')
            .margin({ top: 3 })
          Button('搜索真实地点坐标')
            .width('100%')
            .height(34)
            .margin({ top: 5 })
            .backgroundColor('#355C7D')
            .onClick(() => {
              this.searchPlace(pin.field, pin);
            })
        }
        .width('100%')
        .padding(8)
        .margin({ top: 6 })
        .backgroundColor('#F7FAF8')
        .borderRadius(7)
        .alignItems(HorizontalAlign.Start)
      }, (pin: AssistantMapPin) => pin.field)
      if (this.candidateField.length > 0) {
        TextInput({ text: this.placeQuery, placeholder: '输入城市与地点，显式发起搜索' })
          .height(40)
          .margin({ top: 8 })
          .onChange((value: string) => {
            this.placeQuery = value;
          })
        Button(this.searchingPlace ? '搜索中…' : '搜索')
          .width('100%')
          .height(34)
          .margin({ top: 5 })
          .enabled(!this.searchingPlace)
          .onClick(() => {
            this.runPlaceSearch();
          })
        ForEach(this.placeCandidates, (place: GeoPlace, index: number) => {
          Button(place.name + '\n' + place.address + '\n' + JSON.stringify(place.point))
            .width('100%')
            .constraintSize({ minHeight: 48 })
            .fontSize(11)
            .margin({ top: 5 })
            .backgroundColor('#52655E')
            .onClick(() => {
              this.choosePlace(place);
            })
        }, (place: GeoPlace, index: number) => String(index) + place.name + JSON.stringify(place.point))
      }
      if (data.weather_note.length > 0) {
        Text(data.weather_note)
          .width('100%')
          .fontSize(11)
          .fontColor('#7A4E00')
          .margin({ top: 6 })
      }
      TextInput({ text: this.confirmWhen, placeholder: '起飞时间：YYYY-MM-DDTHH:mm（UTC+8）' })
        .height(40)
        .margin({ top: 8 })
        .onChange((value: string) => {
          this.confirmWhen = value;
        })
      TextInput({ text: this.confirmPayload, placeholder: '载荷 kg（0–100）' })
        .height(40)
        .margin({ top: 6 })
        .onChange((value: string) => {
          this.confirmPayload = value;
        })
      Row({ space: 8 }) {
        Button('P2 常规')
          .layoutWeight(1)
          .backgroundColor(this.confirmPriority === 'P2' ? '#0B6E4F' : '#82908A')
          .onClick(() => {
            this.confirmPriority = 'P2';
          })
        Button('P1 应急')
          .layoutWeight(1)
          .backgroundColor(this.confirmPriority === 'P1' ? '#B54708' : '#82908A')
          .onClick(() => {
            this.confirmPriority = 'P1';
          })
      }
      .width('100%')
      .margin({ top: 6 })
      Button('确认并创建任务工单')
        .width('100%')
        .margin({ top: 8 })
        .backgroundColor('#0B6E4F')
        .enabled(!this.busy)
        .onClick(() => {
          this.submitConfirmation(data);
        })
      Text('工单只做记录，不进入 M3，不产生飞控指令。地点搜索由你显式发起，结果仍需人工选择。')
        .width('100%')
        .fontSize(11)
        .fontColor('#7A4E00')
        .margin({ top: 6 })
    }
    .width('100%')
    .padding(12)
    .margin({ top: 8 })
    .backgroundColor('#FFF8E8')
    .border({ width: 1, color: '#E7C56B' })
    .borderRadius(10)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  messageView(message: ChatMessage) {
    Column() {
      Text(message.role === 'assistant' ? '调度助手' : '你')
        .width('100%')
        .fontSize(11)
        .fontWeight(FontWeight.Medium)
        .fontColor(message.role === 'assistant' ? '#0B6E4F' : '#355C7D')
      ForEach(message.traces, (trace: ToolTrace) => {
        this.traceView(trace)
      }, (trace: ToolTrace) => trace.id)
      if (message.text.length > 0) {
        Text(message.text)
          .width('100%')
          .fontSize(13)
          .lineHeight(20)
          .fontColor('#10231E')
          .margin({ top: 6 })
      }
      if (message.state === 'pending') {
        Text('正在根据工具结果处理…')
          .width('100%')
          .fontSize(11)
          .fontColor('#52655E')
          .margin({ top: 6 })
      }
      if (message.result !== null) {
        if (flightPoint(message) !== null) {
          Button('定位演示轨迹位置')
            .height(30)
            .fontSize(11)
            .margin({ top: 5 })
            .backgroundColor('#355C7D')
            .onClick(() => {
              this.showFocus(flightPoint(message)!, 'AER-01 · 演示轨迹位置');
            })
        }
        ForEach(placePoints(message), (place: PlaceFocus) => {
          Button('定位 · ' + place.name)
            .height(30)
            .fontSize(11)
            .margin({ top: 5 })
            .backgroundColor('#52655E')
            .onClick(() => {
              this.showFocus(place.point, place.name);
            })
        }, (place: PlaceFocus) => place.name + JSON.stringify(place.point))
        ForEach(message.result.documents, (doc: DocumentExcerpt) => {
          this.documentView(doc)
        }, (doc: DocumentExcerpt) => doc.path + String(doc.start_line))
        if (message.result.presentation !== null) {
          ForEach(message.result.presentation.blocks, (block: PresentationBlock) => {
            AssistantBlockView({
              block: block,
              onRoute: (route: PreviewRoute) => {
                this.showPreview(route);
              },
              canFocus: (target: RoutePointFocus): boolean => DrillSession.canFocus(target),
              onRoutePointFocus: (target: RoutePointFocus): void => {
                this.locateRoutePoint(target);
              }
            })
          }, (block: PresentationBlock, index: number) => String(index) + block.type + block.title)
        }
        if (message.result.task_status !== null) {
          Column() {
            Text(message.result.task_status!.planning_label)
              .width('100%')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
            Text('任务：' + message.result.task_status!.task_id + '\n场景：' + message.result.task_status!.scenario_id +
              '\n版本：' + showText(message.result.task_status!.plan_version) + '\n执行：' +
              showText(message.result.task_status!.execution_label) + '\nACK：' +
              (message.result.task_status!.ack_accepted === null ? '暂无' : String(message.result.task_status!.ack_accepted)))
              .width('100%')
              .fontSize(11)
              .lineHeight(17)
              .margin({ top: 4 })
          }
          .width('100%')
          .padding(10)
          .margin({ top: 8 })
          .backgroundColor('#EEF3F8')
          .borderRadius(8)
          .alignItems(HorizontalAlign.Start)
        }
        if (message.result.risk !== null) {
          Column() {
            Text('变化影响核查 · ' + message.result.risk!.status)
              .width('100%')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
            Text('REV ' + showNumber(message.result.risk!.terrain_revision) + ' · 平面交叠航段：' +
              String(message.result.risk!.affected_segments.length) + '\n剩余交叠航段：' +
              showNumber(message.result.risk!.remaining_segment_count) + '\n' + message.result.risk!.limitation +
              '\n来源：' + message.result.risk!.source + (message.result.risk!.stale ? '\n当前地形数据已过期。' : ''))
              .width('100%')
              .fontSize(11)
              .lineHeight(17)
              .margin({ top: 4 })
            if (message.result.risk!.focus_point !== null) {
              Button('定位地形变化区域')
                .height(30)
                .fontSize(11)
                .margin({ top: 6 })
                .backgroundColor('#B54708')
                .onClick(() => {
                  this.showFocus(message.result!.risk!.focus_point!, '地形变化区域 · 演示');
                })
            }
          }
          .width('100%')
          .padding(10)
          .margin({ top: 8 })
          .backgroundColor('#FFF4E8')
          .borderRadius(8)
          .alignItems(HorizontalAlign.Start)
          if (message.result.risk!.status === 'no_change_data') {
            Button('注入一次演示地形变化')
              .height(32)
              .fontSize(11)
              .margin({ top: 6 })
              .backgroundColor('#355C7D')
              .enabled(!this.busy)
              .onClick(() => {
                this.injectDemoTerrain();
              })
          }
        }
        if (message.result.clarification !== null) {
          this.clarificationView(message.result.clarification)
        }
        Text((message.result.provider === 'maas' ? 'MODEL + TOOLS' : 'LOCAL RULES') + ' · ' +
          message.result.turn_id.slice(0, 8) + ' · 仿真 · 下发关闭')
          .width('100%')
          .fontSize(11)
          .fontColor('#52655E')
          .margin({ top: 7 })
      }
      if (message.state === 'error') {
        Button('重试本轮问题')
          .height(32)
          .margin({ top: 7 })
          .backgroundColor('#B54708')
          .enabled(!this.busy)
          .onClick(() => {
            this.retry(message);
          })
      }
    }
    .width(message.role === 'assistant' ? '96%' : '88%')
    .padding(12)
    .margin({ top: 8 })
    .backgroundColor(message.role === 'assistant' ? '#F2FFFFFF' : '#E4F0FA')
    .borderRadius(12)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  draftCard() {
    if (this.draft !== null) {
      Column() {
        Text('任务草稿 · 待确认')
          .width('100%')
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
        TextInput({ text: this.draft.name, placeholder: '任务名称' })
          .height(40)
          .margin({ top: 7 })
          .onChange((value: string) => {
            this.updateDraft('name', value);
          })
        TextInput({ text: this.draft.origin === null ? '' : this.draft.origin, placeholder: '起点（登记地点）' })
          .height(40)
          .margin({ top: 6 })
          .onChange((value: string) => {
            this.updateDraft('origin', value);
          })
        TextInput({ text: this.draft.destination === null ? '' : this.draft.destination, placeholder: '终点（登记地点）' })
          .height(40)
          .margin({ top: 6 })
          .onChange((value: string) => {
            this.updateDraft('destination', value);
          })
        TextInput({ text: this.draft.payload_kg === null ? '' : String(this.draft.payload_kg), placeholder: '载荷 kg' })
          .height(40)
          .margin({ top: 6 })
          .onChange((value: string) => {
            this.updateDraft('payload', value);
          })
        Row({ space: 8 }) {
          Button('P2 常规')
            .layoutWeight(1)
            .backgroundColor(this.draft.priority === 'P2' ? '#0B6E4F' : '#82908A')
            .onClick(() => {
              this.updateDraft('priority', 'P2');
            })
          Button('P1 应急')
            .layoutWeight(1)
            .backgroundColor(this.draft.priority === 'P1' ? '#B54708' : '#82908A')
            .onClick(() => {
              this.updateDraft('priority', 'P1');
            })
        }
        .width('100%')
        .margin({ top: 6 })
        Text('机型、能量与独立安全校验仍需补充；保存草稿不代表正式下发。修改草稿会使旧路线预览失效。')
          .width('100%')
          .fontSize(11)
          .fontColor('#7A4E00')
          .margin({ top: 7 })
        Button('预览几何路线')
          .width('100%')
          .height(38)
          .margin({ top: 8 })
          .backgroundColor('#355C7D')
          .enabled(this.draftComplete() && !this.busy)
          .onClick(() => {
            this.send('预览当前任务草稿的几何路线');
          })
        Button(this.savedSignature === JSON.stringify(this.draft) ? '草稿已保存在本机' : '保存本机草稿')
          .width('100%')
          .height(38)
          .margin({ top: 6 })
          .backgroundColor('#0B6E4F')
          .enabled(this.draftComplete() && this.savedSignature !== JSON.stringify(this.draft))
          .onClick(() => {
            this.saveDraft();
          })
      }
      .width('100%')
      .padding(12)
      .margin({ top: 10 })
      .backgroundColor('#F0F7F3')
      .border({ width: 1, color: '#A9C9BA' })
      .borderRadius(12)
      .alignItems(HorizontalAlign.Start)
    }
  }

  build() {
    Stack() {
      Drone3DBackground({ scrimColor: '#5207121C' })
      Column() {
        TopBar({ title: 'AERIS 调度助手', showBack: true })
        Row() {
          Text(this.connection === 'checking' ? '检查助手服务…' : this.connection === 'offline' ? '助手服务未连接' :
            this.health !== null && this.health.provider === 'maas' ? '华为云模型接口 · 工具模式' : '本地规则模式 · 模型未接入')
            .layoutWeight(1)
            .fontSize(11)
            .fontColor(this.connection === 'offline' ? '#B42318' : '#D9ECF5')
          Button('刷新')
            .height(30)
            .fontSize(11)
            .backgroundColor('#355C7D')
            .onClick(() => {
              this.refresh();
            })
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 5, bottom: 5 })
        if (this.errorText.length > 0) {
          Text(this.errorText)
            .width('100%')
            .fontSize(11)
            .fontColor('#7A4E00')
            .backgroundColor('#E6FFF4D6')
            .padding(8)
        }
        Scroll(this.scroller) {
          Column() {
            if (this.messages.length === 0) {
              Text('把意图，变成下一步。')
                .width('100%')
                .fontSize(22)
                .fontWeight(FontWeight.Medium)
                .fontColor('#10231E')
                .margin({ top: 14 })
              Text('创建配送任务、查询状态、检索项目文档、预览真实 A* 几何路线、分析变化影响。')
                .width('100%')
                .fontSize(13)
                .lineHeight(20)
                .fontColor('#3D4A45')
                .margin({ top: 8 })
              Text('已接入：\n' + (this.capabilities === null ? '能力清单加载中…' : this.capabilities.available.join('\n')))
                .width('100%')
                .fontSize(11)
                .lineHeight(17)
                .padding(10)
                .margin({ top: 10 })
                .backgroundColor('#E6F7F0')
                .borderRadius(8)
              Text('尚未接入：\n' + (this.capabilities === null ? '—' : this.capabilities.pending.join('\n')))
                .width('100%')
                .fontSize(11)
                .lineHeight(17)
                .padding(10)
                .margin({ top: 8 })
                .backgroundColor('#FFF4D6')
                .borderRadius(8)
              Text('可试：从医疗物资中转站到北区应急中心，配送 1 公斤药品。\n所有工具结果都显示来源；重要操作必须确认。')
                .width('100%')
                .fontSize(11)
                .lineHeight(18)
                .fontColor('#52655E')
                .margin({ top: 10 })
            }
            ForEach(this.messages, (message: ChatMessage) => {
              this.messageView(message)
            }, (message: ChatMessage) => message.id)
            if (this.terrain !== null) {
              Column() {
                Text('演示地形 REV ' + String(this.terrain.revision) + ' · ' + String(this.terrain.count) +
                  ' 个网格 · 最大 Δ ' + String(this.terrain.maxDelta) + ' m')
                  .width('100%')
                  .fontSize(12)
                  .fontColor('#7A4E00')
                Button('分析这次演示变化对航线的影响')
                  .width('100%')
                  .height(36)
                  .margin({ top: 7 })
                  .backgroundColor('#B54708')
                  .enabled(!this.busy)
                  .onClick(() => {
                    this.send('分析最新地形变化对当前航线的影响');
                  })
                Text('合成 DEM，仅用于验证工具链路；不是实测地形、碰撞判定或净空结论。')
                  .width('100%')
                  .fontSize(11)
                  .fontColor('#7A4E00')
                  .margin({ top: 5 })
              }
              .width('100%')
              .padding(10)
              .margin({ top: 8 })
              .backgroundColor('#FFF4D6')
              .borderRadius(8)
              .alignItems(HorizontalAlign.Start)
            }
            this.draftCard()
            if (this.preview !== null) {
              Column() {
                Text('几何路线预览 · A*')
                  .width('100%')
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                Text('长度 ' + String(this.preview.length_m) + ' m · ' + String(this.preview.waypoint_count) + ' 航点\n' +
                  this.preview.assumptions)
                  .width('100%')
                  .fontSize(11)
                  .lineHeight(17)
                  .margin({ top: 5 })
                Button('地图展示预览')
                  .width('100%')
                  .height(44)
                  .margin({ top: 7 })
                  .backgroundColor('#7C3AED')
                  .onClick(() => {
                    this.showPreview(this.preview!);
                  })
                Button('清除预览')
                  .width('100%')
                  .height(34)
                  .margin({ top: 5 })
                  .backgroundColor('#82908A')
                  .onClick(() => {
                    this.clearPreview();
                  })
              }
              .width('100%')
              .padding(12)
              .margin({ top: 10 })
              .backgroundColor('#F1EBFA')
              .borderRadius(12)
              .alignItems(HorizontalAlign.Start)
            }
            if (this.messages.length > 0) {
              Row({ space: 6 }) {
                Button('查询状态').layoutWeight(1).fontSize(11).enabled(!this.busy).onClick(() => {
                  this.send('查询当前飞行状态');
                })
                Button('地点列表').layoutWeight(1).fontSize(11).enabled(!this.busy).onClick(() => {
                  this.send('列出已登记地点');
                })
                Button('记录摘要').layoutWeight(1).fontSize(11).enabled(!this.busy).onClick(() => {
                  this.send('总结本次任务记录');
                })
              }
              .width('100%')
              .margin({ top: 10 })
            }
          }
          .width('100%')
          .padding(14)
          .alignItems(HorizontalAlign.Start)
        }
        .layoutWeight(1)
        .scrollBar(BarState.Auto)
        Column() {
          TextArea({ text: this.input, placeholder: '描述任务，或询问当前风险…' })
            .width('100%')
            .height(64)
            .maxLength(3000)
            .fontSize(13)
            .onChange((value: string) => {
              this.input = value;
            })
          Row({ space: 7 }) {
            Button(this.webSearch ? '联网：开' : '联网：关')
              .height(34)
              .fontSize(11)
              .backgroundColor(this.webSearch ? '#0B6E4F' : '#82908A')
              .onClick(() => {
                this.webSearch = !this.webSearch;
              })
            Button('导出')
              .height(34)
              .fontSize(11)
              .backgroundColor('#355C7D')
              .enabled(this.messages.length > 0)
              .onClick(() => {
                this.exportConversation();
              })
            Button(this.clearArmed ? '确认清空' : '清空')
              .height(34)
              .fontSize(11)
              .backgroundColor(this.clearArmed ? '#B42318' : '#82908A')
              .enabled(!this.busy && this.messages.length > 0)
              .onClick(() => {
                this.clear();
              })
            Blank()
            Button(this.busy ? '停止' : '发送')
              .width(76)
              .height(44)
              .backgroundColor(this.busy ? '#B54708' : '#0B6E4F')
              .enabled(this.busy || this.input.trim().length > 0)
              .onClick(() => {
                if (this.busy) {
                  this.stop();
                } else {
                  this.send(this.input);
                }
              })
          }
          .width('100%')
          .margin({ top: 6 })
          Text('演示 · dispatch_enabled=false · 密钥只留在服务端')
            .width('100%')
            .fontSize(11)
            .fontColor('#355C7D')
            .backgroundColor('#E6F0F6')
            .borderRadius(4)
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .margin({ top: 5 })
        }
        .width('100%')
        .padding(12)
        .backgroundColor('#F2FFFFFF')
      }
      .width('100%')
      .height('100%')
    }
    .width('100%')
    .height('100%')
  }
}

function newUuid(): string {
  const random = (length: number): string => {
    let value = '';
    for (let i = 0; i < length; i++) {
      value += Math.floor(Math.random() * 16).toString(16);
    }
    return value;
  };
  return random(8) + '-' + random(4) + '-4' + random(3) + '-' + random(4) + '-' + random(12);
}

function toUtc8Input(value: string): string {
  const timestamp = Date.parse(value);
  if (!Number.isFinite(timestamp)) {
    return '';
  }
  return new Date(timestamp + 8 * 3600000).toISOString().slice(0, 16);
}

function validLocalSchedule(value: string): boolean {
  if (!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/.test(value)) {
    return false;
  }
  return Number.isFinite(Date.parse(value + ':00+08:00'));
}
