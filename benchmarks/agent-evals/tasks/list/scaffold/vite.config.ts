import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";

export default defineConfig({
  plugins: [react()],
});

// note: vitest runs the pure-logic suite (src/list.test.ts) in node; no
// jsdom or test config needed here.
