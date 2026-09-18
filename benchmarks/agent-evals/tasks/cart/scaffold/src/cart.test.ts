import { describe, it, expect } from "vitest";
import { computeOrder, type LineItem } from "./cart";

describe("checkout pricing", () => {
  it("empty cart totals zero", () => {
    expect(computeOrder([])).toEqual({
      subtotalCents: 0,
      discountCents: 0,
      shippingCents: 0,
      totalCents: 0,
    });
  });

  it("plain line, no discount, standard shipping", () => {
    const o = computeOrder([{ sku: "a", qty: 2, unitPriceCents: 1000 }]);
    expect(o.subtotalCents).toBe(2000);
    expect(o.discountCents).toBe(0);
    expect(o.shippingCents).toBe(599);
    expect(o.totalCents).toBe(2599);
  });

  it("quantity 3 gets the 5% tier", () => {
    const o = computeOrder([{ sku: "a", qty: 3, unitPriceCents: 1000 }]);
    expect(o.subtotalCents).toBe(3000);
    expect(o.discountCents).toBe(150); // 5%
    expect(o.totalCents).toBe(3449); // 2850 + 599 shipping
  });

  it("quantity 10 gets the 10% tier and free shipping", () => {
    const o = computeOrder([{ sku: "a", qty: 10, unitPriceCents: 1000 }]);
    expect(o.subtotalCents).toBe(10000);
    expect(o.discountCents).toBe(1000); // 10%
    expect(o.shippingCents).toBe(0); // net 9000 >= 5000
    expect(o.totalCents).toBe(9000);
  });

  it("quantity 9 is still the 5% tier", () => {
    const o = computeOrder([{ sku: "a", qty: 9, unitPriceCents: 1000 }]);
    expect(o.discountCents).toBe(450); // 5% of 9000
    expect(o.totalCents).toBe(8550); // free shipping
  });

  it("rounds discount half-up to the nearest cent", () => {
    const o = computeOrder([{ sku: "a", qty: 3, unitPriceCents: 333 }]);
    expect(o.subtotalCents).toBe(999);
    expect(o.discountCents).toBe(50); // 49.95 → 50, not 49
    expect(o.totalCents).toBe(1548); // 949 + 599
  });

  it("exactly 5000 after discount ships free", () => {
    const o = computeOrder([{ sku: "a", qty: 2, unitPriceCents: 2500 }]);
    expect(o.subtotalCents).toBe(5000);
    expect(o.discountCents).toBe(0); // qty 2 < 3 → no tier
    expect(o.shippingCents).toBe(0); // net 5000 >= 5000 boundary
    expect(o.totalCents).toBe(5000);
  });

  it("heavy line adds the heavy surcharge", () => {
    const o = computeOrder([
      { sku: "a", qty: 1, unitPriceCents: 1000 },
      { sku: "b", qty: 1, unitPriceCents: 1000, isHeavy: true },
    ]);
    expect(o.subtotalCents).toBe(2000);
    expect(o.shippingCents).toBe(898); // 599 + 299
    expect(o.totalCents).toBe(2898);
  });

  it("mixed tiers discount each line independently", () => {
    const o = computeOrder([
      { sku: "a", qty: 10, unitPriceCents: 100 }, // 10% → 100
      { sku: "b", qty: 4, unitPriceCents: 500 }, // 5% → 100
    ]);
    expect(o.subtotalCents).toBe(3000);
    expect(o.discountCents).toBe(200);
    expect(o.totalCents).toBe(3399); // 2800 + 599
  });

  it("rejects invalid line items", () => {
    expect(() =>
      computeOrder([{ sku: "a", qty: 0, unitPriceCents: 100 }]),
    ).toThrow();
    expect(() =>
      computeOrder([{ sku: "a", qty: 1, unitPriceCents: -5 }]),
    ).toThrow();
  });
});
