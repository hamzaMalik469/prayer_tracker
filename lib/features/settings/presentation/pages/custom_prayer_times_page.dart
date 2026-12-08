library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/di/injection_container.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../prayer_times/data/datasources/prayer_times_custom_datasource.dart';
import '../../../prayer_times/domain/entities/prayer_time_entity.dart';
import '../../../prayer_times/presentation/providers/next_prayer_provider.dart';
import '../../../prayer_times/presentation/providers/prayer_times_provider.dart';
import '../../presentation/providers/settings_provider.dart';

enum JamaahMode { auto, manual }

enum PakistaniFiqh {
  deobandi(
    'Hanafi / Deobandi',
    defaultOffsets: {
      'fajr': 45, // Isfar (delayed until morning light brightens)
      'dhuhr': 20,
      'asr': 20, // Mithl-2 (double shadow)
      'maghrib': 7, // Immediate ta'jeel
      'isha': 25,
    },
    defaultFixed: {
      'dhuhr': true,
      'isha': true,
    },
    defaultFixedTimes: {
      'dhuhr': TimeOfDay(hour: 13, minute: 30), // 1:30 PM
      'isha': TimeOfDay(hour: 20, minute: 30), // 8:30 PM
    },
  ),
  barelvi(
    'Hanafi / Barelvi',
    defaultOffsets: {
      'fajr': 35, // Isfar
      'dhuhr': 15,
      'asr': 15, // Mithl-2
      'maghrib': 5,
      'isha': 20,
    },
    defaultFixed: {
      'dhuhr': true,
      'isha': true,
    },
    defaultFixedTimes: {
      'dhuhr': TimeOfDay(hour: 13, minute: 30), // 1:30 PM
      'isha': TimeOfDay(hour: 20, minute: 30), // 8:30 PM
    },
  ),
  ahleHadees(
    'Ahle Hadees',
    defaultOffsets: {
      'fajr': 15, // Taghlees (promptly while still dark)
      'dhuhr': 15,
      'asr': 15, // Mithl-1 (single shadow)
      'maghrib': 5,
      'isha': 15,
    },
    defaultFixed: {
      'dhuhr': true,
      'isha': true,
    },
    defaultFixedTimes: {
      'dhuhr': TimeOfDay(hour: 13, minute: 15), // 1:15 PM
      'isha': TimeOfDay(hour: 20, minute: 0), // 8:00 PM
    },
  ),
  jafari(
    'Shia (Ja\'fari)',
    defaultOffsets: {
      'fajr': 25,
      'dhuhr': 15,
      'asr': 0, // Frequently offered combined right after Dhuhr
      'maghrib': 10,
      'isha': 0, // Frequently offered combined right after Maghrib
    },
    defaultFixed: {
      'dhuhr': true,
      'asr': false,
      'maghrib': false,
      'isha': false,
    },
    defaultFixedTimes: {
      'dhuhr': TimeOfDay(hour: 13, minute: 15), // 1:15 PM
    },
  ),
  custom(
    'Custom Presets',
    defaultOffsets: {
      'fajr': 25,
      'dhuhr': 15,
      'asr': 15,
      'maghrib': 5,
      'isha': 15,
    },
    defaultFixed: {},
    defaultFixedTimes: {},
  );

  final String displayName;
  final Map<String, int> defaultOffsets;
  final Map<String, bool> defaultFixed;
  final Map<String, TimeOfDay> defaultFixedTimes;

  const PakistaniFiqh(
    this.displayName, {
    required this.defaultOffsets,
    this.defaultFixed = const {},
    this.defaultFixedTimes = const {},
  });
}

class CustomPrayerTimesPage extends StatefulWidget {
  const CustomPrayerTimesPage({super.key});

  @override
  State<CustomPrayerTimesPage> createState() => _CustomPrayerTimesPageState();
}

class _CustomPrayerTimesPageState extends State<CustomPrayerTimesPage> {
  final _controllers = <String, TextEditingController>{};
  bool _isLoading = true;
  bool _hasCustom = false;

  // Mode and Fiqh state
  JamaahMode _mode = JamaahMode.auto;
  PakistaniFiqh _selectedFiqh = PakistaniFiqh.deobandi;
  late Map<String, int> _offsets;

