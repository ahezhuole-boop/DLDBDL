import 'dart:io';

import 'package:dio/dio.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/features/account/account_notifier.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

/// DLDBDL in-app announcement + update check.
///
/// On home-page load this fetches GET /api/announcement from the account
/// backend: the card under the brand card shows the announcement, and if
/// the backend reports a newer app version a dismissible dialog offers the
/// download. Any failure is silent: no announcement card, no dialog, and
/// connecting is never blocked.
class AnnouncementCard extends ConsumerStatefulWidget {
  const AnnouncementCard({super.key});

  @override
  ConsumerState<AnnouncementCard> createState() => _AnnouncementCardState();
}

class _AnnouncementCardState extends ConsumerState<AnnouncementCard> {
  String? _title;
  String? _content;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    Map<String, dynamic> data;
    try {
      final response = await Dio(
        BaseOptions(
          baseUrl: AccountBackend.httpsBase,
          connectTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 15),
          validateStatus: (_) => true,
        ),
      ).get<dynamic>('/api/announcement');
      if (response.statusCode == null || response.statusCode! >= 300 || response.data is! Map) return;
      data = Map<String, dynamic>.from(response.data as Map);
    } catch (_) {
      return; // Offline or backend down: show nothing, block nothing.
    }
    if (!mounted) return;
    final title = data['title'];
    final content = data['content'];
    if (content is String && content.trim().isNotEmpty) {
      setState(() {
        _title = title is String && title.trim().isNotEmpty ? title.trim() : '公告';
        _content = content.trim();
      });
    }
    await _maybePromptUpdate(data);
  }

  Future<void> _maybePromptUpdate(Map<String, dynamic> data) async {
    final latest = data['latest_version'];
    if (latest is! String || latest.trim().isEmpty) return;
    final String current;
    try {
      current = (await PackageInfo.fromPlatform()).version;
    } catch (_) {
      return;
    }
    if (!_isNewer(latest.trim(), current)) return;

    // "稍后再说" snoozes this version for a day; a newer version prompts again.
    final prefs = ref.read(sharedPreferencesProvider).requireValue;
    final snoozedVersion = prefs.getString('dldbdl_update_snooze_version');
    final snoozedAt = prefs.getInt('dldbdl_update_snooze_at') ?? 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (snoozedVersion == latest.trim() && now - snoozedAt < const Duration(days: 1).inMilliseconds) return;
    if (!mounted) return;

    final download = Platform.isWindows ? data['download_windows'] : data['download_android'];
    final notes = data['update_notes'];
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('有新版本 v${latest.trim()}'),
        content: Text(
          '当前版本 v$current。${notes is String && notes.trim().isNotEmpty ? '\n${notes.trim()}' : ''}\n不更新也能继续用。',
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await prefs.setString('dldbdl_update_snooze_version', latest.trim());
              await prefs.setInt('dldbdl_update_snooze_at', now);
              if (dialogContext.mounted) Navigator.of(dialogContext).pop();
            },
            child: const Text('稍后再说'),
          ),
          FilledButton(
            onPressed: () async {
              if (download is String && download.isNotEmpty) {
                await launchUrl(Uri.parse(download), mode: LaunchMode.externalApplication);
              }
              if (dialogContext.mounted) Navigator.of(dialogContext).pop();
            },
            child: const Text('去下载'),
          ),
        ],
      ),
    );
  }

  /// Compares dotted numeric versions ("6.1.3" vs "6.1.2").
  bool _isNewer(String latest, String current) {
    List<int> parts(String v) =>
        v.split('.').map((p) => int.tryParse(p.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0).toList();
    final a = parts(latest);
    final b = parts(current);
    for (var i = 0; i < a.length || i < b.length; i++) {
      final x = i < a.length ? a[i] : 0;
      final y = i < b.length ? b[i] : 0;
      if (x != y) return x > y;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    if (_content == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.campaign_rounded, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Text(_title ?? '公告', style: theme.textTheme.titleMedium),
              ],
            ),
            const SizedBox(height: 8),
            Text(_content!, style: theme.textTheme.bodyMedium),
          ],
        ),
      ),
    );
  }
}
