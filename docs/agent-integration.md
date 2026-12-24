# Connect Clawd to your own assistant

The package never connects to a model or server by itself. It provides a real, local state machine, a scene API and a command queue. An existing Flutter frontend can expose these to its assistant through an existing tool bridge (HTTP, MCP, WebSocket, or an in-process callback).

## Look

```dart
final result = scene.look();
```

When `editing` is false, `scene` contains the stable snapshot: snow depth samples, width, stable snowman IDs, normalized x positions, radii, burial fraction (0–1), and optional names. During a physical gesture or an unfinished action the snapshot is null; wait for a stable scene rather than claiming it changed. The pending IDs and receipts remain available.

## Play

| Action | Target | Effect |
|---|---|---|
| `SnowAction.build` / 堆雪人 | Optional pile ID | Roll a ball and stack it; automatically find a safe path |
| `SnowAction.dig` / 刨雪人 | Pile ID | Walk to and excavate the selected pile |
| `SnowAction.throwSnowball` / 打雪仗 | None | Throw a real ball into free snow |
| `SnowAction.smash` / 搞破坏 | Unnamed snowman ID | Collapse it into a snowbank |
| `SnowAction.buildBeside` / 挨着堆 | Snowman ID | Build another beside it without moving the original |
| `SnowAction.name` / 起名 | Snowman ID + name (1–12 characters) | Add a label; named snowmen resist Clawd's destructive action |

```dart
final id = scene.play(SnowAction.dig, target: 'actual-id-from-look');
// Poll on your own transport or UI tick:
final receipt = scene.receipts[id]; // null means queued / running
```

For agent-issued commands use stable request IDs, not message text:

```dart
scene.acceptCommands([
  {'id': 'request-2026-0001', 'action': '刨雪人', 'target': targetId},
]);
```

Repeated IDs are deduplicated. `done` means a real finished effect; `blocked` means no safe route or invalid action; `missing` means the target no longer exists; `cancelled` means the user interrupted or the scene was closed. Do not treat enqueue as success. Named protection applies to Clawd, not manual gestures.

## Persistence and offline operation

Keep a different `SnowConversationScene` per conversation/device. Store `scene.snapshot()` in your own local or authenticated private storage only when non-null; restore it before mounting. Use `preserveOnClose: true` if toggling the effect off should preserve geometry. The same standalone web example saves the geometry per demo conversation locally on the device.

For an optional transport, keep a durable queue in your host: when a device is unavailable, retain the explicit action and deliver the same request ID when the scene is next mounted. The Flutter client executes only when mounted, and reports the receipt afterwards. `commandState()` and `restoreCommandState()` support persisting pending IDs and receipts separately; save geometry and terminal receipts together in your host, and do not automatically replay an interrupted in-flight action after an unclean shutdown. The component has no built-in server, account, secret, or public endpoint. Validate caller authorization and target IDs in your own bridge.

The demo uses synthetic scene data and real rendered simulation frames; no original chat content is needed.
