import { AbilityConstant, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { StorageService } from '../services/StorageService';

const DOMAIN = 0x0000;

export default class EntryAbility extends UIAbility {
  private storageReady: Promise<StorageService> | null = null;

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onCreate');
    this.storageReady = StorageService.open(this.context);
    this.storageReady.then((storage: StorageService): void => {
      hilog.info(DOMAIN, 'SortingLineStorage', 'Storage initialized: %{public}s', storage.recovery.status);
      if (storage.recovery.status === 'RECOVERY_REQUIRED') {
        hilog.error(DOMAIN, 'SortingLineStorage', '%{public}s', storage.recovery.message);
      }
    }).catch((error: Error): void => {
      hilog.error(DOMAIN, 'SortingLineStorage', 'Storage initialization failed: %{public}s', error.message);
    });
  }

  onDestroy(): void {
    if (this.storageReady !== null) {
      this.storageReady.then((storage: StorageService): Promise<void> => storage.close())
        .catch((error: Error): void => {
          hilog.error(DOMAIN, 'SortingLineStorage', 'Storage close failed: %{public}s', error.message);
        });
    }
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
    // Ability has brought to foreground
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onForeground');
  }

  onBackground(): void {
    // Ability has back to background
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onBackground');
  }
}
