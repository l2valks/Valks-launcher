# VALKS FOREVER Launcher

Windows launcher for the VALKS FOREVER Lineage II private server:
one `L2 Valks.exe`, no console window, no administrator rights,
ornate menu, Global News, Graphics/FPS profiles, download progress,
then VALKS GUARD splash, logo, and the game.

## Layout

- `src/main.go` - Go bootstrapper (windowsgui, asInvoker). Downloads the
  launcher payload zip from the VALKS server at run time and starts the UI.
  No client/game binaries are embedded in or distributed by this repository.
- `launcher/` - PowerShell/WinForms UI, graphics profiles, proxy template.
  All endpoints are read from `valks-config.json` (see
  `valks-config.example.json`); no secrets or server addresses are in code.
- `assets/` - launcher artwork (background, logo, cursor, icon).

## Build

```
cd src
go build -ldflags "-H windowsgui -X main.PayloadURL=https://YOUR-SERVER/valks-launcher-payload.zip" -o "L2 Valks.exe" .
```

Releases are built by GitHub Actions (`.github/workflows/release.yml`) and
code-signed via SignPath Foundation; see `CODE_SIGNING.md`.
