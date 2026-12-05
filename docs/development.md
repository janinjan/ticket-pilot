# Development

## Running from a checkout

- The plugin: `claude --plugin-dir /path/to/ticket-pilot` loads it from your checkout instead of the installed copy.
- The app: `./install.sh --from-source` builds it and moves it to `/Applications`.

## Tests

```sh
/usr/bin/python3 -m unittest discover -s tests -v
swift test --package-path app
```

The first runs the tests of the plugin, the skill, the `tp` commands and the docs; the second those of the menu bar app.

## Publishing a build

See [RELEASING.md](RELEASING.md).
