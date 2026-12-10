import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { StorageError } from './StorageError';

const SCHEMA: string[] = [
  'CREATE TABLE schema_meta (id INTEGER PRIMARY KEY CHECK(id=1), version INTEGER NOT NULL)',
  'INSERT INTO schema_meta VALUES (1,1)',
  'CREATE TABLE rule_sets (version INTEGER PRIMARY KEY, payload TEXT NOT NULL)',
  'CREATE TABLE configuration (id INTEGER PRIMARY KEY CHECK(id=1), revision INTEGER NOT NULL, payload TEXT NOT NULL)',
  'CREATE TABLE sessions (id INTEGER PRIMARY KEY AUTOINCREMENT, created_at INTEGER NOT NULL, elapsed_run_ms INTEGER NOT NULL DEFAULT 0)',
  'CREATE TABLE runtime_checkpoint (id INTEGER PRIMARY KEY CHECK(id=1), session_id TEXT NOT NULL, revision INTEGER NOT NULL, event_sequence INTEGER NOT NULL, payload TEXT NOT NULL)',
  'CREATE TABLE cargo_results (cargo_id TEXT PRIMARY KEY, session_id TEXT NOT NULL, stage TEXT NOT NULL, exit_id TEXT NOT NULL, timestamp INTEGER NOT NULL, payload TEXT NOT NULL)',
  'CREATE TABLE fault_records (id TEXT NOT NULL, session_id TEXT NOT NULL, active INTEGER NOT NULL, acknowledged INTEGER NOT NULL, payload TEXT NOT NULL, PRIMARY KEY(session_id,id))',
  'CREATE TABLE run_logs (id TEXT PRIMARY KEY, session_id TEXT NOT NULL, event_sequence INTEGER NOT NULL, timestamp INTEGER NOT NULL, type TEXT NOT NULL, level TEXT NOT NULL, cargo_id TEXT NOT NULL, payload TEXT NOT NULL, UNIQUE(session_id,event_sequence))',
  'CREATE INDEX log_time ON run_logs(timestamp,id)',
  'CREATE INDEX log_cargo ON run_logs(cargo_id,timestamp)',
  'CREATE INDEX result_time ON cargo_results(timestamp)',
  'CREATE INDEX result_session ON cargo_results(session_id)'
];

// One connection and one queue per Database. Repositories never run nested transactions.
export class Database {
  private store: relationalStore.RdbStore;
  private queue: Promise<void> = Promise.resolve();
  private closed: boolean = false;

  private constructor(store: relationalStore.RdbStore) {
    this.store = store;
  }

  static async open(context: common.Context, name: string = 'sorting_line.db'): Promise<Database> {
    const options: relationalStore.StoreConfig = {
      name: name, securityLevel: relationalStore.SecurityLevel.S1, allowRebuild: false
    };
    const store = await relationalStore.getRdbStore(context, options);
    const db = new Database(store);
    try {
      await db.run(async (connection: relationalStore.RdbStore): Promise<void> => {
        if (connection.version === 0) {
          const existing = await connection.querySql("SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'");
          try {
            if (existing.rowCount > 0) {
              throw new StorageError('UNKNOWN_SCHEMA', '数据库缺少版本信息，已保留原数据');
            }
          } finally {
            existing.close();
          }
          connection.beginTransaction();
          try {
            for (let i = 0; i < SCHEMA.length; i++) {
              await connection.executeSql(SCHEMA[i]);
            }
            connection.version = 1;
            connection.commit();
          } catch (error) {
            connection.rollBack();
            throw error as Error;
          }
        } else if (connection.version !== 1) {
          throw new StorageError('UNSUPPORTED_SCHEMA', '数据库版本不受当前应用支持，已保留原数据');
        }
        const meta = await connection.querySql('SELECT version FROM schema_meta WHERE id=1');
        try {
          if (!meta.goToFirstRow() || meta.getLong(0) !== 1) {
            throw new StorageError('INVALID_SCHEMA', '数据库版本记录无效');
          }
        } finally {
          meta.close();
        }
      });
      return db;
    } catch (error) {
      await db.close();
      throw error as Error;
    }
  }

  run<T>(action: (store: relationalStore.RdbStore) => Promise<T>): Promise<T> {
    const task = this.queue.then((): Promise<T> => {
      if (this.closed) {
        throw new StorageError('CLOSED', '数据库已关闭');
      }
      return action(this.store);
    });
    // A failed operation must not poison the queue for a subsequent retry.
    this.queue = task.then((): void => {}, (): void => {});
    return task;
  }

  transaction<T>(action: (store: relationalStore.RdbStore) => Promise<T>): Promise<T> {
    return this.run(async (store: relationalStore.RdbStore): Promise<T> => {
      store.beginTransaction();
      try {
        const result = await action(store);
        store.commit();
        return result;
      } catch (error) {
        store.rollBack();
        throw error as Error;
      }
    });
  }

  close(): Promise<void> {
    const closing = this.queue.then(async (): Promise<void> => {
      if (!this.closed) {
        this.closed = true;
        await this.store.close();
      }
    });
    this.queue = closing.then((): void => {}, (): void => {});
    return closing;
  }
}

export async function readPayload(store: relationalStore.RdbStore, sql: string,
  args: relationalStore.ValueType[] = []): Promise<string | null> {
  const rows = await store.querySql(sql, args);
  try {
    return rows.goToFirstRow() ? rows.getString(0) : null;
  } finally {
    rows.close();
  }
}
