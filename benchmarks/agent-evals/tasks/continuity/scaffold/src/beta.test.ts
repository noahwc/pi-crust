import { describe, expect, test } from "vitest";
import { fibMod } from "./beta.ts";

describe("fibMod", () => {
  test("base cases", () => {
    expect(fibMod(0, 10)).toBe(0);
    expect(fibMod(1, 10)).toBe(1);
  });
  test("known values", () => {
    expect(fibMod(10, 100)).toBe(55);
    expect(fibMod(19, 100)).toBe(81);
  });
  test("large n, prime-ish mod", () => {
    expect(fibMod(1000, 1000000007)).toBe(517691607);
  });
});
