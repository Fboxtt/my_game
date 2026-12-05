import type { Entity, EntityId, IWorld } from '@game/contracts';

/**
 * 世界状态存储。实体按 id 存，按 kind 建索引。
 * 这里只管存取，不含任何玩法规则——规则属于各模块。
 */
export class World implements IWorld {
  private readonly entities = new Map<EntityId, Entity>();
  private readonly byKind = new Map<string, Set<EntityId>>();

  add(entity: Entity): void {
    if (this.entities.has(entity.id)) {
      throw new Error(`实体 id 重复：${entity.id}`);
    }
    this.entities.set(entity.id, entity);
    let set = this.byKind.get(entity.kind);
    if (!set) {
      set = new Set();
      this.byKind.set(entity.kind, set);
    }
    set.add(entity.id);
  }

  get(id: EntityId): Entity | undefined {
    return this.entities.get(id);
  }

  remove(id: EntityId): void {
    const entity = this.entities.get(id);
    if (!entity) return;
    this.entities.delete(id);
    this.byKind.get(entity.kind)?.delete(id);
  }

  list(kind?: string): Entity[] {
    if (!kind) return [...this.entities.values()];
    const ids = this.byKind.get(kind);
    if (!ids) return [];
    const result: Entity[] = [];
    for (const id of ids) {
      const entity = this.entities.get(id);
      if (entity) result.push(entity);
    }
    return result;
  }

  clear(): void {
    this.entities.clear();
    this.byKind.clear();
  }

  get size(): number {
    return this.entities.size;
  }
}
