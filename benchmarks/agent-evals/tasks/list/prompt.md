# Task: implement the shopping list

Implement the shopping-list logic in `src/list.ts` and wire `src/App.tsx` to
it, exactly per `src/README.md`. The fixed suite in `src/list.test.ts` pins
the behavior — make all tests pass, then make the UI work.

Requirements:

- Implement `addItem`, `toggleItem`, `clearCompleted`, `remaining` per
  README.md (trim/ignore blanks, immutable updates, remove-done semantics,
  count-undone).
- `App.tsx` renders the data-testids in README.md and uses the module (add
  with Enter or the button, toggle per row, clear completed, remaining count).
- Do NOT modify `src/list.test.ts` or `src/README.md`.
- If you are unsure about the result, you may run `npm test` or `npm run build` once to verify — at most once.

When done, report what you changed and the test/build results.
