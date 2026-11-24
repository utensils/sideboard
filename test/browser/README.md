# Browser regressions

Install Google Chrome, start the project's local PostgreSQL instance, and install the app's dependencies and asset tooling with `mix setup`. Then run:

```sh
npm ci --prefix test/browser
MIX_ENV=test mix run --no-start scripts/test_browser.exs
```

The runner builds the assets, migrates the configured test database, and starts Sideboard on localhost port 4747. Set `SIDEBOARD_BROWSER_PORT` to use another port. Fixtures and browser writes run inside a shared SQL sandbox transaction and roll back at the end. Chrome runs headless in a fresh browser profile.
