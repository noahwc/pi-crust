import { useState } from "react";
import {
  addItem,
  toggleItem,
  clearCompleted,
  remaining,
  type Item,
} from "./list";

export default function App() {
  const [items, setItems] = useState<Item[]>([]);
  const [nextId, setNextId] = useState(1);
  const [draft, setDraft] = useState("");

  const onAdd = () => {
    const next = addItem(items, draft, nextId);
    if (next !== items) {
      setItems(next);
      setNextId(nextId + 1);
      setDraft("");
    }
  };

  return (
    <main>
      <h1>Shopping List</h1>
      <input
        data-testid="add-input"
        value={draft}
        placeholder="Add an item"
        onChange={(e) => setDraft(e.target.value)}
        onKeyDown={(e) => e.key === "Enter" && onAdd()}
      />
      <button data-testid="add-button" onClick={onAdd}>
        Add
      </button>
      <ul>
        {items.map((item) => (
          <li
            key={item.id}
            className={item.done ? "done" : ""}
            data-testid={`item-${item.id}`}
            data-done={item.done ? "true" : "false"}
          >
            <span>{item.text}</span>
            <button
              data-testid={`toggle-${item.id}`}
              onClick={() => setItems(toggleItem(items, item.id))}
            >
              {item.done ? "Undo" : "Complete"}
            </button>
          </li>
        ))}
      </ul>
      <button
        data-testid="clear-completed"
        onClick={() => setItems(clearCompleted(items))}
      >
        Clear completed
      </button>
      <p data-testid="remaining">{remaining(items)} remaining</p>
    </main>
  );
}
