import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart';

class ChatbotService {
  // ==============================
  // CONFIGURATION
  // ==============================
  static const String _baseUrl = 'http://192.168.30.63:8000/api'; // GANTI DENGAN IP KOMPUTER ANDA
  static const String _chatbotEndpoint = '/chatbot/ask';
  static const Duration _timeout = Duration(seconds: 30);
  
  // Helper untuk mendapatkan base URL berdasarkan platform
  static String get _effectiveBaseUrl {
    if (kIsWeb) {
      return 'http://192.168.0.13:8000/api'; // Untuk web
    } else if (Platform.isAndroid) {
      // Untuk Android emulator
      // return 'http://10.0.2.2:8000/api';
      // Untuk Android real device, gunakan IP komputer
      return _baseUrl;
    } else if (Platform.isIOS) {
      // Untuk iOS simulator
      // return 'http://localhost:8000/api';
      // Untuk iOS real device, gunakan IP komputer
      return _baseUrl;
    } else {
      return _baseUrl;
    }
  }
  
  // ==============================
  // API METHODS
  // ==============================
  
  /// Test koneksi ke server
  static Future<bool> testConnection() async {
    try {
      final url = Uri.parse('$_effectiveBaseUrl/chatbot/test');
      
      final response = await http.get(
        url,
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
        },
      ).timeout(const Duration(seconds: 10));
      
      print('Connection test - Status: ${response.statusCode}');
      print('Connection test - Body: ${response.body}');
      
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        return data['success'] == true;
      }
      
