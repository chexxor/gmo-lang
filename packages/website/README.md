# website


## Development

```sh
npm ci
gleam dev
gleam test  # Run the tests
```

The dev server listens on port **8081** (8080 is taken by the local
model server). Override it with `gleam dev --port <n>`. The `mysig`
framework is vendored as a path dependency at `packages/mysig` so
`dev.serve` takes an explicit port instead of hardcoding 8080.