  // Fixed Prayer states
  final Map<String, bool> _isFixed = {
    'fajr': false,
    'dhuhr': true, // Dhuhr is typically fixed in Pakistan (e.g. 1:30 PM)
    'asr': false,
    'maghrib': false, // Maghrib is almost always offset from Adhan
    'isha': true, // Isha is typically fixed (e.g. 8:30 PM)
  };

  final Map<String, TimeOfDay> _fixedTimes = {
    'fajr': const TimeOfDay(hour: 5, minute: 30),
    'dhuhr': const TimeOfDay(hour: 13, minute: 30),
    'asr': const TimeOfDay(hour: 16, minute: 45),
    'maghrib': const TimeOfDay(hour: 18, minute: 15),
    'isha': const TimeOfDay(hour: 20, minute: 30),
  };

  static const _prayerKeys = ['fajr', 'dhuhr', 'asr', 'maghrib', 'isha'];

  @override
  void initState() {
    super.initState();
    _offsets = Map.from(_selectedFiqh.defaultOffsets);
    for (final id in _prayerKeys) {
      _controllers[id] = TextEditingController();
    }
    _loadExisting();
  }

  Future<void> _loadExisting() async {
    final ds = sl<PrayerTimesCustomDataSource>();
    final times = await ds.getCustomTimes();

    if (times != null && times.isNotEmpty) {
      _hasCustom = true;
      for (final entry in times.entries) {
        _controllers[entry.key]?.text = entry.value;

        // Parse and populate fixed times from existing saved values
        final parts = entry.value.split(':');
        if (parts.length == 2) {
          final h = int.tryParse(parts[0]);
          final m = int.tryParse(parts[1]);
          if (h != null && m != null) {
            _fixedTimes[entry.key] = TimeOfDay(hour: h, minute: m);
          }
        }
      }
    } else {
      // Pre-fill with calculated start times
      final timesProvider = context.read<PrayerTimesProvider>();
      final today = timesProvider.todayTimes;
      if (today != null) {
        for (final prayer in today.obligatory) {
          final key = prayer.prayerType.identifier;
          _controllers[key]?.text = _formatHHMM(prayer.time);
          _fixedTimes[key] = TimeOfDay(
            hour: prayer.time.hour,
            minute: prayer.time.minute,
          );
        }
      }
    }

    if (mounted) setState(() => _isLoading = false);
  }

