import { describe, expect, test } from "vitest";
import { levenshtein } from "./delta.ts";

describe("levenshtein", () => {
  test("identical and empty", () => {
    expect(levenshtein("", "")).toBe(0);
    expect(levenshtein("abc", "abc")).toBe(0);
    expect(levenshtein("abc", "")).toBe(3);
    expect(levenshtein("", "xyz")).toBe(3);
  });
  test("single edit", () => {
    expect(levenshtein("kitten", "sitten")).toBe(1);
    expect(levenshtein("kitten", "kittens")).toBe(1);
  });
  test("classic", () => {
    expect(levenshtein("kitten", "sitting")).toBe(3);
    expect(levenshtein("flaw", "lawn")).toBe(2);
  });
  test("lengths up to 120", () => {
    const a = "a".repeat(120);
    const b = "b".repeat(120);
    expect(levenshtein(a, b)).toBe(120);
  });
});
