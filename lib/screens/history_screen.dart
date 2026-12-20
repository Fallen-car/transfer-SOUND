import 'package:flutter/material.dart';
import 'package:sound_modem/protocol/transfer.dart';
import 'package:sound_modem/storage/transfer_history.dart';
import 'package:sound_modem/theme/app_theme.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({this.loadEntries, super.key});

  final Future<List<TransferHistoryEntry>> Function()? loadEntries;

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  late Future<List<TransferHistoryEntry>> _entries;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void didUpdateWidget(covariant HistoryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.loadEntries != widget.loadEntries) _reload();
  }

  void _reload() {
    _entries = _loadEntries();
  }

  Future<List<TransferHistoryEntry>> _loadEntries() async {
    final loader = widget.loadEntries;
    if (loader != null) return loader();
    return (await TransferHistoryStore.openLocal()).load();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<TransferHistoryEntry>>(
      future: _entries,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _HistoryError(
            error: snapshot.error!,
            onRetry: () => setState(_reload),
          );
        }
        if (snapshot.connectionState != ConnectionState.done) {
          return const _HistoryLoading();
        }
        final entries = snapshot.data ?? const <TransferHistoryEntry>[];
        if (entries.isEmpty) return const _HistoryEmpty();
        return _HistoryList(entries: entries);
      },
    );
  }
}

class _HistoryEmpty extends StatelessWidget {
  const _HistoryEmpty();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<SoundModemColors>()!;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.receipt_long_outlined, size: 44, color: colors.accent),
              const SizedBox(height: 16),
              Text(
                'No transfers yet',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Completed transfers appear here only after the final checksum is verified. Records stay on this device; message and file contents are not stored.',
                textAlign: TextAlign.center,
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: colors.secondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HistoryLoading extends StatelessWidget {
  const _HistoryLoading();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<SoundModemColors>()!;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var index = 0; index < 3; index++) ...[
                if (index > 0) const SizedBox(height: 14),
                Container(
                  height: 68,
                  decoration: BoxDecoration(
                    color: colors.surface,
                    border: Border.all(color: colors.outline),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: colors.surfaceRaised,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              height: 10,
                              width: 180,
                              color: colors.surfaceRaised,
                            ),
                            const SizedBox(height: 8),
                            Container(
                              height: 8,
                              width: 240,
                              color: colors.surfaceRaised,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _HistoryError extends StatelessWidget {
  const _HistoryError({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<SoundModemColors>()!;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline,
                size: 40,
                color: Theme.of(context).colorScheme.error,
              ),
              const SizedBox(height: 14),
              Text(
                'History could not be loaded',
                style: Theme.of(context).textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Semantics(
                liveRegion: true,
                child: Text(
                  'Local history read failed: $error',
                  textAlign: TextAlign.center,
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: colors.secondary),
                ),
              ),
              const SizedBox(height: 18),
              OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: const Text('RETRY'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HistoryList extends StatelessWidget {
  const _HistoryList({required this.entries});

  final List<TransferHistoryEntry> entries;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<SoundModemColors>()!;
    final localizations = MaterialLocalizations.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
          itemCount: entries.length + 1,
          separatorBuilder: (context, index) => index == 0
              ? const SizedBox(height: 16)
              : const Divider(height: 1),
          itemBuilder: (context, index) {
            if (index == 0) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Transfer history',
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Stored on this device. Message and file contents are not saved.',
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: colors.secondary),
                  ),
                ],
              );
            }
            final entry = entries[index - 1];
            return _HistoryTile(
              key: ValueKey<String>(entry.id),
              entry: entry,
              localizations: localizations,
            );
          },
        ),
      ),
    );
  }
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({
    required this.entry,
    required this.localizations,
    super.key,
  });

  final TransferHistoryEntry entry;
  final MaterialLocalizations localizations;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<SoundModemColors>()!;
    final date = localizations.formatMediumDate(entry.finishedAt.toLocal());
    final time = localizations.formatTimeOfDay(
      TimeOfDay.fromDateTime(entry.finishedAt.toLocal()),
    );
    final title = entry.name.isNotEmpty
        ? entry.name
        : entry.kind == TransferContentKind.text
        ? 'Text message'
        : 'File transfer';
    final status = switch (entry.status) {
      TransferStatus.completed => 'VERIFIED',
      TransferStatus.sentUnconfirmed => 'UNCONFIRMED',
      TransferStatus.cancelled => 'CANCELLED',
    };
    final icon = switch (entry.status) {
      TransferStatus.completed => Icons.check_circle_outline,
      TransferStatus.sentUnconfirmed => Icons.info_outline,
      TransferStatus.cancelled => Icons.cancel_outlined,
    };
    final statusColor = entry.checksumVerified
        ? colors.accent
        : colors.secondary;
    final direction = entry.direction == TransferDirection.sent
        ? 'Sent'
        : 'Received';

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      leading: Icon(
        entry.kind == TransferContentKind.text
            ? Icons.notes
            : Icons.insert_drive_file_outlined,
      ),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 5),
        child: Wrap(
          spacing: 10,
          runSpacing: 4,
          children: [
            Text('$direction · ${_formatBytes(entry.byteLength)}'),
            Text('$date · $time'),
            Text(status, style: TextStyle(color: statusColor)),
          ],
        ),
      ),
      trailing: Semantics(
        label: entry.checksumVerified
            ? 'Checksum verified'
            : 'Checksum not verified',
        child: Icon(icon, color: statusColor),
      ),
    );
  }
}

String _formatBytes(int bytes) =>
    bytes >= 1024 ? '${(bytes / 1024).toStringAsFixed(1)} KB' : '$bytes B';
