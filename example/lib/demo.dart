import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:snow_playground/snow_playground.dart';

/// Storage adapter keeps the example testable without platform plugins.
abstract interface class DemoStorage {
  String? getString(String key);
  bool? getBool(String key);
  Future<bool> setString(String key, String value);
  Future<bool> setBool(String key, bool value);
}

class Demo extends StatefulWidget {
  const Demo({super.key, this.fontFamily, this.prefs});
  final DemoStorage? prefs;
  final String? fontFamily;
  @override
  State<Demo> createState() => _DemoState();
}

class _DemoState extends State<Demo> {
  bool dark = false;
  final scenes = [
    SnowConversationScene()..open = true,
    SnowConversationScene()..open = true,
  ];
  final messages = [
    ['Snow is falling outside.', 'Stay a while and build something little.'],
    ['A quiet afternoon.'],
  ];
  var current = 0;
  final input = TextEditingController();
  Timer? timer;
  String? lastCommand;
  @override
  void initState() {
    super.initState();
    for (var i = 0; i < scenes.length; i++) {
      final saved = widget.prefs?.getString('snow_scene_$i');
      if (saved != null) {
        try {
          final data = jsonDecode(saved) as Map<String, dynamic>;
          scenes[i].restore(data);
          scenes[i].open = widget.prefs?.getBool('snow_open_$i') ?? true;
        } catch (_) {}
      }
    }
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      for (var i = 0; i < scenes.length; i++) {
        final snapshot = scenes[i].snapshot();
        if (snapshot != null) {
          widget.prefs?.setString('snow_scene_$i', jsonEncode(snapshot));
        }
        widget.prefs?.setBool('snow_open_$i', scenes[i].open);
      }
      if (mounted && lastCommand != null) setState(() {});
    });
  }

  Future<void> play(SnowAction action) async {
    final scene = scenes[current];
    if (!scene.open) {
      setState(() => scene.open = true);
    }
    if (scene.editing) return;
    String? target, name;
    if (action != SnowAction.throwSnowball) {
      final piles = (scene.snapshot()?['piles'] as List? ?? [])
          .where((p) => action == SnowAction.build
              ? (p['radii'] as List).length < 3
              : (p['radii'] as List).length >= 2)
          .toList();
      if (piles.isEmpty && action != SnowAction.build) return;
      if (piles.isNotEmpty) {
        target = await showDialog<String>(
          context: context,
          builder: (ctx) => SimpleDialog(
            title: const Text('Choose a snowman'),
            children: [
              for (final p in piles)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(ctx, p['id'] as String),
                  child: Text(
                      "${p['name'] ?? 'Snowman'} · ${(p['radii'] as List).length} balls · ${((p['x'] as num) * 100).round()}%"),
                ),
              if (action == SnowAction.build)
                SimpleDialogOption(
                    onPressed: () => Navigator.pop(ctx, ''),
                    child: const Text('Let Clawd choose')),
            ],
          ),
        );
        if (!mounted || target == null) return;
        if (target.isEmpty) target = null;
      }
    }
    if (action == SnowAction.name) {
      final controller = TextEditingController();
      name = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
                title: const Text('Name your snowman'),
                content: TextField(
                    controller: controller, maxLength: 12, autofocus: true),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, controller.text),
                      child: const Text('Name'))
                ],
              ));
      controller.dispose();
      if (!mounted || name == null || name.trim().isEmpty) return;
    }
    setState(
        () => lastCommand = scene.play(action, target: target, name: name));
  }

  String label(SnowAction action) => switch (action) {
        SnowAction.build => 'Build snowman',
        SnowAction.dig => 'Dig out',
        SnowAction.throwSnowball => 'Snowball fight',
        SnowAction.smash => 'Smash unnamed',
        SnowAction.buildBeside => 'Build beside',
        SnowAction.name => 'Name snowman',
      };
  @override
  void dispose() {
    timer?.cancel();
    input.dispose();
    super.dispose();
  }

  void send() {
    final text = input.text.trim();
    if (text.isEmpty) return;
    setState(() {
      messages[current].add(text);
      input.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final scene = scenes[current];
    final background = dark ? const Color(0xff20232a) : const Color(0xfff4f4ef);
    final ink = dark ? const Color(0xffe6e7eb) : const Color(0xff363c41);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        fontFamily: widget.fontFamily,
        useMaterial3: true,
        brightness: dark ? Brightness.dark : Brightness.light,
      ),
      home: Scaffold(
        backgroundColor: background,
        appBar: AppBar(
          backgroundColor: background,
          foregroundColor: ink,
          surfaceTintColor: Colors.transparent,
          title:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Snow Playground', overflow: TextOverflow.ellipsis),
            if (lastCommand != null)
              Text(scene.receipts[lastCommand] ?? 'Clawd is playing…',
                  style: const TextStyle(fontSize: 11)),
          ]),
          actions: [
            PopupMenuButton<SnowAction>(
              tooltip: 'Clawd snow actions',
              icon: const Icon(Icons.pets),
              onSelected: play,
              itemBuilder: (_) => [
                for (final action in SnowAction.values)
                  PopupMenuItem(value: action, child: Text(label(action))),
              ],
            ),
            IconButton(
              tooltip: 'Inspect snow scene',
              icon: const Icon(Icons.visibility_outlined),
              onPressed: () => showDialog(
                  context: context,
                  builder: (ctx) => AlertDialog(
                        title: const Text('Snow scene'),
                        content: SizedBox(
                            width: 360,
                            child: SingleChildScrollView(
                                child: SelectableText(
                                    const JsonEncoder.withIndent('  ')
                                        .convert(scene.look())))),
                        actions: [
                          TextButton(
                              onPressed: () => Navigator.pop(ctx),
                              child: const Text('Close'))
                        ],
                      )),
            ),
            IconButton(
              tooltip: 'Change conversation',
              onPressed: () => setState(() {
                current = 1 - current;
                lastCommand = null;
              }),
              icon: const Icon(Icons.swap_horiz),
            ),
            IconButton(
              tooltip: scene.open ? 'Turn snow off' : 'Turn snow on',
              onPressed: () => setState(() {
                if (scene.open) {
                  scene.close(preserve: true);
                } else {
                  scene.open = true;
                }
              }),
              icon: Icon(scene.open ? Icons.ac_unit : Icons.wb_sunny_outlined),
            ),
            IconButton(
              tooltip: 'Change theme',
              onPressed: () => setState(() => dark = !dark),
              icon: Icon(
                dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 920),
              child: SnowChatLayout(
                key: ValueKey(current),
                enabled: scene.open,
                scene: scene,
                preserveOnClose: true,
                dark: dark,
                historyBuilder: (context, clearance) => ListView.builder(
                  padding: EdgeInsets.fromLTRB(24, 20, 24, 12 + clearance),
                  reverse: true,
                  itemCount: messages[current].length,
                  itemBuilder: (context, index) {
                    final count = messages[current].length;
                    final message = messages[current][count - 1 - index];
                    return Align(
                      alignment: index.isEven
                          ? Alignment.centerLeft
                          : Alignment.centerRight,
                      child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: dark ? const Color(0xff333943) : Colors.white,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Text(
                          message,
                          style: TextStyle(color: ink, fontSize: 16),
                        ),
                      ),
                    );
                  },
                ),
                composer: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(18, 8, 8, 8),
                    decoration: BoxDecoration(
                      color: dark ? const Color(0xff333943) : Colors.white,
                      borderRadius: BorderRadius.circular(25),
                      border: Border.all(
                        color: dark ? Colors.white12 : Colors.black12,
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: input,
                            onSubmitted: (_) => send(),
                            decoration: const InputDecoration(
                              hintText: 'Write a message…',
                              border: InputBorder.none,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Send',
                          onPressed: send,
                          icon: const Icon(Icons.arrow_upward),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
