import { StorageError } from './StorageError';

// The cast only follows a runtime shape check; every field is checked before hydration.
export class JsonReader {
  private value: Record<string, Object>;
  private path: string;

  constructor(value: Object, path: string = 'data') {
    if (value === null || typeof value !== 'object' || Array.isArray(value)) {
      throw new StorageError('INVALID_DATA', `${path} 必须为对象`);
    }
    this.value = value as Record<string, Object>;
    this.path = path;
  }

  static parse(text: string): JsonReader {
    if (text.length > 2000000) {
      throw new StorageError('INVALID_DATA', '保存数据超过允许大小');
    }
    try {
      const value: Object = JSON.parse(text);
      return new JsonReader(value);
    } catch (error) {
      throw new StorageError('INVALID_DATA', '保存数据不是有效的 JSON 对象');
    }
  }

  text(key: string, max: number = 256, allowEmpty: boolean = true): string {
    const value = this.value[key];
    if (typeof value !== 'string' || value.length > max || (!allowEmpty && value.trim().length === 0)) {
      throw new StorageError('INVALID_DATA', `${this.path}.${key} 文本无效`);
    }
    return value as string;
  }

  number(key: string, min: number = 0, max: number = Number.MAX_SAFE_INTEGER,
    integer: boolean = true): number {
    const value = this.value[key];
    if (typeof value !== 'number' || !Number.isFinite(value as number) ||
      (integer && !Number.isInteger(value as number)) || (value as number) < min || (value as number) > max) {
      throw new StorageError('INVALID_DATA', `${this.path}.${key} 数值无效`);
    }
    return value as number;
  }

  boolean(key: string): boolean {
    const value = this.value[key];
    if (typeof value !== 'boolean') {
      throw new StorageError('INVALID_DATA', `${this.path}.${key} 必须为布尔值`);
    }
    return value as boolean;
  }

  has(key: string): boolean { return this.value[key] !== undefined; }

  object(key: string): JsonReader {
    return new JsonReader(this.value[key], `${this.path}.${key}`);
  }

  array(key: string, max: number): JsonReader[] {
    const raw = this.value[key];
    if (!Array.isArray(raw) || raw.length > max) {
      throw new StorageError('INVALID_DATA', `${this.path}.${key} 数组无效`);
    }
    const values = raw as Object[];
    return values.map((value: Object, index: number): JsonReader => new JsonReader(value, `${this.path}.${key}[${index}]`));
  }

  enumValue<T>(key: string, allowed: T[]): T {
    const value = this.text(key, 64);
    for (let i = 0; i < allowed.length; i++) {
      if (value === (allowed[i] as string)) {
        return allowed[i];
      }
    }
    throw new StorageError('INVALID_DATA', `${this.path}.${key} 枚举值无效`);
  }
}
