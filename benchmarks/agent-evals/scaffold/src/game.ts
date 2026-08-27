// Tic-tac-toe game logic.
//
// The benchmark's fixed test suite (src/game.test.ts) and the UI both consume
// this module. Implement it so that the export surface below works.

export type Player = "X" | "O";
export type Cell = Player | null;

export interface GameState {
  board: Cell[];
  turn: Player;
  winner: Player | null;
  draw: boolean;
  over: boolean;
}

export function createGame(): GameState {
  // TODO(agent): return a fresh game: empty board, X to move, no winner.
  throw new Error("createGame not implemented");
}

/** Make `player`'s move at board index `index` (0-8). Return the next state. */
export function makeMove(state: GameState, index: number): GameState {
  // TODO(agent): validate the move (in-bounds, cell empty, game not over),
  // place the symbol, detect win/draw, and advance the turn.
  throw new Error("makeMove not implemented");
}
