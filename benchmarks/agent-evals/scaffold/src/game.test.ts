import { describe, it, expect } from "vitest";
import { createGame, makeMove, type GameState } from "./game";

function play(seq: number[]): GameState {
  let g = createGame();
  for (const i of seq) g = makeMove(g, i);
  return g;
}

describe("tic-tac-toe game logic", () => {
  it("X moves first on an empty board", () => {
    const g = createGame();
    expect(g.turn).toBe("X");
    expect(g.board).toEqual(Array(9).fill(null));
    expect(g.winner).toBeNull();
    expect(g.draw).toBe(false);
    expect(g.over).toBe(false);
  });

  it("records moves and alternates turns", () => {
    let g = createGame();
    g = makeMove(g, 0);
    expect(g.board[0]).toBe("X");
    expect(g.turn).toBe("O");
    g = makeMove(g, 1);
    expect(g.board[1]).toBe("O");
    expect(g.turn).toBe("X");
  });

  it("rejects an occupied or out-of-range cell", () => {
    const g = play([0]);
    expect(() => makeMove(g, 0)).toThrow();
    expect(() => makeMove(g, 9)).toThrow();
    expect(() => makeMove(g, -1)).toThrow();
  });

  it("detects a row win and stops the game", () => {
    // X takes 0,1,2 while O takes 3,4
    const g = play([0, 3, 1, 4, 2]);
    expect(g.winner).toBe("X");
    expect(g.over).toBe(true);
    expect(() => makeMove(g, 5)).toThrow();
  });

  it("detects a column win for O", () => {
    // O takes 1,4,7 while X takes 0,3,8 — X0,O1,X3,O4,X8,O7 → O wins on 7
    const g = play([0, 1, 3, 4, 8, 7]);
    expect(g.winner).toBe("O");
    expect(g.over).toBe(true);
  });

  it("detects a diagonal win", () => {
    // X takes 0,4,8 while O takes 1,2 — X0,O1,X4,O2,X8 → X wins on 8
    const g = play([0, 1, 4, 2, 8]);
    expect(g.winner).toBe("X");
    expect(g.over).toBe(true);
  });

  it("detects a draw", () => {
    const g = play([0, 1, 2, 5, 3, 6, 7, 8, 4]); // X:0,2,3,7,4  O:1,5,6,8
    expect(g.winner).toBeNull();
    expect(g.draw).toBe(true);
    expect(g.over).toBe(true);
    expect(() => makeMove(g, 0)).toThrow();
  });
});
