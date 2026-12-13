import { common } from '@kit.AbilityKit';
import { systemDateTime } from '@kit.BasicServicesKit';
import { RepositoryControllerStorage, SimulationClock } from './ControllerStorage';
import { SortingLineController } from './SortingLineController';
import { StorageService } from './StorageService';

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

  static initialize(context: common.UIAbilityContext): Promise<SortingLineController> {
    return AppRuntime.owner.acquire((): Promise<SortingLineController> => AppRuntime.open(context));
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
