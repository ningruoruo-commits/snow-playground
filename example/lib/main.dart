import 'package:flutter/material.dart';
import 'package:snow_playground/snow_playground.dart';

void main() => runApp(const Demo());

class Demo extends StatefulWidget {
  const Demo({super.key, this.fontFamily});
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
  @override
  void dispose() {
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
          title: const Text('Snow Playground'),
          actions: [
            IconButton(
              tooltip: 'Change conversation',
              onPressed: () => setState(() => current = 1 - current),
              icon: const Icon(Icons.swap_horiz),
            ),
            IconButton(
              tooltip: scene.open ? 'Turn snow off' : 'Turn snow on',
              onPressed: () => setState(() {
                if (scene.open) {
                  scene.close();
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
