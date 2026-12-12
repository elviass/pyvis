String? pythonHint(dynamic type) => switch (type) {
      'IndexError' => '访问的位置超出了容器范围。回看出错前的列表长度，并检查索引是否从 0 开始。',
      'NameError' => '当前作用域找不到这个名称。检查拼写、赋值顺序，以及变量是否定义在另一个函数里。',
      'TypeError' => '这次操作接收到的类型不符合要求。查看参与运算的实际值及类型。',
      'ZeroDivisionError' => '除数为 0。回看除数的来源，检查计算或输入。',
      'KeyError' => '字典中没有这个键。查看出错步骤的字典内容和键的类型。',
      'SyntaxError' || 'IndentationError' => 'Python 无法解析这段代码。检查标记位置及上一行的冒号、括号和缩进。',
      'RecursionError' => '函数调用层数过深。检查递归是否能到达结束条件。',
      'RecordingLimit' => '已保留达到上限前的执行记录。缩短循环或分段运行后再观察。',
      'ValueError' => '检查输入的内容是否能转换成所需的类型。',
      'ModuleNotFoundError' => '检查模块名是否拼写正确，以及当前 Python 环境是否安装了这个模块。',
      'FileNotFoundError' => '检查文件名和打开文件时使用的目录。',
      _ => null
    };
