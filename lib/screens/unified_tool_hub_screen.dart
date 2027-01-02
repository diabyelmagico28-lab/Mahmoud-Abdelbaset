import '../services/speech_service.dart';
import '../services/tts_service.dart';
import 'package:flutter/material.dart';

class HubSubTab {
  final String label;
  final IconData icon;
  final WidgetBuilder builder;

  const HubSubTab({
    required this.label,
    required this.icon,
    required this.builder,
  });
}

/// Clean unified hub screen using a bottom NavigationBar so every merged tool
/// keeps its own native AppBar, Back button, actions, and Live Teacher Call bar
/// with zero double AppBars.
class UnifiedToolHubScreen extends StatefulWidget {
  final List<HubSubTab> tabs;
  final int initialIndex;

  const UnifiedToolHubScreen({
    super.key,
    required this.tabs,
    this.initialIndex = 0,
  });

  @override
  State<UnifiedToolHubScreen> createState() => _UnifiedToolHubScreenState();
}

class _UnifiedToolHubScreenState extends State<UnifiedToolHubScreen> {
  late int _index = widget.initialIndex.clamp(0, widget.tabs.length - 1);
  final Map<int, Widget> _built = {};

  @override
  Widget build(BuildContext context) {
    _built.putIfAbsent(_index, () => widget.tabs[_index].builder(context));

    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          for (int i = 0; i < widget.tabs.length; i++)
            TickerMode(enabled: i == _index, child: _built[i] ?? const SizedBox.shrink()),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        height: 64,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        onDestinationSelected: (i) {
          if (i == _index) return;
          TtsService().stop();
          SpeechService().stopListening();
          FocusManager.instance.primaryFocus?.unfocus();
          setState(() => _index = i);
        },
        destinations: widget.tabs
            .map((t) => NavigationDestination(
                  icon: Icon(t.icon, size: 22),
                  label: t.label,
                ))
            .toList(),
      ),
    );
  }
}
