# Network Refactor Notes (Pre-GodotSteam)

This project now runs game actions through a command pipeline so local and future
remote actions share the same execution path.

## What changed

1. Added command schema helpers in `src/game/commands.gd`:
   - `recruit`
   - `move`
   - `attack`
   - `end_turn`
2. Added command execution entry points in `src/game/game_state.gd`:
   - `execute_local_command(command)`
   - `apply_remote_command(command)`
   - `execute_command(command, options)`
3. Added command history and sequence support in `src/game/game_state.gd`:
   - `command_history`
   - `get_commands_since(seq_exclusive)`
   - `export_sync_snapshot()`
   - `import_sync_snapshot(snapshot)`
4. UI now dispatches actions by command (`src/ui/main.gd`) instead of directly
   calling state mutation methods.

## Why this helps networking

- Host and client can exchange the same command payload format.
- Replay/reconnect can use sequence numbers + snapshot resync.
- Validation remains authoritative in `JoustGameState`, not in UI.

## Next step for GodotSteam integration

1. Host creates lobby and becomes authority.
2. Client sends local commands to host only.
3. Host validates via `execute_local_command` or `execute_command`.
4. Host broadcasts accepted command + sequence.
5. Clients apply command via `apply_remote_command`.
6. On sequence mismatch, host sends `export_sync_snapshot()` and client restores
   with `import_sync_snapshot()`.

