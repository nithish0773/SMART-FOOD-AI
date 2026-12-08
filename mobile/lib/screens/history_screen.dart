import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../models/customer_models.dart';
import '../services/customer_service.dart';
import '../widgets/common_widgets.dart';

class HistoryScreen extends StatefulWidget {
  final AppState appState;

  const HistoryScreen({super.key, required this.appState});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  late final CustomerService _service;
  bool _loading = true;
  String? _error;
  List<ScanHistoryItem> _items = const [];

  @override
  void initState() {
    super.initState();
    _service = CustomerService(widget.appState.api);
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _items = await _service.getHistory();
    } on ApiException catch (e) {
      _error = e.message;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openDetail(ScanHistoryItem item) async {
    try {
      final detail = await _service.getHistoryDetail(item.scanId);
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => _HistoryDetailPage(detail: detail)),
      );
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  String _formatDate(String iso) {
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return iso;
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(onPressed: _load, child: const Text('Retry')),
            ],
          ),
        ),
      );
    }
    if (_items.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          children: const [
            SizedBox(height: 80),
            EmptyStateView(
              icon: Icons.history,
              title: 'No Scan History Yet',
              subtitle: 'Scan a food label or barcode to see your personalized recommendation history here.',
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: _items.length,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          final item = _items[index];
          return SmartFoodCard(
            child: InkWell(
              onTap: () => _openDetail(item),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          item.productName ?? 'Analyzed Product',
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                        ),
                      ),
                      const Icon(Icons.chevron_right),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(_formatDate(item.createdAt), style: Theme.of(context).textTheme.bodySmall),
                  if (item.verdict != null) ...[
                    const SizedBox(height: 8),
                    VerdictBadge(verdict: item.verdict!),
                  ],
                  if (item.explanation != null && item.explanation!.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(item.explanation!, maxLines: 2, overflow: TextOverflow.ellipsis),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _HistoryDetailPage extends StatelessWidget {
  final ScanHistoryDetail detail;

  const _HistoryDetailPage({required this.detail});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(detail.productName ?? 'Scan Detail')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SmartFoodCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  detail.productName ?? 'Analyzed Product',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                if (detail.verdict != null) VerdictBadge(verdict: detail.verdict!),
                if (detail.explanation != null && detail.explanation!.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(detail.explanation!),
                ],
                if (detail.mainReasons.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  const Text('Key Concerns:', style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  ...detail.mainReasons.map((r) => Text('• $r')),
                ],
                if (detail.missingInformation.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  const Text('Missing Information:', style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  ...detail.missingInformation.map((m) => Text('• $m')),
                ],
                if (detail.suggestedNextAction != null && detail.suggestedNextAction!.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text('Next Action: ${detail.suggestedNextAction!}', style: const TextStyle(fontWeight: FontWeight.w600)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
