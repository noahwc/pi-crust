import { describe, expect, test } from "vitest";
import { sumRange } from "./alpha.ts";

describe("sumRange", () => {
  test("sumRange(1)", () => {
    expect(sumRange(1)).toBe(1);
  });
  test("sumRange(10)", () => {
    expect(sumRange(10)).toBe(55);
  });
  test("sumRange(0)", () => {
    expect(sumRange(0)).toBe(0);
  });
  test("sumRange(-5)", () => {
    expect(sumRange(-5)).toBe(0);
  });
  test("sumRange(100000)", () => {
    expect(sumRange(100000)).toBe(5000050000);
  });
});
