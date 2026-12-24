import 'package:flutter_test/flutter_test.dart';
import 'package:snow_playground/snow_playground.dart';

void main() {
  test('external request IDs are idempotent and pending commands restore', () {
    final scene = SnowConversationScene();
    final raw = {'id': 'demo-1', 'action': '刨雪人', 'target': 'snowman-1'};
    scene.acceptCommands([raw, raw]);
    expect(scene.look()['pending'], ['demo-1']);
    expect(scene.remoteReady, true);
    final restored = SnowConversationScene()
      ..restoreCommandState(scene.commandState());
    expect(restored.look()['pending'], ['demo-1']);
    restored.close();
    expect(restored.receipts['demo-1'], 'cancelled');
    final terminal = SnowConversationScene()
      ..restoreCommandState(restored.commandState());
    terminal.acceptCommands([raw]);
    expect(terminal.look()['pending'], isEmpty);
    expect(terminal.receipts['demo-1'], 'cancelled');
  });
  test('preserve close restores the same snow geometry', () {
    final scene = SnowConversationScene()
      ..restore({
        'width': 350,
        'depth': List.filled(96, 2.5),
        'piles': [
          {
            'id': 'example',
            'x': .5,
            'radii': [15, 12],
            'support': 0,
            'name': 'Frost'
          }
        ],
      })
      ..open = true;
    scene.close(preserve: true);
    expect(scene.open, false);
    final saved = scene.snapshot()!;
    final restored = SnowConversationScene()..restore(saved);
    expect(restored.snapshot()!['piles'], saved['piles']);
    expect(restored.snapshot()!['depth'], saved['depth']);
  });
}
