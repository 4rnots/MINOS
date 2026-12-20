import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minos/app/app.dart';

void main() {
  testWidgets('MINOS app launches successfully', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: MinosApp()));

    expect(find.text('MINOS POS'), findsOneWidget);
  });
}
