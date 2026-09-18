import { describe, expect, test } from "vitest";
import { palindrome } from "./theta.ts";

describe("palindrome", () => {
  test("palindrome('')", () => {
    expect(palindrome("")).toBe(true);
  });
  test("palindrome('a')", () => {
    expect(palindrome("a")).toBe(true);
  });
  test("palindrome('racecar')", () => {
    expect(palindrome("racecar")).toBe(true);
  });
  test("palindrome('abc')", () => {
    expect(palindrome("abc")).toBe(false);
  });
  test("palindrome('Aba')", () => {
    expect(palindrome("Aba")).toBe(false);
  });
});
