# Tic Tac Toe (benchmark task)

Build a **minimalist, fully working tic-tac-toe game** in this React + Tailwind
project. Two human players alternate on the same device.

## What to implement

Implement the game logic in `src/game.ts` — `createGame()` and `makeMove()` —
so that the fixed suite `src/game.test.ts` passes (run it with `npm test`).
`src/App.tsx` already wires the board UI to that API; you may refactor or
restyle it freely, but **keep the test hooks below exactly as-is** — the
acceptance checker relies on them.

Logic requirements (asserted by `src/game.test.ts`, which you must NOT edit):

- `createGame()` → empty 9-cell board, `turn: "X"`, no winner, not over.
- `makeMove(state, index)` places the current player's mark at `index` (0-8),
  then returns the next state: alternate `turn`, detect the win (any row,
  column, or diagonal), detect the draw (board full, no winner), and flag
  `over`. Invalid moves (occupied cell, index out of range, game already
  over) must throw.

## UI requirements (asserted by the browser checker)

The page must render:

1. A 3x3 board of 9 buttons, each with `data-cell="<index>"` for index 0-8.
2. A status element with `data-status` whose text is exactly one of:
   - `X to move` / `O to move` while playing
   - `X wins!` / `O wins!` when someone wins
   - `Draw` when the board is full with no winner
3. A reset button with `data-reset` that clears the board and starts a fresh
   game with `X to move`.
4. Clicking a filled cell must not change the board or turn. No moves are
   accepted after the game is over.

Style it minimally with Tailwind (clean grid, reasonable spacing/colors).
Nothing fancy required.

## Done criteria

The task is complete when, in your judgement, the game is fully playable and
meets all of the above. Verify with `npm test` and `npm run build` before you
finish. When you believe you are done, say so concisely and stop.
