# Checkout pricing

Build the checkout pricing module in `src/cart.ts`. All money is **integer
cents** (never floats for money).

## API

```ts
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

export function computeOrder(lines: LineItem[]): Order
```

## Rules

1. **Validation**: a line with `qty < 1` or `unitPriceCents < 0` throws an
   `Error`. An empty array is a valid order with all-zero totals.
2. **Subtotal**: `qty × unitPriceCents` summed over all lines (before
   discounts).
3. **Per-line discount**, applied to that line's subtotal:
   - `qty >= 10` → 10%
   - `qty >= 3` → 5%
   - otherwise no discount
   The discount amount is rounded **half-up to the nearest cent**
   (0.5¢ rounds up).
4. **Shipping**: `0` when the total after discounts is **`>= 5000`** cents;
   otherwise a flat `599` cents, plus `299` cents if **any** line is `isHeavy`.
5. **Total**: after-discount subtotal + shipping.

`src/cart.test.ts` pins the exact numbers. Do not modify the test file.
