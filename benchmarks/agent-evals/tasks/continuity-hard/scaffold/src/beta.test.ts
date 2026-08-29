import { describe, expect, test } from "vitest";
import { fibMod } from "./beta.ts";

describe("fibMod", () => {
  test("fibMod(0,10)", () => {
    expect(fibMod(0, 10)).toBe(0);
  });
  test("fibMod(1,10)", () => {
    expect(fibMod(1, 10)).toBe(1);
  });
  test("fibMod(10,100)", () => {
    expect(fibMod(10, 100)).toBe(55);
  });
  test("fibMod(19,100)", () => {
    expect(fibMod(19, 100)).toBe(81);
  });
  test("fibMod(1000,1000000007)", () => {
    expect(fibMod(1000, 1000000007)).toBe(517691607);
  });
});
