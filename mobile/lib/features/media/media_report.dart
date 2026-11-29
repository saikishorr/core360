import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/app_database.dart';
import '../../core/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/widgets.dart';
import 'media_history.dart';
import 'media_library.dart';

class MediaReportScreen extends ConsumerStatefulWidget {
  const MediaReportScreen({super.key});
  @override
  ConsumerState<MediaReportScreen> createState() => _MediaReportScreenState();
}

class _MediaReportScreenState extends ConsumerState<MediaReportScreen> {
  String _kind = 'music';
  int _days = 7;
  late Future<Map<String, DeviceMedia>> _metadata = _load();
  late final _rows = ref
      .read(databaseProvider)
      .select(ref.read(databaseProvider).mediaDays)
      .watch();

  Future<Map<String, DeviceMedia>> _load() async {
    await MediaHistory(ref.read(databaseProvider)).flush();
    final library = ref.read(mediaLibraryProvider);
    final items = <String, DeviceMedia>{};
    for (final kind in [MediaKind.music, MediaKind.videos]) {
      for (final m in await library.query(kind)) {
        items[m.id] = m;
      }
    }
    return items;
  }

  Future<void> _clear() async {
    if (!await confirmDestructive(
      context,
      title: 'Clear media history?',
      message: 'Remove all listening and watching totals from this device?',
    )) {
      return;
    }
    if (!mounted) return;
    try {
      await MediaHistory(ref.read(databaseProvider)).clear();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Unable to clear media history. Try again.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Media report'),
      actions: [
        IconButton(
          tooltip: 'Clear media history',
          onPressed: _clear,
          icon: const Icon(Icons.delete_outline),
        ),
      ],
    ),
    body: FutureBuilder<Map<String, DeviceMedia>>(
      future: _metadata,
      builder: (_, metadata) {
        if (metadata.hasError) {
          return ErrorState(
            error: 'Unable to read device media.',
            onRetry: () => setState(() => _metadata = _load()),
          );
        }
        if (!metadata.hasData) return const SkeletonList();
        return StreamBuilder<List<MediaDay>>(
          stream: _rows,
          builder: (_, snapshot) {
            if (snapshot.hasError) {
              return ErrorState(
                error: 'Unable to read media history.',
                onRetry: () => setState(() => _metadata = _load()),
              );
            }
            if (!snapshot.hasData) return const SkeletonList();
            final rows = snapshot.data!.where((r) => r.kind == _kind).toList();
            return Column(
              children: [
                Padding(
                  padding: Spacing.page,
                  child: SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(
                        value: 'music',
                        label: Text('Local'),
                        icon: Icon(Icons.music_note),
                      ),
                      ButtonSegment(
                        value: 'video',
                        label: Text('Video'),
                        icon: Icon(Icons.videocam_outlined),
                      ),
                      ButtonSegment(value: 'radio', label: Text('Radio')),
                    ],
                    selected: {_kind},
                    onSelectionChanged: (s) => setState(() => _kind = s.first),
                  ),
                ),
                Expanded(
                  child: rows.isEmpty
                      ? EmptyState(
                          icon: Icons.bar_chart,
                          title: _kind == 'music'
                              ? 'Play some music to see your report'
                              : _kind == 'video'
                              ? 'Play a video to see your report'
                              : 'Stream some $_kind to see your report',
                          message: 'Listening and watching totals stay on this device.',
                        )
                      : _report(rows, metadata.data!),
                ),
              ],
            );
          },
        );
      },
    ),
  );

  String _minutes(int milliseconds) =>
      '${(milliseconds / 60000).toStringAsFixed(1)} min';

  Widget _report(List<MediaDay> rows, Map<String, DeviceMedia> metadata) {
    final today = AppTime.today();
    final todayKey = AppTime.isoDate(today);
    final week = DateTime(
      today.year,
      today.month,
      today.day - today.weekday + 1,
    );
    final month = DateTime(today.year, today.month);
    final dates = List.generate(
      _days,
      (i) => DateTime(today.year, today.month, today.day - _days + i + 1),
    );
    final daily = mediaDaily(rows);
    final accent = AppModule.life.accent(Theme.of(context).brightness);
    Widget top(
      String title,
      String Function(String) key,
      String Function(String) label,
    ) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Text(title, style: Theme.of(context).textTheme.titleMedium),
        ),
        for (final e in mediaTop(rows, key))
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(label(e.key)),
            trailing: Text(_minutes(e.value)),
          ),
      ],
    );
    return ListView(
      padding: Spacing.page,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            for (final period in [
              ('Today', todayKey),
              ('This week', AppTime.isoDate(week)),
              ('This month', AppTime.isoDate(month)),
              ('All time', ''),
            ])
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    children: [
                      Text(period.$1),
                      Text(
                        _minutes(
                          mediaTotal(rows, since: period.$2, until: todayKey),
                        ),
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Text(
            '${mediaStreak(daily.keys, today)} day streak',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final n in [7, 30])
              ChoiceChip(
                label: Text('Last $n days'),
                selected: _days == n,
                onSelected: (_) => setState(() => _days = n),
              ),
          ],
        ),
        const SizedBox(height: 16),
        SizedBox(
          height: 220,
          child: BarChart(
            BarChartData(
              alignment: BarChartAlignment.spaceAround,
              minY: 0,
              borderData: FlBorderData(show: false),
              gridData: const FlGridData(drawVerticalLine: false),
              titlesData: FlTitlesData(
                topTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                rightTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                leftTitles: const AxisTitles(
                  axisNameWidget: Text('Minutes'),
                  sideTitles: SideTitles(showTitles: true, reservedSize: 38),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    interval: _days == 7 ? 1 : 7,
                    getTitlesWidget: (v, _) {
                      final i = v.toInt();
                      return Text(
                        i >= 0 && i < dates.length
                            ? '${dates[i].day}/${dates[i].month}'
                            : '',
                        style: Theme.of(context).textTheme.labelSmall,
                      );
                    },
                  ),
                ),
              ),
              barGroups: [
                for (var i = 0; i < dates.length; i++)
                  BarChartGroupData(
                    x: i,
                    barRods: [
                      BarChartRodData(
                        toY: (daily[AppTime.isoDate(dates[i])] ?? 0) / 60000,
                        color: accent,
                        width: _days == 7 ? 18 : 6,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
        top(
          _kind == 'music'
              ? 'Top songs'
              : _kind == 'video'
              ? 'Top videos'
              : 'Top stations',
          (id) => id,
          (id) =>
              metadata[id]?.title ??
              (_kind == 'radio' ? 'Radio station' : 'Removed file'),
        ),
        if (_kind == 'music') ...[
          top(
            'Top artists',
            (id) => metadata[id]?.artist ?? 'Removed file',
            (s) => s.isEmpty ? 'Unknown artist' : s,
          ),
          top(
            'Top albums',
            (id) => metadata[id]?.albumId ?? 'removed',
            (id) =>
                metadata.values
                    .where((m) => m.kind == MediaKind.music && m.albumId == id)
                    .firstOrNull
                    ?.album ??
                'Removed file',
          ),
        ],
      ],
    );
  }
}
