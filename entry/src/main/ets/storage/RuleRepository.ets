import { relationalStore } from '@kit.ArkData';
import { RuleSet } from '../models/SortingRule';
import { Database, readPayload } from './Database';
import { StorageCodec } from './StorageCodec';
import { StorageError } from './StorageError';

export class RuleRepository {
  private db: Database;

  constructor(db: Database) { this.db = db; }

  load(): Promise<RuleSet> {
    return this.db.run(async (store: relationalStore.RdbStore): Promise<RuleSet> => {
      const payload = await readPayload(store, 'SELECT payload FROM rule_sets ORDER BY version DESC LIMIT 1');
      if (payload === null) { throw new StorageError('MISSING_RULES', '缺少有效规则集'); }
      return StorageCodec.ruleSet(payload);
    });
  }

  loadVersion(version: number): Promise<RuleSet> {
    return this.db.run((store: relationalStore.RdbStore): Promise<RuleSet> => readRuleVersion(store, version));
  }

  saveVersion(rules: RuleSet): Promise<void> {
    const snapshot = StorageCodec.ruleSet(JSON.stringify(rules));
    return this.db.transaction(async (store: relationalStore.RdbStore): Promise<void> => {
      const payload = await readPayload(store, 'SELECT payload FROM rule_sets ORDER BY version DESC LIMIT 1');
      if (payload === null || snapshot.version !== StorageCodec.ruleSet(payload).version + 1) {
        throw new StorageError('STALE_RULES', '规则版本已改变，请重新加载后保存');
      }
      await store.executeSql('INSERT INTO rule_sets(version,payload) VALUES (?,?)',
        [snapshot.version, JSON.stringify(snapshot)]);
    });
  }
}

export async function readRuleVersion(store: relationalStore.RdbStore, version: number): Promise<RuleSet> {
  const payload = await readPayload(store, 'SELECT payload FROM rule_sets WHERE version=?', [version]);
  if (payload === null) { throw new StorageError('MISSING_RULE_VERSION', '货物引用的规则版本不存在'); }
  const rules = StorageCodec.ruleSet(payload);
  if (rules.version !== version) { throw new StorageError('INVALID_RULES', '规则版本元数据不一致'); }
  return rules;
}
