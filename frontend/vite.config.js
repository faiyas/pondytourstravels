import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';

// https://vitejs.dev/config/
export default defineConfig({
  plugins: [react()],
  resolve: {
    alias: {
      '@': '/src',
    },
  },
  server: {
    port: 5173,
    host: true,
    proxy: {
      '/api': {
        target: process.env.BACKEND_API_URL || 'https://8001-agq5qlr2uletnjyzudtddvxrdq.instabox.tech',
        changeOrigin: true,
      },
    },
  },
});
