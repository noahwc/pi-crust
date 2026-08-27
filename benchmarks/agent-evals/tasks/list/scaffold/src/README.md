# Shopping list

Build the shopping-list logic in `src/list.ts` and wire it into `src/App.tsx`.

## Logic module API (`src/list.ts`)

```ts
export interface Item { id: number; text: string; done: boolean; }

export function addItem(items: Item[], text: string, nextId: number): Item[]
export function toggleItem(items: Item[], id: number): Item[]
export function clearCompleted(items: Item[]): Item[]
export function remaining(items: Item[]): number
```

Rules:

- `addItem` trims `text`; blank/whitespace-only text appends nothing (returns
  the same array). Otherwise appends `{ id: nextId, text: trimmed, done: false }`
  and returns a new array.
- `toggleItem` flips `done` on the item whose `id` matches; unknown ids return
  the array unchanged. Operations are immutable (new arrays; originals untouched).
- `clearCompleted` removes the done items, keeping undone ones.
- `remaining` counts undone items.

## UI (`src/App.tsx`)

Render a shopping list with these data-testids (the browser gate asserts them):

- text input `data-testid="add-input"`, add button `data-testid="add-button"`
- each row `<li data-testid={"item-" + id} data-done={done ? "true" : "false"}>`
  containing the text and a toggle control `data-testid={"toggle-" + id}`
- a "Clear completed" button `data-testid="clear-completed"`
- a count line `data-testid="remaining"` whose text is exactly
  `"${remaining(items)} remaining"`

`src/list.test.ts` pins the logic. Do not modify `src/list.test.ts` or
`src/README.md`. Verify with `npm test` and `npm run build`.
