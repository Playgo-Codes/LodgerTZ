import { defineConfig, devices } from '@playwright/test'

export default defineConfig({
  testDir: './tests/e2e',
  use: { baseURL: 'http://127.0.0.1:8091' },
  webServer: {
    command: 'npm run build && npm start',
    url: 'http://127.0.0.1:8091/api/health',
    env: { PORT: '8091', VITE_DEMO_MODE: 'true' },
    reuseExistingServer: true
  },
  projects: [{ name: 'desktop', use: { ...devices['Desktop Chrome'] } }]
})
