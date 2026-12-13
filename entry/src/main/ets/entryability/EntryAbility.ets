import { AbilityConstant, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { AppRuntime } from '../services/AppRuntime';
import { SortingLineController } from '../services/SortingLineController';

const DOMAIN = 0x0000;

export default class EntryAbility extends UIAbility {
  private controllerReady: Promise<SortingLineController> | null = null;
  private isInBackground: boolean = false;

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onCreate');
    this.controllerReady = AppRuntime.initialize(this.context);
    this.controllerReady.then(async (controller: SortingLineController): Promise<void> => {
      await controller.setBackground(this.isInBackground);
      hilog.info(DOMAIN, 'SortingLineController', 'Controller ready: %{public}s', controller.snapshot().checkpoint.stateDto.lineStatus);
    }).catch((error: Error): void => {
      hilog.error(DOMAIN, 'SortingLineController', 'Controller initialization failed: %{public}s', error.message);
    });
  }

  onDestroy(): void {
    AppRuntime.release().catch((error: Error): void => {
      hilog.error(DOMAIN, 'SortingLineController', 'Controller close failed: %{public}s', error.message);
    });
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    // Main window is created, set main page for this ability
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageCreate');

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'testTag', 'Failed to load the content. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, 'testTag', 'Succeeded in loading the content.');
    });
  }

  onWindowStageDestroy(): void {
    // Main window is destroyed, release UI related resources
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    this.isInBackground = false;
    this.updateBackground(false);
    // Ability has brought to foreground
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onForeground');
  }

  onBackground(): void {
    this.isInBackground = true;
    this.updateBackground(true);
    // Ability has back to background
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onBackground');
  }

  private updateBackground(value: boolean): void {
    if (this.controllerReady !== null) {
      this.controllerReady.then(async (controller: SortingLineController): Promise<void> => {
        await controller.setBackground(value);
        hilog.info(DOMAIN, 'SortingLineController', 'Background=%{public}s, state=%{public}s',
          String(value), controller.snapshot().checkpoint.stateDto.lineStatus);
      }).catch((error: Error): void => {
        hilog.error(DOMAIN, 'SortingLineController', 'Lifecycle update failed: %{public}s', error.message);
      });
    }
  }
}
