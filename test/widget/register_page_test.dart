import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:flutter_application_1/auth/register.dart';
import 'package:flutter_application_1/providers/theme_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Widget makeTestableWidget(Widget child) {
    return ChangeNotifierProvider<ThemeProvider>(
      create: (_) => ThemeProvider(),
      child: MaterialApp(
        routes: {
          '/login': (_) => const Scaffold(body: Text('Login Page')),
        },
        home: child,
      ),
    );
  }

  group('RegisterPage Widget Test', () {
    testWidgets('Register page tampil tanpa error',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        makeTestableWidget(const RegisterPage()),
      );

      await tester.pumpAndSettle();

      expect(find.text('Buat Akun Baru'), findsOneWidget);
      expect(find.text('Daftar Sekarang'), findsOneWidget);
    });

    testWidgets('Semua field utama tersedia',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        makeTestableWidget(const RegisterPage()),
      );
      await tester.pumpAndSettle();

      expect(find.text('Nama Lengkap'), findsOneWidget);
      expect(find.text('Email'), findsOneWidget);
      expect(find.text('Password'), findsOneWidget);
      expect(find.text('Konfirmasi Password'), findsOneWidget);
      expect(find.text('Jenis Kelamin *'), findsOneWidget);
    });

    testWidgets('Validasi muncul jika submit form kosong',
    (WidgetTester tester) async {
  await tester.pumpWidget(
    makeTestableWidget(const RegisterPage()),
  );
  await tester.pumpAndSettle();

  final daftarButton = find.text('Daftar Sekarang');

  // SCROLL sampai tombol terlihat
  await tester.ensureVisible(daftarButton);
  await tester.pumpAndSettle();

  // Tap tombol
  await tester.tap(daftarButton);
  await tester.pumpAndSettle();

  // VALIDASI FORM
  expect(find.text('Nama lengkap wajib diisi'), findsOneWidget);
  expect(find.text('Email wajib diisi'), findsOneWidget);
  expect(find.text('Password wajib diisi'), findsOneWidget);
  expect(find.text('Konfirmasi password wajib diisi'), findsOneWidget);
});


    testWidgets('Jenis kelamin bisa dipilih',
    (WidgetTester tester) async {
  await tester.pumpWidget(
    makeTestableWidget(const RegisterPage()),
  );
  await tester.pumpAndSettle();

  final laki = find.text('Laki-laki');
  final perempuan = find.text('Perempuan');

  await tester.ensureVisible(laki);
  await tester.tap(laki);
  await tester.pump();

  await tester.ensureVisible(perempuan);
  await tester.tap(perempuan);
  await tester.pump();

  expect(find.text('Jenis Kelamin *'), findsOneWidget);
});

    testWidgets('Link "Masuk" tersedia',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        makeTestableWidget(const RegisterPage()),
      );
      await tester.pumpAndSettle();

      expect(find.text('Masuk'), findsOneWidget);
    });
  });
}
