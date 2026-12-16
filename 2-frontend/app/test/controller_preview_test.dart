import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yinglong/services/engine_input_service.dart';
import 'package:yinglong/widgets/controller_preview.dart';

void main() {
  testWidgets('controller preview paints every controller family', (
    tester,
  ) async {
    final state = InputState(
      buttons: List<bool>.filled(22, true),
      sticks: const [
        StickState(x: 0.8, y: -0.6),
        StickState(x: -0.4, y: 0.7),
      ],
    );
    for (final type in <int>[0, 1, 2, 3, 4, 5]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 520,
                height: 260,
                child: ControllerPreview(controllerType: type, state: state),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(ControllerPreview), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });
}
