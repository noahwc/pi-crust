import { describe, expect, test } from "vitest";
import { levenshtein } from "./delta.ts";

describe("levenshtein", () => {
  test("levenshtein('','')", () => {
    expect(levenshtein("", "")).toBe(0);
  });
  test("levenshtein('abc','abc')", () => {
    expect(levenshtein("abc", "abc")).toBe(0);
  });
  test("levenshtein('abc','')", () => {
    expect(levenshtein("abc", "")).toBe(3);
  });
  test("levenshtein('kitten','sitten')", () => {
    expect(levenshtein("kitten", "sitten")).toBe(1);
  });
  test("levenshtein('kitten','sitting')", () => {
    expect(levenshtein("kitten", "sitting")).toBe(3);
  });
  test("levenshtein('flaw','lawn')", () => {
    expect(levenshtein("flaw", "lawn")).toBe(2);
  });
});
