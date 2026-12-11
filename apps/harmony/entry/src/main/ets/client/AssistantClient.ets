import { http } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { ApiError, ParseError, formatDetail } from '../model/errors';
import type { JsonValue } from '../model/json_types';
import {
  parseAssistantHealth,
  parseAssistantNdjson,
  parseAssistantPacket,
  parseCapabilities,
  parsePlaceSearch,
  readRouteInsight
} from '../model/assistant_parse';
import type {
  AssistantHealth,
  AssistantPacket,
  AssistantResult,
  Capabilities,
  InsightRead,
  InsightRequest,
  PlaceSearchResult,
  TurnRequest
} from '../model/assistant_types';

const CONNECT_TIMEOUT_MS = 8000;
const READ_TIMEOUT_MS = 95000;

/** 只接入既有助手协议，不在手机端模拟模型、工具结果或飞行能力。 */
export class AssistantClient {
  private readonly base: string;
  private streamRequest: http.HttpRequest | null = null;

  constructor(apiBase: string) {
    const trimmed = apiBase.trim().replace(/\/+$/, '');
    if (trimmed.indexOf('http://') !== 0 && trimmed.indexOf('https://') !== 0) {
      throw new ApiError(0, '助手地址需要以 http:// 或 https:// 开头');
    }
    this.base = trimmed;
  }

  async health(): Promise<AssistantHealth> {
    const text = await this.send('GET', '/api/assistant/health', null);
    return parseAssistantHealth(this.body(text));
  }

  async capabilities(): Promise<Capabilities> {
    const text = await this.send('GET', '/api/assistant/capabilities', null);
    return parseCapabilities(this.body(text));
  }

  async searchPlaces(query: string): Promise<PlaceSearchResult> {
    const text = await this.send('GET', '/api/assistant/places/search?q=' + encodeURIComponent(query.trim()), null);
    return parsePlaceSearch(this.body(text));
  }

  /** 只读航线时序。鉴权头与 turn 相同，不规划、不取天气、不下发。 */
  async navigationInsight(body: InsightRequest): Promise<InsightRead> {
    const text = await this.send('POST', '/api/assistant/navigation/insight', JSON.stringify(body));
    return readRouteInsight(this.body(text));
  }

  turn(request: TurnRequest, onPacket: (packet: AssistantPacket) => void): Promise<AssistantResult> {
    return this.streamTurn(request, onPacket);
  }

  cancel(): void {
    const active = this.streamRequest;
    this.streamRequest = null;
    if (active !== null) {
      active.destroy();
    }
  }

  private body(text: string): JsonValue {
    try {
      return JSON.parse(text) as JsonValue;
    } catch (_err) {
      throw new ApiError(0, '响应不是 JSON');
    }
  }

  private async send(method: string, path: string, payload: string | null): Promise<string> {
    const request = http.createHttp();
    try {
      const options: http.HttpRequestOptions = {
        method: method === 'POST' ? http.RequestMethod.POST : http.RequestMethod.GET,
        header: { 'Content-Type': 'application/json', 'X-Aeris-Request': '1' },
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: CONNECT_TIMEOUT_MS,
        readTimeout: READ_TIMEOUT_MS,
        usingCache: false,
        usingProtocol: http.HttpProtocol.HTTP1_1
      };
      if (payload !== null) {
        options.extraData = payload;
      }
      const response = await request.request(this.base + path, options);
      const text = responseText(response.result);
      if (response.responseCode < 200 || response.responseCode >= 300) {
        throw new ApiError(response.responseCode, formatDetail(text));
      }
      return text;
    } catch (err) {
      throw this.asError(err as Object);
    } finally {
      request.destroy();
    }
  }

  private streamTurn(turn: TurnRequest, onPacket: (packet: AssistantPacket) => void): Promise<AssistantResult> {
    this.cancel();
    const request = http.createHttp();
    this.streamRequest = request;
    const decoder = util.TextDecoder.create('utf-8');
    let buffer = '';
    let rawText = '';
    let size = 0;
    let settled = false;
    let failed: Error | null = null;
    const consume = (line: string): void => {
      const trimmed = line.trim();
      if (trimmed.length === 0 || failed !== null) {
        return;
      }
      try {
        const raw = JSON.parse(trimmed) as JsonValue;
        onPacket(parseAssistantPacket(raw));
      } catch (err) {
        failed = err instanceof Error ? err : new Error('助手事件格式不合法');
      }
    };
    return new Promise<AssistantResult>((resolve, reject) => {
      request.on('headersReceive', (header: Object) => {
        const headers = header as Record<string, string>;
        const contentType = headers['content-type'] || headers['Content-Type'] || '';
        if (contentType.indexOf('application/x-ndjson') < 0) {
          failed = new Error('助手返回格式不匹配，请检查助手服务地址');
        }
      });
      request.on('dataReceive', (data: ArrayBuffer) => {
        if (failed !== null) {
          return;
        }
        size += data.byteLength;
        if (size > 2000000) {
          failed = new Error('助手响应超过大小上限');
          request.destroy();
          return;
        }
        try {
          const decoded = decoder.decodeWithStream(new Uint8Array(data), { stream: true });
          rawText += decoded;
          buffer += decoded;
          let newline = buffer.indexOf('\n');
          while (newline >= 0) {
            consume(buffer.slice(0, newline));
            buffer = buffer.slice(newline + 1);
            newline = buffer.indexOf('\n');
          }
        } catch (err) {
          failed = err instanceof Error ? err : new Error('助手流解码失败');
        }
      });
      request.on('dataEnd', () => {
        if (settled) {
          return;
        }
        settled = true;
        this.streamRequest = null;
        try {
          const decoded = decoder.decodeWithStream(new Uint8Array(), { stream: false });
          rawText += decoded;
          buffer += decoded;
          consume(buffer);
          if (failed !== null) {
            throw failed;
          }
          // 完整结果再次统一校验，确保 result 存在且工具、草稿和路线字段全部合法。
          resolve(parseAssistantNdjson(rawText, () => {}));
        } catch (err) {
          reject(this.asError(err as Object));
        } finally {
          request.destroy();
        }
      });
      // HttpRequest.on() 不声明 'error' 事件；网络错误由 requestInStream 回调与 readTimeout 兜底。
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.POST,
        header: { 'Content-Type': 'application/json', 'X-Aeris-Request': '1' },
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: CONNECT_TIMEOUT_MS,
        readTimeout: READ_TIMEOUT_MS,
        usingCache: false,
        usingProtocol: http.HttpProtocol.HTTP1_1,
        extraData: JSON.stringify(turn)
      };
      request.requestInStream(this.base + '/api/assistant/turn', options, (err: BusinessError, _requestId: number) => {
        if (err && !settled) {
          settled = true;
          this.streamRequest = null;
          request.destroy();
          reject(this.asError(err as Object));
        }
      });
    });
  }

  private asError(err: Object): ApiError {
    if (err instanceof ApiError) {
      return err;
    }
    if (err instanceof ParseError) {
      return new ApiError(0, err.message);
    }
    const business = err as BusinessError;
    const code = typeof business.code === 'number' ? business.code : 0;
    const message = err instanceof Error ? err.message : '网络请求失败';
    if (code === 2300028) {
      return new ApiError(0, '助手请求超时');
    }
    return new ApiError(0, message);
  }
}

function responseText(result: string | Object | ArrayBuffer): string {
  if (typeof result === 'string') {
    return result;
  }
  return JSON.stringify(result);
}
