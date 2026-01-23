import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flutter_application_1/main.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Alur Register → Login → Masuk MainScreen berhasil',
    (WidgetTester tester) async {
      // =============================
      // Jalankan app asli
      // =============================
      await tester.pumpWidget(const GymApp());
      await tester.pumpAndSettle(const Duration(seconds: 5));

      // =============================
      // HALAMAN LOGIN
      // =============================
      expect(find.text('Selamat Datang'), findsOneWidget);
      expect(find.text('Masuk'), findsOneWidget);

      // Klik "Daftar sekarang"
      await tester.tap(find.text('Daftar sekarang'));
      await tester.pumpAndSettle(const Duration(seconds: 3));

      // =============================
      // HALAMAN REGISTER
      // =============================
      expect(find.text('Buat Akun Baru'), findsOneWidget);

      // Isi Nama
      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextFormField &&
              (widget as TextFormField).decoration?.hintText ==
                  'Masukkan nama lengkap Anda',
        ),
        'User Test',
      );

      // Isi Email
      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextFormField &&
              (widget as TextFormField).decoration?.hintText == 'Masukkan email Anda',
        ),
        'usertest@mail.com',
      );

      // Isi Password
      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextFormField &&
              (widget as TextFormField).decoration?.hintText == 'Masukkan password Anda',
        ),
        'password123',
      );

      // Isi Konfirmasi Password
      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextFormField &&
              (widget as TextFormField).decoration?.hintText ==
                  'Masukkan ulang password Anda',
        ),
        'password123',
      );

      // Pilih jenis kelamin (Laki-laki)
      await tester.tap(find.text('Laki-laki'));
      await tester.pumpAndSettle();

      // Scroll ke tombol daftar
      await tester.ensureVisible(find.text('Daftar Sekarang'));
      await tester.tap(find.text('Daftar Sekarang'));
      await tester.pumpAndSettle(const Duration(seconds: 5));

      // =============================
      // DIALOG BERHASIL
      // =============================
      expect(find.text('Registrasi Berhasil!'), findsOneWidget);
      expect(find.text('Login Sekarang'), findsOneWidget);

      await tester.tap(find.text('Login Sekarang'));
      await tester.pumpAndSettle(const Duration(seconds: 3));

      // =============================
      // KEMBALI KE LOGIN
      // =============================
      expect(find.text('Selamat Datang'), findsOneWidget);

      // Isi email login
      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextFormField &&
              (widget as TextFormField).decoration?.hintText == 'Masukkan Email',
        ),
        'usertest@mail.com',
      );

      // Isi password login
      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextFormField &&
              (widget as TextFormField).decoration?.hintText ==
                  'Masukkan password Anda',
        ),
        'password123',
      );

      // Klik Masuk
      await tester.tap(find.text('Masuk'));
      await tester.pumpAndSettle(const Duration(seconds: 5));

      // =============================
      // MAIN SCREEN
      // =============================
      expect(find.byType(Scaffold), findsWidgets);
    },
  );
}

extension on TextFormField {
  get decoration => null;
}
