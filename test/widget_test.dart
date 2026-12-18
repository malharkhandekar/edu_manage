import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edu_manage/screens/auth/login_screen.dart';

void main() {
  testWidgets('Owner, Teacher and Student login options', (tester) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;

    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(home: LoginScreen()),
    );

    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Email'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Teacher'));
    await tester.pump();
    expect(find.text('Teacher ID'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Student'));
    await tester.pump();
    expect(find.text('Student ID'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
