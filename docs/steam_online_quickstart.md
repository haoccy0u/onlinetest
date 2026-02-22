# Steam Online Quickstart (Current Build)

## Included in this step

1. GodotSteam package installed in `addons/godotsteam`.
2. Steam service autoload added: `SteamService`.
3. Start menu lobby UI added (Create Room / Refresh Rooms / Join / Invite Friend / Start Online Match).
4. Lobby command sync flow connected:
   - Host is authoritative.
   - Client sends `command_request`.
   - Host validates and broadcasts `command_applied`.
   - Client applies with `apply_remote_command`.

## Local test prerequisites

1. Steam client running.
2. `steam_appid.txt` exists in project root (current value: `480`).
3. Launch two game instances with two Steam accounts for realistic test.

## Basic test flow

1. Start instance A, click `Create Room`.
2. Click `Invite Friend` and invite the second account (or manually join from second instance).
3. Start instance B, click `Refresh Rooms`, select room, click `Join Selected Room`.
4. Host clicks `Start Online Match`.
5. Host should be Player 1, client should be Player 2.
6. Make moves on each side and verify:
   - out-of-turn actions are blocked,
   - accepted actions appear on both clients.

## Current limitations

1. Undo is disabled while in online lobby.
2. Uses lobby chat payload transport (simple and robust for MVP).
3. No reconnect/resync UI yet (snapshot interfaces exist in `JoustGameState`).
