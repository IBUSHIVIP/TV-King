import 'package:material_ui/material_ui.dart';

import '../core/network_check.dart';
import '../core/network_diagnostics.dart';
import 'theme.dart';

/// 打开「网络诊断」对话框：检测直连出口 / 系统代理出口 / 站点直连 / 站点经系统代理。
Future<void> showNetworkDiagnosticsDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (_) => const _NetworkDiagnosticsDialog(),
  );
}

class _NetworkDiagnosticsDialog extends StatefulWidget {
  const _NetworkDiagnosticsDialog();

  @override
  State<_NetworkDiagnosticsDialog> createState() =>
      _NetworkDiagnosticsDialogState();
}

class _NetworkDiagnosticsDialogState extends State<_NetworkDiagnosticsDialog> {
  NetworkReport? _report;
  bool _running = false;
  String? _error;
  DateTime? _finishedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  Future<void> _run() async {
    if (_running) return;
    setState(() {
      _running = true;
      _error = null;
    });
    try {
      final report = await NetworkDiagnostics.run();
      if (!mounted) return;
      setState(() {
        _report = report;
        _running = false;
        _finishedAt = DateTime.now();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _running = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final compact = isCompactWidth(context);
    final horizontal = compact ? 16.0 : 24.0;
    final maxHeight = MediaQuery.sizeOf(context).height * (compact ? 0.76 : 0.74);
    final report = _report;

    return AlertDialog(
      insetPadding: EdgeInsets.symmetric(
        horizontal: compact ? 12 : 40,
        vertical: 24,
      ),
      titlePadding: EdgeInsets.fromLTRB(horizontal, 18, horizontal, 6),
      contentPadding: EdgeInsets.fromLTRB(horizontal, 4, horizontal, 8),
      actionsPadding: EdgeInsets.fromLTRB(horizontal, 0, horizontal, 12),
      title: Row(
        children: [
          Icon(Icons.travel_explore_rounded, size: 22, color: c.accentInk),
          const SizedBox(width: 8),
          const Expanded(child: Text('网络诊断')),
        ],
      ),
      content: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 480, maxHeight: maxHeight),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '自动识别 Windows 系统代理或运行中的本机代理客户端，同时检测直连出口、代理出口，以及站点在两种线路下的响应，帮助你判断问题出在本地代理还是站点服务器。',
                style: t.bodySmall?.copyWith(
                  color: c.textSecondary,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 12),
              if (report == null && _error == null)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 22,
                  ),
                  decoration: BoxDecoration(
                    color: c.surfaceRaised,
                    borderRadius: BorderRadius.circular(KekysSpace.radiusCard),
                    border: Border.all(color: c.border),
                  ),
                  child: Column(
                    children: [
                      const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.4),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        '正在自动识别代理并检测站点…',
                        style: t.bodySmall?.copyWith(color: c.textSecondary),
                      ),
                    ],
                  ),
                ),
              if (_error != null)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: c.dangerSurface,
                    borderRadius: BorderRadius.circular(KekysSpace.radiusControl),
                    border: Border.all(color: c.dangerBorder),
                  ),
                  child: Text(
                    '诊断失败：$_error',
                    style: t.bodySmall?.copyWith(
                      color: c.dangerText,
                      height: 1.5,
                    ),
                  ),
                ),
              if (report != null) ...[
                _VerdictCard(verdict: evaluateNetworkReport(report)),
                const SizedBox(height: 12),
                _DiagnosticsCard(report: report),
                if (_finishedAt != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    '诊断时间 ${_timeLabel(_finishedAt!)}${_running ? ' · 正在重新检测…' : ''}',
                    style: t.bodySmall?.copyWith(
                      color: c.textTertiary,
                      fontSize: compact ? 12 : 11.5,
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
      actions: [
        FilledButton.icon(
          onPressed: _running ? null : _run,
          icon: _running
              ? const SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.refresh_rounded, size: 18),
          label: Text(_running ? '检测中…' : '重新诊断'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
      ],
    );
  }

  static String _timeLabel(DateTime time) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
  }
}

class _VerdictCard extends StatelessWidget {
  const _VerdictCard({required this.verdict});

