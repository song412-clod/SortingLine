import { relationalStore } from '@kit.ArkData';
import { RunLog } from '../models/RunLog';
import { Database } from './Database';
import { StorageCodec } from './StorageCodec';
import { StorageError } from './StorageError';

export class LogFilter {
  sessionId: string = '';
  cargoId: string = '';
  level: string = '';
  type: string = '';
  fromMs: number = 0;
  toMs: number = Number.MAX_SAFE_INTEGER;
}

export class LogCursor {
  timestampMs: number = 0;
  id: string = '';
}

export class LogPage {
  items: RunLog[] = [];
  next: LogCursor | null = null;
}

export class LogRepository {
  private db: Database;

  constructor(db: Database) { this.db = db; }

  query(filter: LogFilter, cursor: LogCursor | null = null, limit: number = 50): Promise<LogPage> {
    if (!Number.isInteger(limit) || limit < 1 || limit > 200 || !Number.isSafeInteger(filter.fromMs) ||
      !Number.isSafeInteger(filter.toMs) || filter.fromMs < 0 || filter.toMs < filter.fromMs) {
      return Promise.reject(new StorageError('INVALID_FILTER', '日志时间范围或分页大小无效'));
    }
    const clauses: string[] = ['timestamp>=?', 'timestamp<=?'];
    const args: relationalStore.ValueType[] = [filter.fromMs, filter.toMs];
    if (filter.sessionId.length > 0) { clauses.push('session_id=?'); args.push(filter.sessionId); }
    if (filter.cargoId.length > 0) { clauses.push('cargo_id=?'); args.push(filter.cargoId); }
    if (filter.level.length > 0) { clauses.push('level=?'); args.push(filter.level); }
    if (filter.type.length > 0) { clauses.push('type=?'); args.push(filter.type); }
    if (cursor !== null) {
      if (!Number.isSafeInteger(cursor.timestampMs) || cursor.timestampMs < 0 || cursor.id.length === 0) {
        return Promise.reject(new StorageError('INVALID_FILTER', '日志分页游标无效'));
      }
      clauses.push('(timestamp<? OR (timestamp=? AND id<?))');
      args.push(cursor.timestampMs, cursor.timestampMs, cursor.id);
    }
    args.push(limit + 1);
    const sql = `SELECT payload FROM run_logs WHERE ${clauses.join(' AND ')} ORDER BY timestamp DESC,id DESC LIMIT ?`;
    return this.db.run(async (store: relationalStore.RdbStore): Promise<LogPage> => {
      const rows = await store.querySql(sql, args);
      const page = new LogPage();
      try {
        while (rows.goToNextRow()) {
          if (page.items.length === limit) {
            const last = page.items[page.items.length - 1];
            page.next = new LogCursor();
            page.next.timestampMs = last.timestampMs;
            page.next.id = last.id;
            break;
          }
          page.items.push(StorageCodec.log(rows.getString(0)));
        }
      } finally { rows.close(); }
      return page;
    });
  }
}
