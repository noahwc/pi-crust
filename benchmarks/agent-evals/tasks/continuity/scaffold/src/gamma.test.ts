import { describe, expect, test } from "vitest";
import { dedupeSorted } from "./gamma.ts";

describe("dedupeSorted", () => {
  test("keeps unique ascending", () => {
    expect(dedupeSorted([1, 1, 2, 3, 3, 3, 4, 5, 5])).toEqual([1, 2, 3, 4, 5]);
  });
  test("empty and single", () => {
    expect(dedupeSorted([])).toEqual([]);
    expect(dedupeSorted([7])).toEqual([7]);
  });
  test("all duplicates", () => {
    expect(dedupeSorted([2, 2, 2])).toEqual([2]);
    expect(dedupeSorted([-3, -3, 0, 0, 9])).toEqual([-3, 0, 9]);
  });
  test("does not mutate input", () => {
    const input = [1, 1, 2];
    const out = dedupeSorted(input);
    expect(input).toEqual([1, 1, 2]);
    expect(out).not.toBe(input);
  });
});
