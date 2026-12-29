---
languages: EYG, GMO
name: eyg config
description: read and write saved config values
group: Tooling
order: 293
---

# `eyg config`

`config` persists the origin and origins that `config.load` reads above the built-in defaults, so a mirror choice survives between runs. This page exists because trust values are never persisted and the file must stay readable.

## Usage

```text
  config get <key>       print a saved config value (origin, origins)
  config set <key> <v>  save a value in ~/.config/eyg/config.toml (or
                        $EYG_CONFIG); trust values are never persisted
  config unset <key>     remove a saved config value
  config list            list every saved config value
```

## Example

```sh
eyg config list
```
