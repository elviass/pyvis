import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'ide_chrome.dart';
import 'pyvis_theme.dart';

class WelcomeProjects extends StatefulWidget {
  final List<String> projects;
  final VoidCallback pick, create;
  final ValueChanged<String> open;
  const WelcomeProjects(
      {super.key, required this.projects, required this.pick, required this.create, required this.open});
  @override
  State<WelcomeProjects> createState() => _WelcomeProjectsState();
}

class _WelcomeProjectsState extends State<WelcomeProjects> {
  final search = TextEditingController();

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = search.text.trim().toLowerCase();
    final paths = widget.projects.where((path) => path.toLowerCase().contains(query));
    return Material(
        color: PyvisColors.background,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          const Text('项目和文件', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          const SizedBox(height: 18),
          for (final item in [('folder', '打开项目…', widget.pick), ('add', '新建脚本…', widget.create)])
            Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Material(
                    color: PyvisColors.surface,
                    borderRadius: BorderRadius.circular(7),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                        onTap: item.$3,
                        child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                            child: Row(children: [
                              ideIcon(item.$1, size: 18),
                              const SizedBox(width: 10),
                              Text(item.$2)
                            ]))))),
          const SizedBox(height: 20),
          const Text('最近项目', style: TextStyle(fontWeight: FontWeight.w600, color: PyvisColors.muted)),
          const SizedBox(height: 10),
          TextField(
              controller: search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                  hintText: '搜索项目',
                  prefixIcon: const Icon(Icons.search, size: 17),
                  prefixIconConstraints: const BoxConstraints(minWidth: 34),
                  suffixIcon: search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: '清空搜索',
                          icon: const Icon(Icons.close, size: 16),
                          onPressed: () => setState(search.clear)))),
          const SizedBox(height: 8),
          if (paths.isEmpty)
            Padding(
                padding: const EdgeInsets.symmetric(vertical: 30),
                child: Column(children: [
                  Icon(query.isEmpty ? Icons.folder_open_rounded : Icons.search_off,
                      color: PyvisColors.muted, size: 28),
                  const SizedBox(height: 10),
                  Text(query.isEmpty ? '最近打开的项目会显示在这里' : '没有匹配的项目',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 12, color: PyvisColors.muted))
                ])),
          for (final path in paths)
            ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                minLeadingWidth: 20,
                horizontalTitleGap: 10,
                leading: ideIcon('folder', size: 19),
                title: Text(p.basename(path), maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Tooltip(
                    message: path,
                    child: Text(path,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: PyvisColors.muted, fontSize: 11))),
                onTap: () => widget.open(path)),
        ]));
  }
}

class WelcomeLaunch extends StatelessWidget {
  final VoidCallback createProject, create, open, example, learn, settings, keymap, about;
  const WelcomeLaunch(
      {super.key,
      required this.createProject,
      required this.create,
      required this.open,
      required this.example,
      required this.learn,
      required this.settings,
      required this.keymap,
      required this.about});

  @override
  Widget build(BuildContext context) => Material(
      color: PyvisColors.background,
      child: LayoutBuilder(builder: (context, box) {
        final small = box.maxWidth < 480 || box.maxHeight < 500;
        final actions = [
          (Icons.create_new_folder_outlined, '新建项目', createProject, const Color(0xffb7a3ff)),
          (Icons.note_add_outlined, '新建脚本', create, const Color(0xff7ec9fc)),
          (Icons.folder_open_rounded, '打开文件', open, const Color(0xffffc878)),
          (Icons.chat_bubble_outline_rounded, '学习提问', learn, const Color(0xff7cdac2)),
        ];
        return Center(
            child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(horizontal: small ? 16 : 32, vertical: 20),
                child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 584),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Image.asset('assets/ide/pyvis.png', width: small ? 54 : 66),
                        const SizedBox(width: 12),
                        Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('欢迎使用 Pyvis',
                              style: TextStyle(
                                  color: const Color(0xfff3f3fb),
                                  fontSize: small ? 22 : 27,
                                  fontWeight: FontWeight.w600)),
                          const SizedBox(height: 4),
                          const Text('Python 可视化学习编辑器', style: TextStyle(color: PyvisColors.muted))
                        ]))
                      ]),
                      SizedBox(height: small ? 20 : 28),
                      _ExampleBanner(onTap: example),
                      const SizedBox(height: 16),
                      LayoutBuilder(builder: (context, area) {
                        final two = area.maxWidth >= 288 && MediaQuery.textScalerOf(context).scale(13) <= 16;
                        return Wrap(spacing: 12, runSpacing: 12, children: [
                          for (final (icon, label, action, tint) in actions)
                            SizedBox(
                                width: two ? (area.maxWidth - 12) / 2 : area.maxWidth,
                                child: Material(
                                    color: PyvisColors.surface,
                                    clipBehavior: Clip.antiAlias,
                                    shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                        side: const BorderSide(color: PyvisColors.border)),
                                    child: InkWell(
                                        onTap: action,
                                        child: Padding(
                                            padding: EdgeInsets.symmetric(
                                                horizontal: small ? 12 : 18, vertical: small ? 16 : 21),
                                            child: Row(children: [
                                              Icon(icon, size: 20, color: tint),
                                              SizedBox(width: small ? 8 : 12),
                                              Expanded(
                                                  child: Text(label,
                                                      style: const TextStyle(
                                                          fontSize: 14, fontWeight: FontWeight.w500))),
                                              if (!small)
                                                const Icon(Icons.chevron_right,
                                                    size: 17, color: PyvisColors.muted)
                                            ])))))
                        ]);
                      }),
                      const SizedBox(height: 18),
                      Wrap(spacing: 8, children: [
                        for (final (icon, label, action) in [
                          (
                            Platform.isAndroid ? Icons.touch_app_outlined : Icons.keyboard_outlined,
                            Platform.isAndroid ? '触控操作' : '键盘映射',
                            keymap
                          ),
                          (Icons.info_outline, '关于 Pyvis', about)
                        ])
                          TextButton.icon(
                              onPressed: action,
                              style: TextButton.styleFrom(
                                  foregroundColor: PyvisColors.muted,
                                  padding: const EdgeInsets.symmetric(horizontal: 6)),
                              icon: Icon(icon, size: 16),
                              label: Text(label))
                      ])
                    ]))));
      }));
}

