import { defineConfig } from 'vitest/config';
import react from '@vitejs/plugin-react';

// Selvstændig lab-app. Port 5390 for ikke at kollidere med web/ (5173) og e2e-porte.
export default defineConfig({
  plugins: [react()],
  server: { port: 5390, strictPort: false },
  preview: { port: 5391 },
  test: {
    environment: 'jsdom',
    include: ['src/**/*.test.ts'],
  },
});
