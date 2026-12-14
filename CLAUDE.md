# CLAUDE.md — ibags

BLE bag-tracker for Home Assistant: a buttonless Telink "iTAG" keyfinder
tracked via BLE advertisements, with an on-demand beeper and battery read.
Public repo — sister project to tagalong (né itags) / smartring / moyoung-watch.

## Layout

- `custom_components/ibags/` — the integration. Connect-then-release
  coordinator (never holds an idle GATT link); room from advert scoring with
  hysteresis; link-loss (`1803/2A06`) silenced on every connect.
- `esphome/ibags-ring-node.yaml` — the no-integration alternative (ring +
  battery on the ESP32 itself, `bags_ring_intent` flag splits beep vs silent
  battery connects).
- `ha-packages/` + `dashboards/` — example YAML package and dashboard for the
  ESPHome-node path.
- `docs/` — GitHub Pages site (self-contained HTML, dark+light,
  realm-sigil `version.json`).

## Rules

- **Sanitized repo**: no real MACs (placeholder `FF:FF:AA:BB:CC:DD`), no
  internal IPs/hostnames, secrets only as `!secret`. The author's live
  deploy details live outside this repo (ha project scratch,
  `ibags-internal/`). Mechanism: `scripts/check-sanitized.sh` (MAC /
  private-IP / internal-hostname grep and a PyYAML parse for non-`!secret`
  credentials, over the files, tracked symlinks and the staged index, plus
  gitleaks over history, staged, unstaged and named files when on PATH;
  scanner errors exit 2, never "ok"; `--self-test` is its positive control; private
  extra patterns via `$IBAGS_SANITIZE_EXTRA`, kept outside the repo). Run it
  before committing. CI wiring: none yet (2026-12-13; candidate: a step in
  `validate.yml`).
- `0x2A06` exists under both `1802` and `1803` — always resolve it through
  its parent service.
- Never hold a persistent GATT link to the tag: presence needs it
  advertising, and proxies have ~3 active-connection slots.
- After editing `docs/index.html`, re-run the realm-sigil static builder
  (`realm-sigil/static/build.sh --name ibags --realm signal ...`) so
  `version.json` + the `realm-version` meta stay in sync.
- CI = hassfest + HACS validation (`.github/workflows/validate.yml`); run
  `python3 -m py_compile custom_components/ibags/*.py` and
  `scripts/check-sanitized.sh` before committing.
