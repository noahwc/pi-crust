import { describe, expect, test } from "vitest";
import { dedupeSorted } from "./gamma.ts";

describe("dedupeSorted", () => {
  test("dedupeSorted([1,1,2,3,3,3,4,5,5])", () => {
    expect(dedupeSorted([1, 1, 2, 3, 3, 3, 4, 5, 5])).toEqual([1, 2, 3, 4, 5]);
  });
  test("dedupeSorted([])", () => {
    expect(dedupeSorted([])).toEqual([]);
  });
  test("dedupeSorted([7])", () => {
    expect(dedupeSorted([7])).toEqual([7]);
  });
  test("dedupeSorted([2,2,2])", () => {
    expect(dedupeSorted([2, 2, 2])).toEqual([2]);
  });
  test("dedupeSorted([-3,-3,0,0,9])", () => {
    expect(dedupeSorted([-3, -3, 0, 0, 9])).toEqual([-3, 0, 9]);
  });
});
