import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/auth/login.dart';

import '../helpers/test_app.dart';

void main() {
 testWidgets('LoginPage menampilkan field email dan password', (tester) async {
  await tester.pumpWidget(
    pumpWithProviders(const LoginPage()),
  );

  await tester.pumpAndSettle();

  expect(find.text('Selamat Datang'), findsOneWidget);
  expect(find.byType(TextFormField), findsNWidgets(2));
  expect(find.text('Masuk'), findsOneWidget);
});


  testWidgets('Validasi muncul jika email dan password kosong',
      (WidgetTester tester) async {

    await tester.pumpWidget(
      const MaterialApp(
        home: LoginPage(),
      ),
    );

    // Tekan tombol Masuk tanpa isi form
    await tester.tap(find.text('Masuk'));
    await tester.pump();

    // Validasi error
    expect(find.text('Email wajib diisi'), findsOneWidget);
    expect(find.text('Password wajib diisi'), findsOneWidget);
  });
}