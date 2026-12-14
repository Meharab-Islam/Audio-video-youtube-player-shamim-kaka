import 'package:flutter/material.dart';

import '../services/settings.dart';
import '../services/storage.dart';
import '../widgets/ui.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppSettings.instance;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final t = Theme.of(context);
        final scheme = t.colorScheme;
        return Scaffold(
          appBar: AppBar(),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                child: Text('Settings', style: t.textTheme.headlineMedium),
              ),
              _Group(
                title: 'Appearance',
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: Row(
                      children: [
                        for (final m in const [
                          (ThemeMode.light, Icons.light_mode_rounded, 'White'),
                          (ThemeMode.dark, Icons.dark_mode_rounded, 'Black'),
                          (
                            ThemeMode.system,
                            Icons.brightness_auto_rounded,
                            'System',
                          ),
                        ])
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              child: _ModeCard(
                                icon: m.$2,
                                label: m.$3,
                                selected: s.themeMode == m.$1,
                                onTap: () => s.setThemeMode(m.$1),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                    child: Text(
                      'Accent color',
                      style: t.textTheme.labelLarge?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 18),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        for (final e in AppSettings.colors.entries)
                          Tooltip(
                            message: e.key,
                            child: GestureDetector(
                              onTap: () => s.setSeed(e.value),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                width: 46,
                                height: 46,
                                padding: const EdgeInsets.all(3),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color:
                                        s.seed.toARGB32() == e.value.toARGB32()
                                        ? e.value
                                        : Colors.transparent,
                                    width: 2.5,
                                  ),
                                ),
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: e.value,
                                    shape: BoxShape.circle,
                                  ),
                                  child: s.seed.toARGB32() == e.value.toARGB32()
                                      ? const Icon(
                                          Icons.check_rounded,
                                          color: Colors.white,
                                          size: 20,
                                        )
                                      : null,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  _SwitchRow(
                    icon: Icons.fullscreen_rounded,
                    title: 'Full screen app',
                    subtitle: 'Hides the status bar and navigation bar',
                    value: s.fullScreen,
                    onChanged: s.setFullScreen,
                  ),
                ],
              ),
              _Group(
                title: 'Player',
                children: [
                  _SwitchRow(
                    icon: Icons.skip_next_rounded,
                    title: 'Auto play next',
                    subtitle: 'Plays the next item automatically when one ends',
                    value: s.autoPlayNext,
                    onChanged: s.setAutoPlayNext,
                  ),
                  _SwitchRow(
                    icon: Icons.brightness_6_rounded,
                    title: 'Remember brightness',
                    subtitle: 'Remembers the player brightness',
                    value: s.rememberBrightness,
                    onChanged: s.setRememberBrightness,
                  ),
                ],
              ),
              _Group(
                title: 'Gestures',
                children: const [
                  _InfoRow(
                    Icons.light_mode_outlined,
                    'Swipe up / down on the left side',
                    'Brightness',
                  ),
                  _InfoRow(
                    Icons.volume_up_outlined,
                    'Swipe up / down on the right side',
                    'Volume',
                  ),
                  _InfoRow(
                    Icons.swap_horiz_rounded,
                    'Swipe left / right',
                    'Seek',
                  ),
                  _InfoRow(
                    Icons.touch_app_outlined,
                    'Double tap right / left',
                    '+10s / −10s',
                  ),
                  _InfoRow(Icons.speed_rounded, 'Long press', '2x speed'),
                ],
              ),
              _Group(
                title: 'Data',
                children: [
                  ListTile(
                    leading: Icon(
                      Icons.delete_sweep_rounded,
                      color: scheme.error,
                    ),
                    title: Text(
                      'Clear watch history',
                      style: TextStyle(
                        color: scheme.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    onTap: () async {
                      await Storage.instance.clearHistory();
                      if (context.mounted) {
                        showToast(context, 'History cleared');
                      }
                    },
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Group extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _Group({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
            child: Text(
              title.toUpperCase(),
              style: t.textTheme.labelMedium?.copyWith(
                color: t.colorScheme.primary,
                letterSpacing: 1.2,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(children: children),
            ),
          ),
        ],
      ),
    );
  }
}

class _ModeCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _ModeCard({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return Material(
      color: selected ? s.primaryContainer : s.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: selected ? s.primary : Colors.transparent,
          width: 1.5,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Column(
            children: [
              Icon(
                icon,
                color: selected ? s.onPrimaryContainer : s.onSurfaceVariant,
              ),
              const SizedBox(height: 6),
              Text(
                label,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: selected ? s.onPrimaryContainer : s.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  const _SwitchRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => SwitchListTile(
    secondary: Icon(icon),
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
    subtitle: Text(subtitle),
    value: value,
    onChanged: onChanged,
  );
}

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String what;
  final String does;
  const _InfoRow(this.icon, this.what, this.does);

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return ListTile(
      dense: true,
      leading: Icon(icon),
      title: Text(what),
      trailing: Text(
        does,
        style: TextStyle(color: s.primary, fontWeight: FontWeight.w700),
      ),
    );
  }
}
