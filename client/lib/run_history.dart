import 'log_time_zone.dart';
import 'python_hint.dart';
import 'package:material_ui/material_ui.dart';
import 'pyvis_theme.dart';
import 'session_log.dart';

class RunHistory extends StatefulWidget {
  final SessionLog log;
  final LogTimeZone zone;
  const RunHistory({super.key, required this.log, this.zone = LogTimeZone.system});
  @override
  State<RunHistory> createState() => _RunHistoryState();
}

class _RunHistoryState extends State<RunHistory> {
  bool failuresOnly = false;
  int limit = 10;
  static const muted = TextStyle(fontSize: 12, color: PyvisColors.muted, height: 1.5);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: widget.log,
      builder: (_, child) {
        final log = widget.log;
        final runs = log.runs;
        final failed = runs.where((run) => run.failed).toList();
        final visible = failuresOnly ? failed : runs;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (!log.diskAvailable)
            const Text('本地日志暂时无法写入。退出前可以导出本次记录。', style: TextStyle(color: Color(0xffefc58e))),
          if (log.dropped > 0) Text('已达到容量上限，较早的 ${log.dropped} 条日志已移除。', style: muted),
          Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('本次打开后 · ${runs.length} 次运行',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                TextButton.icon(
                    onPressed: () => setState(() {
                          failuresOnly = !failuresOnly;
                          limit = 10;
                        }),
                    icon: Icon(failuresOnly ? Icons.list : Icons.filter_list, size: 16),
                    label: Text(failuresOnly ? '显示全部' : '只看异常 (${failed.length})')),
              ]),
          if (log.runId != null) ...[
            Text('第 ${log.runId} 次运行尚未结束', style: muted),
            Text('开始时间  ${widget.zone.format(log.runStart)}', style: muted),
          ],
          DecoratedBox(
              decoration: BoxDecoration(
                  color: PyvisColors.canvas,
                  border: Border.all(color: PyvisColors.border),
                  borderRadius: BorderRadius.circular(8)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (visible.isEmpty)
                  Padding(
                      padding: const EdgeInsets.all(18),
                      child:
                          Text(failuresOnly ? '本次会话没有异常记录。' : '运行一次 Python 文件后，这里会显示结果和耗时。', style: muted)),
                for (final (index, run) in visible.take(limit).indexed) ...[
                  if (index > 0) const Divider(height: 1, color: PyvisColors.border),
                  _row(run),
                ],
                if (visible.length > limit)
                  TextButton(onPressed: () => setState(() => limit += 10), child: const Text('显示更早的记录'))
              ])),
        ]);
      });

  Widget _row(RunReport run) {
    final hint = switch (run.entry['result']) {
      'preflight_rejected' => '打开“问题”面板，从第一个错误开始修改。',
      'missing_entry' => '先打开要运行的 Python 文件，再将它设为运行入口。',
      'python_exception' => pythonHint(run.entry['error_type']),
      'timeout' => '检查循环能否结束，或先用更少的数据试运行。',
      _ => null,
    };
    final color = run.failed
        ? const Color(0xfff1ac9e)
        : run.completed
            ? const Color(0xff83dfbb)
            : PyvisColors.muted;
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(
              run.failed
                  ? Icons.error_outline
                  : run.completed
                      ? Icons.check_circle_outline
                      : Icons.stop_circle_outlined,
              size: 18,
              color: color),
          const SizedBox(width: 10),
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(spacing: 10, alignment: WrapAlignment.spaceBetween, children: [
              Text(run.result, style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 13)),
              Text('运行耗时  ${run.duration}', style: muted)
            ]),
            Text('#${run.entry['run_id']}  ${run.mode}${run.detail.isEmpty ? '' : ' · ${run.detail}'}',
                style: muted),
            const SizedBox(height: 4),
            Text('开始时间  ${widget.zone.format(run.start)}', style: muted),
            Text('结束时间  ${widget.zone.format(run.end)}', style: muted),
            if (hint != null)
              Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(hint, style: const TextStyle(fontSize: 13, height: 1.5)))
          ]))
        ]));
  }
}
