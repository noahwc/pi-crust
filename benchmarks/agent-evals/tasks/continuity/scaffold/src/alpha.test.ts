import { describe, expect, test } from "vitest";
import { sumRange } from "./alpha.ts";

describe("sumRange", () => {
  test("small positive", () => {
    expect(sumRange(1)).toBe(1);
    expect(sumRange(10)).toBe(55);
  });
  test("non-positive returns 0", () => {
    expect(sumRange(0)).toBe(0);
    expect(sumRange(-5)).toBe(0);
  });
  test("large n uses closed form", () => {
    expect(sumRange(100000)).toBe(5000050000);
    expect(sumRange(2147483647)).toBe(2305843008139952128);
  });
});
