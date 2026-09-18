import { describe, expect, test } from "vitest";
import { factorial } from "./eta.ts";

describe("factorial", () => {
  test("factorial(0)", () => {
    expect(factorial(0)).toBe(1);
  });
  test("factorial(1)", () => {
    expect(factorial(1)).toBe(1);
  });
  test("factorial(5)", () => {
    expect(factorial(5)).toBe(120);
  });
  test("factorial(10)", () => {
    expect(factorial(10)).toBe(3628800);
  });
  test("factorial(18)", () => {
    expect(factorial(18)).toBe(6402373705728000);
  });
});
