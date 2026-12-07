import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:valo_companion/app/images.dart';

void main() {
  testWidgets('a full-width SkinImage builds (decode width must be finite)', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: SizedBox(width: 300, child: SkinImage('https://example.invalid/a.png', width: double.infinity, height: 180))),
    ));
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(SkinImage).last).width, 300);
  });

  testWidgets('SkinImage handles empty URL and zero width without throwing', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Column(children: [
          SkinImage('', width: 80, height: 80),
          SkinImage('https://example.invalid/a.png', width: 0, height: 80),
        ]),
      ),
    ));
    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.image_not_supported_outlined), findsOneWidget);
  });
}
