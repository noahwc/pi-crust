import { describe, expect, test } from "vitest";
import { gcd } from "./zeta.ts";

describe("gcd", () => {
  test("gcd(12,18)", () => {
    expect(gcd(12, 18)).toBe(6);
  });
  test("gcd(0,5)", () => {
    expect(gcd(0, 5)).toBe(5);
  });
  test("gcd(-8,12)", () => {
    expect(gcd(-8, 12)).toBe(4);
  });
  test("gcd(0,0)", () => {
    expect(gcd(0, 0)).toBe(0);
  });
  test("gcd(17,19)", () => {
    expect(gcd(17, 19)).toBe(1);
  });
});