  String _formatHHMM(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  String _formatDisplay(DateTime t) => DateFormat('h:mm a').format(t);

  String _formatTimeOfDay(TimeOfDay tod) {
    final now = DateTime.now();
    final dt = DateTime(now.year, now.month, now.day, tod.hour, tod.minute);
    return DateFormat('h:mm a').format(dt);
  }

  DateTime _getBaseTime(String prayerKey) {
    final timesProvider = context.read<PrayerTimesProvider>();
    final today = timesProvider.todayTimes;
    if (today != null) {
      for (final p in today.obligatory) {
        if (p.prayerType.identifier == prayerKey) {
          return p.time;
        }
      }
    }

    final now = DateTime.now();
    return switch (prayerKey) {
      'fajr' => DateTime(now.year, now.month, now.day, 5, 0),
      'dhuhr' => DateTime(now.year, now.month, now.day, 12, 30),
      'asr' => DateTime(now.year, now.month, now.day, 16, 15),
      'maghrib' => DateTime(now.year, now.month, now.day, 18, 0),
      'isha' => DateTime(now.year, now.month, now.day, 19, 30),
      _ => now,
    };
  }

  DateTime _getCalculatedJamaahTime(String prayerKey) {
    final base = _getBaseTime(prayerKey);
    final offset = _offsets[prayerKey] ?? 0;
    return base.add(Duration(minutes: offset));
  }

  Future<void> _pickFixedTime(String prayerKey) async {
    final current = _fixedTimes[prayerKey] ?? TimeOfDay.now();
    final picked = await showTimePicker(
      context: context,
      initialTime: current,
      helpText: 'Select fixed time for ${prayerKey.toUpperCase()}',
    );

    if (picked != null) {
      setState(() {
        _fixedTimes[prayerKey] = picked;
      });
    }
  }

  Future<void> _save() async {
    final times = <String, String>{};

    if (_mode == JamaahMode.auto) {
      for (final key in _prayerKeys) {
        if (_isFixed[key] == true) {
          final tod = _fixedTimes[key]!;
          final formatted =
              '${tod.hour.toString().padLeft(2, '0')}:${tod.minute.toString().padLeft(2, '0')}';
          times[key] = formatted;
        } else {
          final jamaah = _getCalculatedJamaahTime(key);
          times[key] = _formatHHMM(jamaah);
        }
      }
    } else {
      for (final entry in _controllers.entries) {
        final value = entry.value.text.trim();
        if (value.isEmpty) continue;

        final parts = value.split(':');
        if (parts.length != 2) {
          AppSnackbar.showError(
            context,
            'Use HH:MM 24-hr format for ${entry.key.toUpperCase()} (e.g. 13:45).',
          );
          return;
        }
        final h = int.tryParse(parts[0]);
        final m = int.tryParse(parts[1]);
        if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) {
          AppSnackbar.showError(
            context,
            'Invalid time bounds for ${entry.key.toUpperCase()}.',
          );
          return;
        }
        times[entry.key] = value;
      }
    }

    final ds = sl<PrayerTimesCustomDataSource>();
    await ds.saveCustomTimes(times);

    if (!mounted) return;

    final settings = context.read<SettingsProvider>();
    await context.read<PrayerTimesProvider>().calculatePrayerTimes(
          location: settings.locationSettings,
          settings: settings.prayerSettings,
        );
    if (!mounted) return;
    await context.read<NextPrayerProvider>().start(
          location: settings.locationSettings,
          settings: settings.prayerSettings,
        );

    if (!mounted) return;
    AppSnackbar.showSuccess(context, 'Mosque Jama\'ah timings saved.');
    Navigator.pop(context);
  }

  Future<void> _clearCustom() async {
    final ds = sl<PrayerTimesCustomDataSource>();
    await ds.clearCustomTimes();

    if (!mounted) return;

    final settings = context.read<SettingsProvider>();
    await context.read<PrayerTimesProvider>().calculatePrayerTimes(
          location: settings.locationSettings,
          settings: settings.prayerSettings,
        );

    if (!mounted) return;
    AppSnackbar.showSuccess(context, 'Reset to calculated timings.');
    Navigator.pop(context);
  }

  Future<void> _pickTimeForManualField(String prayerKey) async {
    TimeOfDay initial = TimeOfDay.now();
    final currentText = _controllers[prayerKey]?.text.trim() ?? '';
    if (currentText.contains(':')) {
      final parts = currentText.split(':');
      final h = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      if (h != null && m != null) {
        initial = TimeOfDay(hour: h, minute: m);
      }
    }

    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
    );

