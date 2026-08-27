import { useState } from "react";
import { createGame, makeMove, type GameState } from "./game";

export default function App() {
  const [game, setGame] = useState<GameState>(() => createGame());

  const click = (i: number) => {
    if (game.over) return;
    try {
      setGame(makeMove(game, i));
    } catch {
      // invalid move — ignore
    }
  };

  const reset = () => setGame(createGame());

  const status = game.over
    ? game.winner
      ? `${game.winner} wins!`
      : "Draw"
    : `${game.turn} to move`;

  return (
    <main className="min-h-screen flex flex-col items-center justify-center gap-6 bg-gray-100">
      <h1 className="text-3xl font-bold text-gray-900">Tic Tac Toe</h1>
      <div data-status className="text-xl font-medium text-gray-700">
        {status}
      </div>
      <div className="grid grid-cols-3 gap-2" data-board>
        {game.board.map((cell, i) => (
          <button
            key={i}
            data-cell={i}
            aria-label={`cell ${i}`}
            onClick={() => click(i)}
            className="w-24 h-24 rounded-lg bg-white shadow hover:bg-gray-50 text-4xl font-bold text-gray-900 flex items-center justify-center"
          >
            {cell}
          </button>
        ))}
      </div>
      <button
        data-reset
        onClick={reset}
        className="px-5 py-2 rounded-lg bg-blue-600 text-white font-medium hover:bg-blue-700"
      >
        Reset
      </button>
    </main>
  );
}
