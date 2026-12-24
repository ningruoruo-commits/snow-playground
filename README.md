# Snow Playground

A tiny winter world for a chat composer. Snow slowly collects along the rounded input edge; you can brush it away, roll snowballs, lift and stack them, and watch little snowmen look back at you.

An independently written, local-only Flutter component inspired by the playful winter interactions in chat interfaces. No account, backend or API key needed. Two small pixel-art sprite poses are included from [Crab Runway](https://github.com/ningruoruo-commits/crab-runway), under its MIT license.

<p align="center">
  <img src="docs/desktop.png" width="65%" alt="Desktop snowman in a dark chat">
  <img src="docs/mobile.png" width="29%" alt="Mobile snowman in a light chat">
</p>

## New in 1.1 — Clawd joins the snow

<p align="center">
  <img src="docs/walk-dig.gif" width="48%" alt="Clawd walks uphill, then digs out a buried snowman">
  <img src="docs/lift-stack.gif" width="48%" alt="Clawd carries a real snowball above a crowded group and stacks it">
</p>
<p align="center">
  <img src="docs/snowball-fight.gif" width="64%" alt="Clawd rolls and throws a snowball">
</p>

These are rendered frames of the actual Flutter simulation (sampled at 10 fps and sped up for illustration), not mock animations. Clawd walks in from the edge, follows the actual snow surface, rolls, carries, stacks, excavates, throws, names, or crumbles real scene objects. Snowmen can be named and protected from Clawd. The host can inspect the scene, queue explicit actions and save it between sessions.

## Features

- Falling snow, slowly accumulating powder, rounded snowbanks that refill after clearing.
- Roll, lift and place snowballs; two- and three-ball snowmen, expressive faces and a red scarf.
- Multiple independent snowmen; detaching a top ball, throwing balls off the edge, and crumbling impacts that leave snow behind.
- Mouse hover brushes powder; touch quick swipe brushes, a short hold (~220 ms) before dragging rolls a new ball.
- A transparent overlay: snow can cover a little text, but other chat space remains interactive.
- Light/dark colors, attachment previews above the snow, optional in-memory scene state per conversation and JSON snapshot/restore.
- Six explicit pet actions, terrain following, equal-length animated legs, safe carry fallback when snowmen are crowded, and action receipts.

## Installation (Flutter)

Add this to an existing Flutter project's `pubspec.yaml`:

```yaml
dependencies:
  snow_playground:
    git:
      url: https://github.com/ningruoruo-commits/snow-playground.git
```

Run `flutter pub get`. The package requires Flutter and has no third-party runtime dependencies.

### Attach it to an existing chat

```dart
import 'package:snow_playground/snow_playground.dart';

// Inside a bounded, full-height area, such as Expanded or Scaffold.body:
SnowChatLayout(
  enabled: snowEnabled,
  scene: conversationSnow, // optional persistent-in-memory SnowConversationScene
  historyBuilder: (context, clearance) => ListView.builder(
    reverse: true,
    padding: EdgeInsets.fromLTRB(16, 12, 16, 8 + clearance),
    itemCount: messages.length,
    itemBuilder: (context, index) => buildMessage(messages[index]),
  ),
  composer: existingComposer, // include your normal horizontal padding
  // attachments: existingPreview,
  // attachmentExtent: 68,
);
```

Keep `SnowConversationScene()` in your chat state, not in build(). Give every chat its own scene, or use `SnowConversationScenes.of(sessionScope, conversationId)`. Re-key the layout when changing conversations. By default closing snow mode clears that scene. Set `preserveOnClose: true` to keep it when switching modes. For durable storage, save the non-null `scene.snapshot()` yourself and restore it before mounting.

Your message list, input field, send button, attachment picker and backend stay yours. `SnowChatLayout` only supplies the visual/gesture layers and scrollable bottom padding. For more control, use `SnowPlayground(overlay: true, scene: ..., onClose: ...)` and `SnowfallLayer(dark: ...)` separately with a composited anchor.

### Let an assistant play

```dart
final picture = conversationSnow.look();
final id = conversationSnow.play(SnowAction.build);
// Inspect conversationSnow.receipts[id] for the actual outcome.
```

See [agent integration](docs/agent-integration.md) for all six actions, target IDs, receipts, persistence and host-side offline queuing. The package has no external model dependency. The example presents a pet action menu and scene inspector; its saved demo snow is stored locally on your device.

## Controls

| Desktop | Phone |
|---|---|
| Move the pointer across loose snow to brush it away | Swipe quickly across loose snow to brush it away |
| Press and drag across the snow to roll | Hold on snow briefly, then drag to roll |
| Drag a ball up, then release above another | Same |
| Pull the top ball up to detach it | Same |
| Press and drag across a snowman's bottom to crumble it | Same |

Try dropping a large ball onto a tall snowman; it can crumble into powder. Switching themes changes the contrast, not the physics. Flip the snow toggle outside the overlay to turn it off.

## Run the demonstration

```sh
git clone https://github.com/ningruoruo-commits/snow-playground.git
cd snow-playground/example
flutter pub get
flutter run -d chrome
```

A Flutter web demo is included for trying the effect in a browser. For non-Flutter HTML/React/Vue hosts, this package is **not** a native JavaScript component; the browser demo is a standalone Flutter app.

Run automated tests from the repository root with `flutter test`.

---

# 中文

一个可以放在聊天输入框上的互动雪景。雪会慢慢积厚，可以扫雪、滚雪球、托起、叠雪人、将雪球摔成雪堆。双球有脸、三球有红围巾，允许多个雪人共存；鼠标移动时雪人会看向你。

新版本小螃蟹会从边缘走进来，依照雪地上坡下坡，能真实堆雪人、刨雪人、打雪仗、搞破坏、挨着堆和起名。遇到拥挤的雪人会举起雪球绕过去，四条腿等长。已命名雪人不会被螃蟹破坏。支持查看雪地对象、动作回执、存档恢复；如需从自己的 AI 发起动作，见[接入说明](docs/agent-integration.md)，现有前端的工具桥自行连接。示例内有动作菜单及查看雪地按钮。

Flutter 项目直接使用上方 Git 依赖，无需后端或 API。自带可运行的浏览器示例，普通 HTML/React/Vue 前端暂不是原生 JavaScript 接入。

- **电脑：** 鼠标划过扫雪，按住拖动滚球。
- **手机：** 轻扫清雪，按住短短一瞬再拖动滚球。
- **通用：** 托起雪球放在顶部堆合，向上拖头部拆分，按住底球划动使其碎成雪堆。聊天记录、输入框和发送功能由接入方保留。

## License

MIT · © 2026 若若 (ningruoruo-commits)
