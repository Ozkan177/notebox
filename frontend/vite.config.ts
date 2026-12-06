import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";

export default defineConfig({
  plugins: [react()],
  server: { port: 5173, strictPort: true }, // must match the Entra redirect URI http://localhost:5173/
  build: { chunkSizeWarningLimit: 700 }, // MSAL alone is ~400 kB
});