  final NetworkVerdict verdict;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final error = verdict.level >= 2;
    final bg = error ? c.dangerSurface : c.surfaceRaised;
    final border = error ? c.dangerBorder : c.border;
    final fgTitle = error ? c.dangerText : c.textPrimary;
    final iconColor = error ? c.dangerText : c.accentInk;
    final icon = switch (verdict.level) {
      0 => Icons.check_circle_rounded,
      1 => Icons.info_rounded,
      _ => Icons.error_outline_rounded,
    };
    return Semantics(
      container: true,
      label: '诊断结论：${verdict.title}。${verdict.detail}',
      excludeSemantics: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(12, 11, 12, 12),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(KekysSpace.radiusCard),
          border: Border.all(color: border),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(icon, size: 20, color: iconColor),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    verdict.title,
                    style: t.titleSmall?.copyWith(
                      color: fgTitle,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    verdict.detail,
                    style: t.bodySmall?.copyWith(
                      color: error ? c.dangerText : c.textSecondary,
                      height: 1.55,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _RowState { ok, fail, neutral }

class _DiagnosticsCard extends StatelessWidget {
  const _DiagnosticsCard({required this.report});

  final NetworkReport report;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final d = report.siteDirect;
    final p = report.siteProxy;
    final directEgress = report.directEgress;
    final proxyEgress = report.proxyEgress;
    final proxyLabel = report.isLocalProxy ? '本机代理' : '系统代理';
    final clientName = report.proxyClientName?.trim() ?? '';
    final proxyValue = report.proxy == null
        ? '未检测到系统代理或本机代理客户端'
        : report.isLocalProxy
        ? '${clientName.isEmpty ? '代理客户端' : clientName} · ${report.proxy}（系统代理未开启）'
        : '${report.proxy}（系统代理已开启）';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(KekysSpace.radiusCard),
        border: Border.all(color: c.border),
      ),
      child: Column(
        children: [
          _DiagRow(
            label: report.proxy == null ? '代理' : proxyLabel,
            value: proxyValue,
            state: report.proxy == null ? _RowState.neutral : _RowState.ok,
          ),
          _DiagRow(
            label: '直连出口 IP',
            value: _egressValue(directEgress),
            state: switch (directEgress.status) {
              EgressStatus.domestic => _RowState.ok,
              EgressStatus.foreign => _RowState.fail,
              EgressStatus.unknown => _RowState.neutral,
            },
          ),
          if (proxyEgress != null)
            _DiagRow(
              label: '代理出口 IP',
              value: _egressValue(proxyEgress),
              state: switch (proxyEgress.status) {
                EgressStatus.domestic => _RowState.ok,
                EgressStatus.foreign => _RowState.fail,
                EgressStatus.unknown => _RowState.neutral,
              },
            ),
          _DiagRow(
            label: '站点 · 直连',
            value: d.summary,
            state: d.ok ? _RowState.ok : _RowState.fail,
          ),
          if (p != null)
            _DiagRow(
              label: '站点 · $proxyLabel',
              value: p.summary,
              state: p.ok ? _RowState.ok : _RowState.fail,
            ),
        ],
      ),
    );
  }

  static String _egressValue(EgressInfo info) {
    if (info.ip.isEmpty) return info.message;
    return '${info.ip} · ${info.location}';
  }
}

class _DiagRow extends StatelessWidget {
  const _DiagRow({
    required this.label,
    required this.value,
    required this.state,
  });

  final String label;
  final String value;
  final _RowState state;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final compact = isCompactWidth(context);
    final icon = switch (state) {
      _RowState.ok => Icons.check_circle_rounded,
      _RowState.fail => Icons.error_outline_rounded,
      _RowState.neutral => Icons.info_outline_rounded,
    };
    final color = switch (state) {
      _RowState.ok => c.accentInk,
      _RowState.fail => c.dangerText,
      _RowState.neutral => c.textTertiary,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Semantics(
        container: true,
        label: '$label：$value',
        excludeSemantics: true,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(icon, size: 16, color: color),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: compact ? 92 : 104,
              child: Text(
                label,
                style: t.bodySmall?.copyWith(
                  color: c.textSecondary,
                  fontWeight: FontWeight.w600,
                  height: 1.45,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                value,
                style: t.bodySmall?.copyWith(
                  color: c.textPrimary,
                  height: 1.45,
                  fontSize: compact ? 13 : 12.5,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}