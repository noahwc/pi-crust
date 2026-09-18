import { describe, expect, test } from "vitest";
import { isPrime } from "./epsilon.ts";

describe("isPrime", () => {
  test("isPrime(2)", () => {
    expect(isPrime(2)).toBe(true);
  });
  test("isPrime(3)", () => {
    expect(isPrime(3)).toBe(true);
  });
  test("isPrime(4)", () => {
    expect(isPrime(4)).toBe(false);
  });
  test("isPrime(1)", () => {
    expect(isPrime(1)).toBe(false);
  });
  test("isPrime(97)", () => {
    expect(isPrime(97)).toBe(true);
  });
  test("isPrime(1000000)", () => {
    expect(isPrime(1000000)).toBe(false);
  });
});
