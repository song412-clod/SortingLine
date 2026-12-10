import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { JsonReader } from './JsonReader';

export class UiPreferences {
  compactLayout: boolean = false;
  showCargoLabels: boolean = true;
}

export class PreferencesStore {
  private store: preferences.Preferences;
  private queue: Promise<void> = Promise.resolve();

  private constructor(store: preferences.Preferences) { this.store = store; }

  static async open(context: common.Context, name: string = 'sorting_line_ui'): Promise<PreferencesStore> {
    const store = await preferences.getPreferences(context, { name: name });
    return new PreferencesStore(store);
  }

  save(value: UiPreferences): Promise<void> {
    // Snapshot before queuing, so later UI edits cannot alter a pending write.
    const json = JsonReader.parse(JSON.stringify(value));
    const copy = new UiPreferences();
    copy.compactLayout = json.boolean('compactLayout');
    copy.showCargoLabels = json.boolean('showCargoLabels');
    const task = this.queue.then(async (): Promise<void> => {
      await this.store.put('ui', JSON.stringify(copy));
      await this.store.flush();
    });
    this.queue = task.then((): void => {}, (): void => {});
    return task;
  }

  async load(): Promise<UiPreferences> {
    await this.queue;
    const text = await this.store.get('ui', '');
    const result = new UiPreferences();
    if (typeof text !== 'string' || text.length === 0) { return result; }
    const json = JsonReader.parse(text);
    result.compactLayout = json.boolean('compactLayout');
    result.showCargoLabels = json.boolean('showCargoLabels');
    return result;
  }
}
