import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/service/foodplan_services.dart';

void main() {
  group('FoodItem Model Test', () {
    test('FoodItem.fromJson parsing dengan benar', () {
      final json = {
        'id': 1,
        'nama_makanan': 'Nasi',
        'deskripsi': 'Nasi putih',
        'kategori_makanan': 'pagi',
        'kalori': 200,
        'protein': '5.5',
        'karbohidrat': '40',
        'lemak': '1.2',
        'created_at': '2024-01-01',
        'updated_at': '2024-01-01',
      };

      final food = FoodItem.fromJson(json);

      expect(food.namaMakanan, 'Nasi');
      expect(food.kalori, 200);
      expect(food.formattedCalories, '200 kcal');
    });
  });

  group('FoodPlanResponse Logic Test', () {
    final foods = [
      FoodItem(
        id: 1,
        namaMakanan: 'Nasi',
        deskripsi: '',
        kategoriMakanan: 'pagi',
        kalori: 200,
        protein: '5',
        karbohidrat: '40',
        lemak: '1',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
      FoodItem(
        id: 2,
        namaMakanan: 'Ayam',
        deskripsi: '',
        kategoriMakanan: 'siang',
        kalori: 300,
        protein: '25',
        karbohidrat: '0',
        lemak: '5',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    ];

    final foodPlan = FoodPlanResponse(
      foods: foods,
      date: '2024-01-01',
      total: 2,
    );

    test('Grouping makanan berdasarkan kategori', () {
      final grouped = foodPlan.getGroupedByCategory();

      expect(grouped['pagi']!.length, 1);
      expect(grouped['siang']!.length, 1);
      expect(grouped['malam']!.length, 0);
    });

    test('Perhitungan total nutrisi benar', () {
      final nutrition = foodPlan.getTotalNutrition();

      expect(nutrition['calories'], 500);
      expect(nutrition['protein'], 30);
      expect(nutrition['carbs'], 40);
      expect(nutrition['fat'], 6);
    });
  });
}