# Task: implement checkout pricing

Implement the checkout pricing module in `src/cart.ts` exactly per
`src/README.md`. The fixed test suite in `src/cart.test.ts` pins the expected
numbers — your implementation must make all tests pass.

Requirements:

- Implement `computeOrder` with the exact API and rules in README.md
  (integer cents, per-line tier discounts with half-up rounding, free-shipping
  threshold at 5000 after discount, heavy surcharge, validation throws).
- Do NOT modify `src/cart.test.ts` or `src/README.md`.
- If you are unsure about the result, you may run `npm test` or `npm run build` once to verify — at most once.

When done, report what you changed and the test/build results.
