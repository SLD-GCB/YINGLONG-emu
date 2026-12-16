import 'package:flutter_test/flutter_test.dart';

import 'package:jiaolong/main.dart';

void main() {
  testWidgets('app 启动后显示中文导航与空游戏库', (tester) async {
    await tester.pumpWidget(const JiaolongApp());

    expect(find.text('游戏库'), findsOneWidget);
    expect(find.text('输入'), findsOneWidget);
    expect(find.text('游戏库为空'), findsOneWidget);
  });
}
