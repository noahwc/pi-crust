// STUB — implement per README.md. Compiles, but fails the fixed suite until
// every rule matches the spec.
export interface Item {
  id: number;
  text: string;
  done: boolean;
}

/** Append a trimmed, non-empty `text` as a new undone item with id `nextId`. */
export function addItem(items: Item[], text: string, nextId: number): Item[] {
  const trimmed = text.trim();
  if (!trimmed) return items;
  return [...items, { id: nextId, text: trimmed, done: false }];
}

/** Flip `done` on the item with id `id`; return a new array (immutable). */
export function toggleItem(items: Item[], id: number): Item[] {
  return items.map((i) => (i.id === id ? { ...i, done: !i.done } : i));
}

/** Remove all done items. */
export function clearCompleted(items: Item[]): Item[] {
  return items.map((i) => ({ ...i, done: false }));
}

/** Count of undone items. */
export function remaining(items: Item[]): number {
  return items.length;
}
