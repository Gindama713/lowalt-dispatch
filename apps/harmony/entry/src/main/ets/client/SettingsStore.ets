import { preferences } from '@kit.ArkData';
import { AppHost } from './AppHost';

export const DEFAULT_API_BASE = 'http://192.168.1.10:8000';
export const DEFAULT_ASSISTANT_BASE = 'http://192.168.1.10:8012';
const FILE_NAME = 'lowalt_settings';
const KEY_MODE = 'source_mode';
const KEY_BASE = 'api_base';
const KEY_ASSISTANT_BASE = 'assistant_base';
const KEY_ALERTS = 'alerts_json';
const KEY_BG3D = 'bg3d_enabled';
const KEY_ASSISTANT_DRAFT = 'assistant_draft_json';

export class AppSettings {
  mode: string = 'mock';
  apiBase: string = DEFAULT_API_BASE;
  assistantBase: string = DEFAULT_ASSISTANT_BASE;
  bg3dEnabled: boolean = true;
}

export class SettingsStore {
  static load(): AppSettings {
    const settings = new AppSettings();
    try {
      const pref = preferences.getPreferencesSync(AppHost.requireContext(), { name: FILE_NAME });
      const mode = pref.getSync(KEY_MODE, 'mock');
      const base = pref.getSync(KEY_BASE, DEFAULT_API_BASE);
      const assistantBase = pref.getSync(KEY_ASSISTANT_BASE, DEFAULT_ASSISTANT_BASE);
      const bg3d = pref.getSync(KEY_BG3D, true);
      if (typeof mode === 'string' && (mode === 'mock' || mode === 'http')) {
        settings.mode = mode;
      }
      if (typeof base === 'string' && base.length > 0) {
        settings.apiBase = base;
      }
      if (typeof assistantBase === 'string' && assistantBase.length > 0) {
        settings.assistantBase = assistantBase;
      }
      if (typeof bg3d === 'boolean') {
        settings.bg3dEnabled = bg3d;
      }
    } catch (_err) {
      settings.mode = 'mock';
      settings.apiBase = DEFAULT_API_BASE;
      settings.assistantBase = DEFAULT_ASSISTANT_BASE;
      settings.bg3dEnabled = true;
    }
    return settings;
  }

  static save(settings: AppSettings): void {
    const pref = preferences.getPreferencesSync(AppHost.requireContext(), { name: FILE_NAME });
    const mode = settings.mode === 'http' ? 'http' : 'mock';
    pref.putSync(KEY_MODE, mode);
    pref.putSync(KEY_BASE, settings.apiBase.trim());
    pref.putSync(KEY_ASSISTANT_BASE, settings.assistantBase.trim());
    pref.putSync(KEY_BG3D, settings.bg3dEnabled);
    pref.flushSync();
    SettingsStore.publish(settings);
  }

  static setBg3dEnabled(enabled: boolean): void {
    const current = SettingsStore.load();
    current.bg3dEnabled = enabled;
    SettingsStore.save(current);
  }

  static publish(settings: AppSettings): void {
    AppStorage.setOrCreate('sourceMode', settings.mode);
    AppStorage.setOrCreate('apiBase', settings.apiBase);
    AppStorage.setOrCreate('assistantBase', settings.assistantBase);
    AppStorage.setOrCreate('bg3dEnabled', settings.bg3dEnabled);
  }

  static readAlerts(): string {
    try {
      const pref = preferences.getPreferencesSync(AppHost.requireContext(), { name: FILE_NAME });
      const raw = pref.getSync(KEY_ALERTS, '[]');
      if (typeof raw === 'string') {
        return raw;
      }
    } catch (_err) {
      return '[]';
    }
    return '[]';
  }

  static writeAlerts(json: string): void {
    const pref = preferences.getPreferencesSync(AppHost.requireContext(), { name: FILE_NAME });
    pref.putSync(KEY_ALERTS, json);
    pref.flushSync();
  }

  static readAssistantDraft(): string {
    try {
      const pref = preferences.getPreferencesSync(AppHost.requireContext(), { name: FILE_NAME });
      const raw = pref.getSync(KEY_ASSISTANT_DRAFT, '');
      if (typeof raw === 'string') {
        return raw;
      }
    } catch (_err) {
      return '';
    }
    return '';
  }

  static writeAssistantDraft(json: string): void {
    const pref = preferences.getPreferencesSync(AppHost.requireContext(), { name: FILE_NAME });
    pref.putSync(KEY_ASSISTANT_DRAFT, json);
    pref.flushSync();
  }
}
