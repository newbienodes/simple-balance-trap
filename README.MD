Quick steps:
1. Fill `.env` from `.env.example` and export (or `source .env`).
2. Run `forge build`.
3. Run `scripts/deploy_and_test.sh` (ensure TARGET and RESCUE env vars set).
4. If you don't have TARGET_PK for approve/simulate, do those steps manually.
5. Start `scripts/watcher.sh` to auto-monitor and trigger.
