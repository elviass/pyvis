import 'pyvis_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:re_editor/re_editor.dart';

class EditorFindPanel extends StatelessWidget implements PreferredSizeWidget {
  final CodeFindController controller;
  const EditorFindPanel({super.key, required this.controller});
  @override
  Size get preferredSize => Size.fromHeight(controller.value == null
      ? 0
      : controller.value!.replaceMode
          ? 76
          : 38);
  @override
  Widget build(BuildContext context) {
    final state = controller.value;
    if (state == null) return const SizedBox.shrink();
    Widget button(String label, IconData icon, VoidCallback action, {bool? selected}) =>
        IconButton(tooltip: label, isSelected: selected, onPressed: action, icon: Icon(icon, size: 16));
    Widget field(String hint, TextEditingController input, FocusNode focus,
            {ValueChanged<String>? onSubmitted}) =>
        Expanded(
            child: TextField(
                controller: input,
                focusNode: focus,
                style: const TextStyle(fontSize: 13),
                decoration: InputDecoration(isDense: true, hintText: hint, border: InputBorder.none),
                onSubmitted: onSubmitted));

    return Material(
        color: PyvisColors.surface,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
              height: 38,
              child: Row(children: [
                button(
                    '展开替换', state.replaceMode ? Icons.expand_less : Icons.expand_more, controller.toggleMode),
                field('查找', controller.findInputController, controller.findInputFocusNode,
                    onSubmitted: (_) => controller.nextMatch()),
                Text(state.option.regExp == null ? '正则无效' : '${state.result?.matches.length ?? 0} 处',
                    style: const TextStyle(fontSize: 11)),
                button('区分大小写', Icons.text_fields, controller.toggleCaseSensitive,
                    selected: state.option.caseSensitive),
                button('正则表达式', Icons.code, controller.toggleRegex, selected: state.option.regex),
                button('上一个匹配', Icons.keyboard_arrow_up, controller.previousMatch),
                button('下一个匹配', Icons.keyboard_arrow_down, controller.nextMatch),
                button('关闭查找', Icons.close, controller.close),
              ])),
          if (state.replaceMode)
            SizedBox(
                height: 38,
                child: Row(children: [
                  const SizedBox(width: 48),
                  field('替换为', controller.replaceInputController, controller.replaceInputFocusNode),
                  TextButton(onPressed: controller.replaceMatch, child: const Text('替换')),
                  TextButton(onPressed: controller.replaceAllMatches, child: const Text('全部替换'))
                ])),
        ]));
  }
}
