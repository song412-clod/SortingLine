import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { createDefaultConfiguration } from '../models/Configuration';
import { ConfigurationRepository } from '../storage/ConfigurationRepository';
import { Database, readPayload } from '../storage/Database';
import { LogRepository } from '../storage/LogRepository';
import { RuleRepository } from '../storage/RuleRepository';
import { RestoreResult, RuntimeRepository } from '../storage/RuntimeRepository';
import { StorageCodec } from '../storage/StorageCodec';
import { StorageError } from '../storage/StorageError';
import { createDefaultRuleSet } from './DefaultRules';

export class StorageService {
  database: Database;
  rules: RuleRepository;
  configurations: ConfigurationRepository;
  runtime: RuntimeRepository;
  logs: LogRepository;
  recovery: RestoreResult = new RestoreResult();

  private constructor(db: Database) {
    this.database = db;
    this.rules = new RuleRepository(db);
    this.configurations = new ConfigurationRepository(db);
    this.runtime = new RuntimeRepository(db);
    this.logs = new LogRepository(db);
  }

  static async open(context: common.Context, name: string = 'sorting_line.db'): Promise<StorageService> {
    const db = await Database.open(context, name);
    try {
      await db.transaction(async (store: relationalStore.RdbStore): Promise<void> => {
        const config = await readPayload(store, 'SELECT payload FROM configuration WHERE id=1');
        const rules = await readPayload(store, 'SELECT payload FROM rule_sets ORDER BY version DESC LIMIT 1');
        if (config === null && rules === null) {
          const sessions = await readPayload(store, 'SELECT CAST(COUNT(*) AS TEXT) FROM sessions');
          if (sessions !== '0' || await readPayload(store, 'SELECT payload FROM runtime_checkpoint WHERE id=1') !== null) {
            throw new StorageError('INCOMPLETE_DATA', '已有运行历史但缺少配置，已保留原数据');
          }
          await store.executeSql('INSERT INTO rule_sets(version,payload) VALUES (1,?)', [JSON.stringify(createDefaultRuleSet())]);
          await store.executeSql('INSERT INTO configuration(id,revision,payload) VALUES (1,1,?)',
            [JSON.stringify(createDefaultConfiguration())]);
        } else if (config === null || rules === null) {
          throw new StorageError('INCOMPLETE_DATA', '规则或配置缺失，不能用默认数据覆盖');
        } else {
          StorageCodec.configuration(config);
          StorageCodec.ruleSet(rules);
        }
      });
      const service = new StorageService(db);
      service.recovery = await service.runtime.restore();
      return service;
    } catch (error) {
      await db.close();
      throw error as Error;
    }
  }

  close(): Promise<void> { return this.database.close(); }
}