      return false;
    } catch (e) {
      print('Connection test error: $e');
      return false;
    }
  }
  
  /// Mengirim pertanyaan ke RAG chatbot
  static Future<Map<String, dynamic>> askQuestion({
    required String question,
    String? token,
  }) async {
    try {
      print('📡 Sending question to RAG backend: $question');
      
      final url = Uri.parse('$_effectiveBaseUrl$_chatbotEndpoint');
      
      // Prepare headers
      Map<String, String> headers = {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        'Connection': 'keep-alive',
      };
      
      // Add auth token jika ada
      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }
      
      // Prepare body
      final body = json.encode({
        'question': question,
        'timestamp': DateTime.now().toIso8601String(),
        'platform': Platform.operatingSystem,
        'app_version': '1.0.0',
      });
      
      print('URL: $url');
      print('Headers: $headers');
      
      // Send request
      final response = await http.post(
        url,
        headers: headers,
        body: body,
      ).timeout(_timeout);
      
      print('📥 Response status: ${response.statusCode}');
      print('📥 Response body: ${response.body}');
      
      // Handle response
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        
        if (data['success'] == true) {
          final responseData = data['data'] ?? data;
          
          // Return structured response
          return {
            'success': true,
            'question': question,
            'answer': responseData['answer']?.toString() ?? '',
            'confidence': _parseDouble(responseData['confidence']),
            'model_used': responseData['model_used']?.toString() ?? 'unknown',
            'context_used': responseData['metadata']?['context_used'] ?? false,
            'sources_count': responseData['metadata']?['search_results_count'] ?? 0,
            'timestamp': responseData['timestamp']?.toString() ?? DateTime.now().toIso8601String(),
            'raw_data': responseData,
          };
        } else {
          throw Exception('API error: ${data['message']}');
        }
      } else if (response.statusCode == 401) {
        throw Exception('Authentication required');
      } else if (response.statusCode == 422) {
        throw Exception('Validation error');
      } else {
        throw Exception('HTTP error ${response.statusCode}');
      }
    } catch (e) {
      print('❌ Chatbot API error: $e');
      
      // Return fallback response
      return _getFallbackResponse(question, e.toString());
    }
  }
  
  /// Get knowledge base
  static Future<Map<String, dynamic>> getKnowledgeBase({
    String? category,
    String? search,
    int page = 1,
    String? token,
  }) async {
    try {
      final url = Uri.parse('$_effectiveBaseUrl/chatbot/knowledge')
          .replace(queryParameters: {
            if (category != null) 'category': category,
            if (search != null) 'search': search,
            'page': page.toString(),
          });
      
      Map<String, String> headers = {
        'Accept': 'application/json',
      };
      
      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }
      
      final response = await http.get(
        url,
        headers: headers,
      ).timeout(Duration(seconds: 15));
      
      if (response.statusCode == 200) {
        return json.decode(response.body);
      } else {
        throw Exception('Failed to fetch knowledge base');
      }
    } catch (e) {
      print('Knowledge base error: $e');
      return {
        'success': false,
        'error': e.toString(),
      };
    }
  }
  
  // ==============================
  // HELPER METHODS
  // ==============================
  
  static double _parseDouble(dynamic value) {
    if (value == null) return 0.0;
    if (value is double) return value;
    if (value is int) return value.toDouble();
    if (value is String) {
      try {
        return double.parse(value);
      } catch (e) {
        return 0.0;
      }
    }
    return 0.0;
  }
  
  static Map<String, dynamic> _getFallbackResponse(String question, String error) {
    print('Using fallback response for: $question');
    
    final questionLower = question.toLowerCase();
    
    // Enhanced fallback responses dengan Gen Z style
    final fallbackResponses = [
      {
        'keywords': ['hai', 'hello', 'halo', 'hi'],
        'responses': [
          'Yow! 👋 Server lagi offline nih, tapi gue tetep siap bantu! Ada yang bisa gue bantu soal workout?',
          'Wassup bro! 💪 Saat ini gue dalam mode offline, tapi ready to help!',
          'Hey! Server lagi istirahat nih, tapi gue masih bisa kasih tips! 🔥',
        ]
      },
      {
        'keywords': ['workout', 'latihan', 'olahraga'],
        'responses': [
          'Untuk workout, mulai dari 3x seminggu full body routine! Consistency is key! 💪',
          'Workout yang aman: warm up 5-10 menit, latihan inti, cool down! 🏋️‍♂️',
          'Jangan lupa progressive overload! Tambah beban atau reps setiap minggu! 🔥',
        ]
      },
      {
        'keywords': ['diet', 'makan', 'protein'],
        'responses': [
          'Protein is king! 🍗 Target 1.6-2.2g per kg berat badan setiap hari!',
          'Stay hydrated bro! 💧 Minum 3-4 liter air per hari, terutama saat workout!',
          'Carbs are fuel! 🍚 Makan complex carbs 1-2 jam sebelum workout!',
        ]
      },
      {
        'keywords': ['cardio', 'lari', 'treadmill'],
        'responses': [
          'Cardio bagus buat heart health! ❤️ 150 menit per minggu recommended!',
          'HIIT > steady state cardio untuk fat loss! ⚡ Coba 20 menit HIIT!',
          'LISS cardio perfect untuk recovery days! 🧘‍♂️ Jalan cepat 30-45 menit!',
        ]
      },
      {
        'keywords': ['motivasi', 'malas', 'semangat'],
        'responses': [
          'Don\'t stop when you\'re tired, stop when you\'re done! 💯',
          'Progress takes time! Trust the process and stay consistent! 🌱',
          'The only bad workout is the one that didn\'t happen! 🚀',
        ]
      },
    ];
    
    String answer = 'Yo! Maaf bro, server gue lagi offline nih! 😅\n'
                   'Tapi inget: Consistency is the real key to gains! 💪\n'
                   'Coba tanya lagi nanti atau konsultasi sama trainer langsung ya! 🔥';
    
    double confidence = 0.5;
    
    // Cari response yang sesuai
    for (var responseGroup in fallbackResponses) {
      for (var keyword in responseGroup['keywords']!) {
        if (questionLower.contains(keyword)) {
          final responses = responseGroup['responses'] as List<String>;
          final randomIndex = DateTime.now().millisecondsSinceEpoch % responses.length;
          answer = responses[randomIndex];
          confidence = 0.7;
          break;
        }
      }
      if (confidence > 0.5) break;
    }
    
    // Log the error for debugging
    print('Fallback triggered. Error: $error');
    
    return {
      'success': true,
      'question': question,
      'answer': answer,
      'confidence': confidence,
      'model_used': 'offline_fallback',
      'context_used': false,
      'sources_count': 0,
      'timestamp': DateTime.now().toIso8601String(),
      'error_info': error,
    };
  }
  
  // ==============================
  // UTILITY METHODS
  // ==============================
  
  /// Format confidence untuk display
  static String formatConfidence(double confidence) {
    final percentage = (confidence * 100).toInt();
    if (percentage >= 80) {
      return '🟢 High ($percentage%)';
    } else if (percentage >= 60) {
      return '🟡 Medium ($percentage%)';
    } else {
      return '🔴 Low ($percentage%)';
    }
  }
  
  /// Get source badge berdasarkan model yang digunakan
  static Map<String, dynamic> getSourceBadge(String modelUsed) {
    switch (modelUsed.toLowerCase()) {
      case 'rag_h5':
      case 'rag':
        return {
          'text': 'RAG AI',
          'color': 0xFF4CAF50, // Green
          'icon': '🧠',
        };
      case 'h5':
        return {
          'text': 'AI Model',
          'color': 0xFF2196F3, // Blue
          'icon': '🤖',
        };
      case 'rules':
      case 'fallback':
        return {
          'text': 'Basic AI',
          'color': 0xFFFF9800, // Orange
          'icon': '💡',
        };
      case 'offline_fallback':
        return {
          'text': 'Offline',
          'color': 0xFF9E9E9E, // Grey
          'icon': '📴',
        };
      default:
        return {
          'text': 'AI',
          'color': 0xFF673AB7, // Purple
          'icon': '⚡',
        };
    }
  }
}