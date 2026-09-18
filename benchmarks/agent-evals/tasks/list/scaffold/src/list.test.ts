import { describe, it, expect } from "vitest";
import {
  addItem,
  toggleItem,
  clearCompleted,
  remaining,
  type Item,
} from "./list";

const milk: Item = { id: 1, text: "milk", done: false };
const eggs: Item = { id: 2, text: "eggs", done: true };

describe("shopping list logic", () => {
  it("addItem trims text and appends an undone item with the given id", () => {
    const out = addItem([], "  milk  ", 1);
    expect(out).toEqual([{ id: 1, text: "milk", done: false }]);
    const out2 = addItem(out, "eggs", 2);
    expect(out2).toEqual([...out, { id: 2, text: "eggs", done: false }]);
  });

  it("addItem ignores blank or whitespace-only text", () => {
    expect(addItem([], "   ", 1)).toEqual([]);
    expect(addItem([milk], "", 2)).toEqual([milk]);
  });

  it("toggleItem flips done on the matching id only and is immutable", () => {
    const out = toggleItem([milk, eggs], 1);
    expect(out[0]).toEqual({ ...milk, done: true });
    expect(out[1]).toEqual(eggs);
    expect(milk.done).toBe(false); // original untouched
  });

  it("toggleItem on an unknown id returns the array unchanged", () => {
    expect(toggleItem([milk, eggs], 99)).toEqual([milk, eggs]);
  });

  it("clearCompleted removes done items but keeps undone ones", () => {
    expect(clearCompleted([milk, eggs])).toEqual([milk]);
    expect(clearCompleted([milk])).toEqual([milk]);
  });

  it("clearCompleted on an all-done list empties it", () => {
    expect(clearCompleted([eggs])).toEqual([]);
  });

  it("remaining counts only undone items", () => {
    expect(remaining([milk, eggs])).toBe(1);
    expect(remaining([milk])).toBe(1);
    expect(remaining([eggs])).toBe(0);
    expect(remaining([])).toBe(0);
  });

  it("add + toggle + clear end-to-end", () => {
    let items = addItem(addItem([], "milk", 1), "eggs", 2); // both undone
    items = toggleItem(items, 1); // milk done
    expect(remaining(items)).toBe(1);
    items = clearCompleted(items);
    expect(items.map((i) => i.text)).toEqual(["eggs"]);
    expect(remaining(items)).toBe(1);
  });
});
