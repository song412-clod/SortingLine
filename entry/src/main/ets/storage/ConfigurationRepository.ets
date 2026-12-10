import { relationalStore } from '@kit.ArkData';
import { ConfigurationSnapshot } from '../models/Configuration';
import { Database, readPayload } from './Database';
import { StorageCodec } from './StorageCodec';
import { StorageError } from './StorageError';

export class ConfigurationRepository {
  private db: Database;

  constructor(db: Database) { this.db = db; }

  load(): Promise<ConfigurationSnapshot> {
    return this.db.run((store: relationalStore.RdbStore): Promise<ConfigurationSnapshot> => readConfiguration(store));
  }

  save(configuration: ConfigurationSnapshot): Promise<void> {
    const snapshot = StorageCodec.configuration(JSON.stringify(configuration));
    return this.db.transaction(async (store: relationalStore.RdbStore): Promise<void> => {
      if (await readPayload(store, 'SELECT payload FROM runtime_checkpoint WHERE id=1') !== null) {
        throw new StorageError('CHECKPOINT_REQUIRED', '已有运行现场，配置必须随新检查点在同一事务保存');
      }
      await writeConfiguration(store, snapshot);
    });
  }
}

export async function readConfiguration(store: relationalStore.RdbStore): Promise<ConfigurationSnapshot> {
  const rows = await store.querySql('SELECT revision,payload FROM configuration WHERE id=1');
  try {
    if (!rows.goToFirstRow()) { throw new StorageError('MISSING_CONFIG', '缺少业务配置'); }
    const snapshot = StorageCodec.configuration(rows.getString(1));
    if (snapshot.revision !== rows.getLong(0)) { throw new StorageError('INVALID_CONFIG', '配置版本不一致'); }
    return snapshot;
  } finally { rows.close(); }
}

export async function writeConfiguration(store: relationalStore.RdbStore, next: ConfigurationSnapshot): Promise<void> {
  const current = await readConfiguration(store);
  if (next.revision !== current.revision + 1) {
    throw new StorageError('STALE_CONFIG', '配置已改变，请重新加载后保存');
  }
  await store.executeSql('UPDATE configuration SET revision=?,payload=? WHERE id=1',
    [next.revision, JSON.stringify(next)]);
}
