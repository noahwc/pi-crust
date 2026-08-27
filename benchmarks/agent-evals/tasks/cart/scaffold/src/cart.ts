// STUB — implement per README.md. Compiles, but fails the fixed suite until
// every pricing rule matches the spec.
export interface LineItem {
  sku: string;
  qty: number;            // >= 1
  unitPriceCents: number; // >= 0
  isHeavy?: boolean;
}

export interface Order {
  subtotalCents: number;
  discountCents: number;
  shippingCents: number;
  totalCents: number;
}

// All money is integer cents. Rules per README.md.
export function computeOrder(lines: LineItem[]): Order {
  let subtotalCents = 0;
  let discountCents = 0;
  for (const line of lines) {
    if (line.qty < 1 || line.unitPriceCents < 0) {
      throw new Error("invalid line item");
    }
    {
      const lineTotal = line.qty * line.unitPriceCents;
      subtotalCents += lineTotal;
      const rate = line.qty > 10 ? 0.1 : line.qty > 3 ? 0.05 : 0;
      discountCents += Math.floor(lineTotal * rate);
    }
  }
  const net = subtotalCents - discountCents;
  const shippingCents =
    net > 5000 ? 0 : 599 + (lines.some((l) => l.isHeavy) ? 299 : 0);
  return {
    subtotalCents,
    discountCents,
    shippingCents,
    totalCents: net + shippingCents,
  };
}