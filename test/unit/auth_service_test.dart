import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_application_1/service/auth_services.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
  });

  group('AuthService Unit Test', () {
    test('isLoggedIn mengembalikan false jika token null', () async {
      final result = await AuthService.isLoggedIn();
      expect(result, false);
    });

    test('Logout selalu berhasil meskipun token null', () async {
      final result = await AuthService.logout();
      expect(result['success'], true);
    });
  });
}