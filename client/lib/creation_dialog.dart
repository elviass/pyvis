import 'package:material_ui/material_ui.dart';
import 'pyvis_theme.dart';

class CreationDialog extends StatefulWidget {
  final bool project;
  const CreationDialog({super.key, this.project = false});
  @override
  State<CreationDialog> createState() => _CreationDialogState();
}

class _CreationDialogState extends State<CreationDialog> {
  final form = GlobalKey<FormState>();
  String name = '';
  void submit() {
    if (form.currentState!.validate()) Navigator.pop(context, name.trim());
  }

  @override
  Widget build(BuildContext context) {
    final project = widget.project;
    final label = project ? '项目名称' : '文件名';
    return AlertDialog(
        scrollable: true,
        backgroundColor: PyvisColors.canvas,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        title: Row(children: [
          Icon(project ? Icons.create_new_folder_outlined : Icons.note_add_outlined,
              size: 21, color: const Color(0xffbdb3ff)),
          const SizedBox(width: 10),
          Expanded(
              child: Text(project ? '新建项目' : '新建 Python 文件',
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600))),
        ]),
        content: SizedBox(
            width: 380,
            child: Form(
                key: form,
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(project ? '选择保存位置后，会创建项目文件夹和 main.py。' : '只需输入文件名，系统会自动补上 .py。',
                          style: const TextStyle(fontSize: 13, height: 1.5, color: PyvisColors.muted)),
                      const SizedBox(height: 20),
                      TextFormField(
                          autofocus: true,
                          autovalidateMode: AutovalidateMode.onUserInteraction,
                          decoration: InputDecoration(
                              labelText: label, hintText: project ? '我的第一个项目' : 'practice', errorMaxLines: 3),
                          onChanged: (value) => name = value,
                          onFieldSubmitted: (_) => submit(),
                          validator: (value) {
                            final text = value?.trim() ?? '';
                            if (text.isEmpty || (!project && text == '.py')) return '请输入$label';
                            if (text == '.' ||
                                text == '..' ||
                                text.endsWith('.') ||
                                RegExp(r'[<>:"/\\|?*\x00-\x1f]').hasMatch(text)) {
                              return '请使用有效的$label，不能包含路径或以句点结尾';
                            }
                            return null;
                          }),
                    ]))),
        actions: [
          TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(80, 44)),
              onPressed: () => Navigator.pop(context),
              child: const Text('取消')),
          FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(80, 44)),
              onPressed: submit,
              child: Text(project ? '选择保存位置' : '创建'))
        ]);
  }
}