class _ExampleBanner extends StatelessWidget {
  final VoidCallback onTap;
  const _ExampleBanner({required this.onTap});

  @override
  Widget build(BuildContext context) => Material(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Color(0xff514568))),
      child: Ink(
          decoration: const BoxDecoration(
              gradient:
                  LinearGradient(colors: [Color(0xff352b50), Color(0xff242238)], end: Alignment.bottomRight)),
          child: InkWell(
              onTap: onTap,
              child: LayoutBuilder(builder: (context, box) {
                final stacked = box.maxWidth < 390;
                final compact = box.maxWidth < 500;
                final preview = ExcludeSemantics(
                    child: FittedBox(
                        fit: BoxFit.contain,
                        child: SizedBox(
                            width: 286, height: 126, child: CustomPaint(painter: const _ExampleGraph()))));
                final title = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('逐行运算.py',
                          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: Colors.white)),
                      const SizedBox(height: 6),
                      const Text('跟随代码，观察变量如何变化', style: TextStyle(color: Color(0xffc9c1e0), fontSize: 12)),
                      if (stacked)
                        Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10), child: Center(child: preview))
                      else
                        SizedBox(height: compact ? 14 : 22),
                      Container(
                          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 9),
                          decoration: BoxDecoration(
                              color: const Color(0xffc6b4ff), borderRadius: BorderRadius.circular(7)),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            const Flexible(
                                child: Text('打开示例',
                                    style: TextStyle(color: Color(0xff211839), fontWeight: FontWeight.w600))),
                            const SizedBox(width: 10),
                            const Icon(Icons.arrow_forward_rounded, size: 16, color: Color(0xff211839))
                          ]))
                    ]);
                return Padding(
                    padding: EdgeInsets.all(compact ? 18 : 26),
                    child: stacked
                        ? title
                        : Row(children: [
                            Expanded(flex: 4, child: title),
                            const SizedBox(width: 8),
                            Expanded(flex: 5, child: preview)
                          ]));
              }))));
}

/// Values from the first three lines of the bundled 逐行运算.py example.
class _ExampleGraph extends CustomPainter {
  const _ExampleGraph();
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint();
    pen.color = const Color(0x359d91c8);
    for (double x = 3; x < size.width; x += 12) {
      for (double y = 3; y < size.height; y += 12) {
        canvas.drawCircle(Offset(x, y), 1, pen);
      }
    }
    const purple = Color(0xffb9a0ff), blue = Color(0xff80ccff), green = Color(0xff78e2c6);
    void wire(Path path, Color color) => canvas.drawPath(
        path,
        pen
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = color);
    void node(double x, double y, double w, String text, Color color) {
      final box = RRect.fromRectAndRadius(Rect.fromLTWH(x, y - 18, w, 36), const Radius.circular(9));
      canvas.drawRRect(
          box,
          pen
            ..style = PaintingStyle.fill
            ..color = const Color(0xff211e32));
      canvas.drawRRect(
          box,
          pen
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.3
            ..color = color.withValues(alpha: .7));
      final label = TextPainter(
          text: TextSpan(
              text: text,
              style: TextStyle(fontFamily: 'JetBrains Mono', fontSize: text == '×' ? 21 : 12, color: color)),
          textDirection: TextDirection.ltr)
        ..layout();
      label.paint(canvas, Offset(x + (w - label.width) / 2, y - label.height / 2));
      label.dispose();
    }

    for (final (y, text, tint) in [(29.0, 'price = 20', blue), (97.0, 'count = 3', purple)]) {
      wire(
          Path()
            ..moveTo(95, y)
            ..cubicTo(116, y, 109, 63, 129, 63),
          tint);
      node(1, y, 94, text, tint);
      canvas.drawCircle(
          Offset(95, y),
          3,
          pen
            ..style = PaintingStyle.fill
            ..color = tint);
    }
    wire(
        Path()
          ..moveTo(165, 63)
          ..lineTo(192, 63),
        green);
    node(129, 63, 36, '×', purple);
    node(192, 63, 93, 'total = 60', green);
    canvas.drawCircle(
        const Offset(192, 63),
        3,
        pen
          ..style = PaintingStyle.fill
          ..color = green);
  }

  @override
  bool shouldRepaint(_ExampleGraph oldDelegate) => false;
}
