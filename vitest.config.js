import { defineConfig } from "vitest/config"

export default defineConfig({
  test: {
    include: ["spec/javascript/**/*.test.js"],
    environment: "happy-dom",
  },
  resolve: {
    alias: {
      utils: "/app/javascript/utils",
      controllers: "/app/javascript/controllers",
    },
  },
})
