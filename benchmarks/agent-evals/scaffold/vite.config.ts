import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";
import tailwindcss from "@tailwindcss/vite";

export default defineConfig({
  plugins: [react(), tailwindcss()],
});

// note: vitest runs the pure-logic suite (src/game.test.ts) in node; no
// jsdom or test config needed here.