    if (picked != null) {
      final formatted =
          '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
      setState(() {
        _controllers[prayerKey]?.text = formatted;
      });
    }
  }

  void _adjustOffset(String key, int delta) {
    setState(() {
      final current = _offsets[key] ?? 0;
      final updated = (current + delta).clamp(0, 120);
      _offsets[key] = updated;
      _selectedFiqh = PakistaniFiqh.custom;
    });
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Mosque Jama\'ah Times'),
        actions: [
          if (_hasCustom)
            TextButton(
              onPressed: _clearCustom,
              child:
                  Text('Reset All', style: TextStyle(color: colorScheme.error)),
            ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              children: [
                // Mode Toggle
                SegmentedButton<JamaahMode>(
                  segments: const [
                    ButtonSegment(
                      value: JamaahMode.auto,
                      icon: Icon(Icons.auto_awesome_rounded),
                      label: Text('Smart / Preset'),
                    ),
                    ButtonSegment(
                      value: JamaahMode.manual,
                      icon: Icon(Icons.edit_note_rounded),
                      label: Text('Manual All'),
                    ),
                  ],
                  selected: {_mode},
                  onSelectionChanged: (newSelection) {
                    setState(() => _mode = newSelection.first);
                  },
                ),
                const SizedBox(height: AppSpacing.md),

                // Content View
                if (_mode == JamaahMode.auto) ...[
                  _buildAutoHeader(colorScheme),
                  const SizedBox(height: AppSpacing.md),
                  ..._prayerKeys
                      .map((key) => _buildAutoPrayerCard(key, colorScheme)),
                ] else ...[
                  _buildManualHeader(colorScheme),
                  const SizedBox(height: AppSpacing.md),
                  ..._buildManualFields(),
                ],

                const SizedBox(height: AppSpacing.xl),

                // Save Action
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _save,
                    icon: const Icon(Icons.check_circle_outline_rounded),
                    label: Text(
                      _mode == JamaahMode.auto
                          ? 'Save Mosque Timings'
                          : 'Save Manual Times',
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildAutoHeader(ColorScheme colorScheme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: colorScheme.primaryContainer.withOpacity(0.6),
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          child: Row(
            children: [
              Icon(Icons.info_outline_rounded,
                  color: colorScheme.onPrimaryContainer, size: 20),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Choose your Fiqh preset. You can keep prayers relative to Adhan (+min) or fix any specific prayer to a permanent clock time (e.g. Dhuhr at 1:30 PM).',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colorScheme.onPrimaryContainer,
                        height: 1.4,
                      ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        // School of Thought Dropdown
        DropdownButtonFormField<PakistaniFiqh>(
          value: _selectedFiqh,
          decoration: InputDecoration(
            labelText: 'School of Thought (Pakistan)',
            prefixIcon: const Icon(Icons.mosque_outlined),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
          ),
          items: PakistaniFiqh.values.map((fiqh) {
            return DropdownMenuItem(
              value: fiqh,
              child: Text(fiqh.displayName),
            );
          }).toList(),
          onChanged: (fiqh) {
            if (fiqh == null) return;
            setState(() {
              _selectedFiqh = fiqh;
              _offsets = Map.from(fiqh.defaultOffsets);
            });
          },
        ),
      ],
    );
  }

  Widget _buildAutoPrayerCard(String prayerKey, ColorScheme colorScheme) {
    final baseTime = _getBaseTime(prayerKey);
    final offset = _offsets[prayerKey] ?? 0;
    final jamaahTime = _getCalculatedJamaahTime(prayerKey);
    final isFixed = _isFixed[prayerKey] ?? false;
    final fixedTime = _fixedTimes[prayerKey] ?? TimeOfDay.now();
    final name = prayerKey[0].toUpperCase() + prayerKey.substring(1);

    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          children: [
            // Header Row: Name & Active Time
            Row(
              children: [
                Icon(_iconFor(prayerKey), color: colorScheme.primary),
                const SizedBox(width: AppSpacing.sm),
                Text(
                  name,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const Spacer(),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      'Adhan: ${_formatDisplay(baseTime)}',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                    ),
                    Text(
                      isFixed
                          ? 'Jama\'ah: ${_formatTimeOfDay(fixedTime)}'
                          : 'Jama\'ah: ${_formatDisplay(jamaahTime)}',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            color: colorScheme.primary,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),

            // Mode Selector: Offset vs Fixed
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  ChoiceChip(
                    label: Text('After Adhan (+min)',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: isFixed
                                ? colorScheme.onSurfaceVariant
                                : colorScheme.onPrimaryContainer,
                            fontWeight: FontWeight.bold)),
                    selected: !isFixed,
                    onSelected: (selected) {
                      if (selected) {
                        setState(() => _isFixed[prayerKey] = false);
                      }
                    },
                    visualDensity: VisualDensity.compact,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  ChoiceChip(
                    avatar: Icon(
                      Icons.lock_clock_rounded,
                      size: 16,
                      color: isFixed
                          ? colorScheme.onPrimaryContainer
                          : colorScheme.onSurfaceVariant,
                    ),
                    label: Text('Fix Time',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: isFixed
                                ? colorScheme.onSurfaceVariant
                                : colorScheme.onPrimaryContainer,
                            fontWeight: FontWeight.bold)),
                    selected: isFixed,
                    onSelected: (selected) {
                      if (selected) {
                        setState(() => _isFixed[prayerKey] = true);
                      }
                    },
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),
            const Divider(height: AppSpacing.lg),

            // Controls based on selection
            if (isFixed) ...[
              // Fixed Time Selector Box (Responsive)
              InkWell(
                onTap: () => _pickFixedTime(prayerKey),
                borderRadius: BorderRadius.circular(AppRadius.md),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.sm,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest.withOpacity(0.5),
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    border: Border.all(color: colorScheme.outlineVariant),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.schedule_rounded,
                        color: colorScheme.primary,
                        size: 22,
                      ),
                      const SizedBox(width: AppSpacing.sm),

                      // 1. Expanded ensures the text takes only available space and doesn't push the button off-screen
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _formatTimeOfDay(fixedTime),
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: colorScheme.primary,
                                  ),
                            ),
                            Text(
                              'Fixed clock time (Tap to change)',
                              maxLines: 1,
                              overflow: TextOverflow
                                  .ellipsis, // 2. Prevents overflow on small screens
                              style: Theme.of(context)
                                  .textTheme
                                  .labelSmall
                                  ?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),

                      // 3. Compact action button that fits any screen size
                      FilledButton.tonalIcon(
                        onPressed: () => _pickFixedTime(prayerKey),
                        icon: const Icon(Icons.edit_rounded, size: 14),
                        label: const Text('Change'),
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm,
                            vertical: 0,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ] else ...[
              // Relative Offset Controls
              Row(
                children: [
                  Text(
                    '+$offset min after Adhan',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                  const Spacer(),
                  IconButton.filledTonal(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.remove, size: 16),
                    onPressed:
                        offset > 0 ? () => _adjustOffset(prayerKey, -1) : null,
                  ),
                  const SizedBox(width: 4),
                  IconButton.filledTonal(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.add, size: 16),
                    onPressed:
                        offset < 120 ? () => _adjustOffset(prayerKey, 1) : null,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              // Preset Chips
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [5, 10, 15, 20].map((mins) {
                    final isCurrent = offset == mins;
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text('+$mins m',
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(
                                    color: isFixed
                                        ? colorScheme.onSurfaceVariant
                                        : colorScheme.onPrimaryContainer,
                                    fontWeight: FontWeight.bold)),
                        selected: isCurrent,
                        onSelected: (_) {
                          setState(() {
                            _offsets[prayerKey] = mins;
                            _selectedFiqh = PakistaniFiqh.custom;
                          });
                        },
                        visualDensity: VisualDensity.compact,
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildManualHeader(ColorScheme colorScheme) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        children: [
          Icon(Icons.access_time_rounded,
              color: colorScheme.onSurfaceVariant, size: 20),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              'Enter exact congregational times in 24-hr format (HH:MM) or tap the clock icon to pick times.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    height: 1.4,
                  ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildManualFields() {
    final labels = {
      'fajr': 'Fajr Jama\'ah',
      'dhuhr': 'Dhuhr Jama\'ah',
      'asr': 'Asr Jama\'ah',
      'maghrib': 'Maghrib Jama\'ah',
      'isha': 'Isha Jama\'ah',
    };

    return labels.entries.map((entry) {
      return Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.md),
        child: TextField(
          controller: _controllers[entry.key],
          keyboardType: TextInputType.datetime,
          decoration: InputDecoration(
            labelText: entry.value,
            hintText: 'HH:MM (24-hr format)',
            prefixIcon: Icon(_iconFor(entry.key)),
            suffixIcon: IconButton(
              icon: const Icon(Icons.schedule_rounded),
              tooltip: 'Pick time',
              onPressed: () => _pickTimeForManualField(entry.key),
            ),
          ),
        ),
      );
    }).toList();
  }

  IconData _iconFor(String prayer) => switch (prayer) {
        'fajr' => Icons.dark_mode_outlined,
        'dhuhr' => Icons.light_mode_outlined,
        'asr' => Icons.wb_cloudy_outlined,
        'maghrib' => Icons.nights_stay_outlined,
        'isha' => Icons.bedtime_outlined,
        _ => Icons.access_time_rounded,
      };
}
