import { common } from '@kit.AbilityKit';
import { systemDateTime } from '@kit.BasicServicesKit';
import { RepositoryControllerStorage, SimulationClock } from './ControllerStorage';
import { SortingLineController } from './SortingLineController';
import { StorageService } from './StorageService';
import { PreferencesStore, UiPreferences } from '../storage/PreferencesStore';

export class SystemSimulationClock implements SimulationClock {
  monotonicMs(): number { return systemDateTime.getUptime(systemDateTime.TimeType.ACTIVE, false); }
  wallMs(): number { return Date.now(); }
}

// Serialize lifecycle changes so a new ability cannot open a second database
// while the previous controller is still saving or closing.
export interface RuntimeHandle {
  runClock(): void;
  close(): Promise<void>;
}

export interface UiPreferencesSubscription {
  dispose(): void;
}

export class UiPreferencesSubscriptionHandle implements UiPreferencesSubscription {
  private listener: (value: UiPreferences) => void;
  private active: boolean = true;

  constructor(listener: (value: UiPreferences) => void) { this.listener = listener; }

  dispose(): void {
    if (!this.active) { return; }
    this.active = false;
    AppRuntime.removeUiPreferencesListener(this.listener);
  }
}

export class RuntimeOwner<T extends RuntimeHandle> {
  private current: T | null = null;
  private queue: Promise<void> = Promise.resolve();

  private enqueue<R>(action: () => Promise<R>): Promise<R> {
    const task = this.queue.then(action);
    this.queue = task.then((): void => {}, (): void => {});
    return task;
  }

  acquire(open: () => Promise<T>): Promise<T> {
    return this.enqueue(async (): Promise<T> => {
      let controller = this.current;
      if (controller === null) {
        controller = await open();
        this.current = controller;
      }
      // close() stops the clock even when a save fails. Restarting it is safe:
      // the controller's pending-save gate prevents motion until retry succeeds.
      controller.runClock();
      return controller;
    });
  }

  get(): Promise<T> {
    return this.enqueue(async (): Promise<T> => {
      if (this.current === null) { throw new Error('应用尚未初始化'); }
      return this.current;
    });
  }

  release(): Promise<void> {
    return this.enqueue(async (): Promise<void> => {
      const controller = this.current;
      if (controller !== null) {
        await controller.close();
        // Retain a controller with an unsaved transition if close fails.
        this.current = null;
      }
    });
  }
}

// Owned by EntryAbility, shared across page navigation. M4 views subscribe to this instance.
export class AppRuntime {
  private static owner: RuntimeOwner<SortingLineController> = new RuntimeOwner<SortingLineController>();
  private static preferenceContext: common.UIAbilityContext | null = null;
  private static preferenceStore: Promise<PreferencesStore> | null = null;
  private static uiPreferences: UiPreferences | null = null;
  private static uiPreferencesLoad: Promise<UiPreferences> | null = null;
  private static preferenceListeners: Array<(value: UiPreferences) => void> = [];

  static initialize(context: common.UIAbilityContext): Promise<SortingLineController> {
    AppRuntime.preferenceContext = context;
    return AppRuntime.owner.acquire((): Promise<SortingLineController> => AppRuntime.open(context));
  }

  private static openPreferences(): Promise<PreferencesStore> {
    if (AppRuntime.preferenceStore === null) {
      const context = AppRuntime.preferenceContext;
      if (context === null) { return Promise.reject(new Error('应用偏好尚未初始化')); }
      AppRuntime.preferenceStore = PreferencesStore.open(context).catch((error: Error): never => {
        AppRuntime.preferenceStore = null;
        throw error;
      });
    }
    return AppRuntime.preferenceStore;
  }

  private static copyPreferences(value: UiPreferences): UiPreferences {
    const copy = new UiPreferences();
    copy.compactLayout = value.compactLayout;
    copy.showCargoLabels = value.showCargoLabels;
    return copy;
  }

  static async loadUiPreferences(): Promise<UiPreferences> {
    if (AppRuntime.uiPreferences === null) {
      if (AppRuntime.uiPreferencesLoad === null) {
        AppRuntime.uiPreferencesLoad = AppRuntime.openPreferences().then(async (store: PreferencesStore): Promise<UiPreferences> => {
          const loaded = await store.load();
          AppRuntime.uiPreferences = loaded;
          return loaded;
        }).catch((error: Error): never => {
          AppRuntime.uiPreferencesLoad = null;
          throw error;
        });
      }
      await AppRuntime.uiPreferencesLoad;
    }
    const current = AppRuntime.uiPreferences;
    if (current === null) { throw new Error('应用偏好读取结果为空'); }
    return AppRuntime.copyPreferences(current);
  }

  static subscribeUiPreferences(listener: (value: UiPreferences) => void): UiPreferencesSubscription {
    AppRuntime.preferenceListeners.push(listener);
    return new UiPreferencesSubscriptionHandle(listener);
  }

  static removeUiPreferencesListener(listener: (value: UiPreferences) => void): void {
    const index = AppRuntime.preferenceListeners.indexOf(listener);
    if (index >= 0) { AppRuntime.preferenceListeners.splice(index, 1); }
  }

  static async saveUiPreferences(value: UiPreferences): Promise<void> {
    const copy = AppRuntime.copyPreferences(value);
    const store = await AppRuntime.openPreferences();
    await store.save(copy);
    AppRuntime.uiPreferences = copy;
    AppRuntime.uiPreferencesLoad = Promise.resolve(AppRuntime.copyPreferences(copy));
    const listeners = AppRuntime.preferenceListeners.slice();
    for (let i = 0; i < listeners.length; i++) {
      try { listeners[i](AppRuntime.copyPreferences(copy)); } catch (_error) { /* Keep other views informed. */ }
    }
  }

  private static async open(context: common.UIAbilityContext): Promise<SortingLineController> {
    const storage = await StorageService.open(context);
    try {
      const controller = await SortingLineController.create(new RepositoryControllerStorage(storage), new SystemSimulationClock());
      return controller;
    } catch (error) { await storage.close(); throw error as Error; }
  }

  static get(): Promise<SortingLineController> {
    return AppRuntime.owner.get();
  }

  static async release(): Promise<void> {
    await AppRuntime.owner.release();
  }
}
