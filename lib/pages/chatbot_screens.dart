import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:provider/provider.dart';
import 'package:http/http.dart' as http;
import '../providers/theme_provider.dart';
import '../themes.dart';

class ChatbotScreens extends StatefulWidget {
  const ChatbotScreens({super.key});

  @override
  State<ChatbotScreens> createState() => _ChatbotScreensState();
}

class Message {
  final String text;
  final bool isUser;
  final DateTime timestamp;
  final Map<String, dynamic>? metadata;

  Message({
    required this.text,
    required this.isUser,
    required this.timestamp,
    this.metadata,
  });
}

class _ChatbotScreensState extends State<ChatbotScreens> {
  final TextEditingController _messageController = TextEditingController();
  final List<Message> _messages = [];
  final ScrollController _scrollController = ScrollController();
  bool _isLoading = false;
  bool _isConnected = false; // Mulai dengan false
  String _connectionStatus = 'Checking connection...';

  // Configuration - PASTIKAN IP INI BENAR!
  static const String _baseUrl = 'http://192.168.30.63:8000/api';
  static const String _chatbotEndpoint = '/chatbot/ask';
  static const Duration _timeout = Duration(seconds: 30);

  // Helper methods untuk mendapatkan warna berdasarkan tema
  Color _getBackgroundColor(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);
    return themeProvider.currentTheme.scaffoldBackgroundColor;
  }

  Color _getCardBackgroundColor(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);
    return themeProvider.currentTheme.cardTheme.color ??
        (themeProvider.themeMode == ThemeModeType.dark
            ? ThemeClass.cardBackgroundDark
            : ThemeClass.cardBackgroundLight);
  }

  Color _getPrimaryColor(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);
    return themeProvider.currentTheme.primaryColor;
  }

  Color _getTextPrimaryColor(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);
    return themeProvider.currentTheme.textTheme.bodyLarge?.color ??
        Colors.black;
  }

  Color _getTextSecondaryColor(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);
    return themeProvider.currentTheme.textTheme.bodyMedium?.color ??
        Colors.grey;
  }

  Color _getDividerColor(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);
    return themeProvider.currentTheme.dividerTheme.color ?? Colors.grey[300]!;
  }

  @override
  void initState() {
    super.initState();
    
    // Test koneksi ke server
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _testConnection();
    });
  }

  Future<void> _testConnection() async {
    setState(() {
      _connectionStatus = 'Connecting to server...';
    });
    
    try {
      print('🔄 Testing connection to: $_baseUrl');
      
      // Coba endpoint yang lebih sederhana dulu
      final response = await http.get(
        Uri.parse('$_baseUrl/chatbot/test'),
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
        },
      ).timeout(const Duration(seconds: 5));
      
      print('📡 Connection test response: ${response.statusCode}');
      print('📡 Response body: ${response.body}');
      
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final success = data['success'] ?? data['status'] == 'success';
        
        setState(() {
          _isConnected = success;
          _connectionStatus = success 
              ? 'Connected to RAG AI 🚀' 
              : 'Server error: ${data['message']}';
        });
        
        print('✅ Connection test: $_isConnected');
      } else {
        print('❌ Connection failed with status: ${response.statusCode}');
        setState(() {
          _isConnected = false;
          _connectionStatus = 'Server error ${response.statusCode}';
        });
      }
    } catch (e) {
      print('❌ Connection error: $e');
      setState(() {
        _isConnected = false;
        _connectionStatus = 'Failed to connect: ${e.toString()}';
      });
    }
    
    // Add initial message based on connection status
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_isConnected) {
        _addBotMessage(
          'Yo! Gue GymBro RAG AI 🤖 udah online! 🚀\n'
          'Sekarang gue pake system RAG yang lebih pinter!\n'
          'Ada yang mau ditanyain soal workout, diet, atau butuh motivasi? 🔥',
          false,
          metadata: {
            'type': 'system',
            'model': 'rag_online',
            'confidence': 0.9,
          }
        );
      } else {
        _addBotMessage(
          'Yo! Gue GymBro AI 🤖!\n'
          'Saat ini dalam mode offline 🔌\n'
          'Tapi tetep bisa bantu kok! Tanya aja soal fitness! 💪',
          false,
          metadata: {
            'type': 'system',
            'model': 'offline',
            'confidence': 0.7,
          }
        );
      }
    });
  }

  void _addBotMessage(String text, bool isUser, {Map<String, dynamic>? metadata}) {
    setState(() {
      _messages.add(Message(
        text: text,
        isUser: isUser,
        timestamp: DateTime.now(),
        metadata: metadata,
      ));
    });
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _sendMessage() async {
    final text = _messageController.text.trim();
    if (text.isEmpty) return;

    // Add user message
    _addBotMessage(text, true);
    _messageController.clear();

    // Show loading
    setState(() {
      _isLoading = true;
    });

    try {
      if (_isConnected) {
        // Kirim ke RAG backend Laravel
        final response = await _sendToRAGBackend(text);
        
        // Add bot response dengan metadata
        _addBotMessage(
          response['answer'] ?? 'No response',
          false,
          metadata: {
            'model_used': response['model_used'] ?? 'rag',
            'confidence': response['confidence'] ?? 0.0,
            'source': response['source'] ?? 'unknown',
            'timestamp': DateTime.now().toIso8601String(),
            'success': response['success'] ?? false,
          }
        );
      } else {
        // Fallback to local responses
        final localResponse = _getLocalResponse(text);
        _addBotMessage(
          localResponse,
          false,
          metadata: {
            'model_used': 'local_fallback',
            'confidence': 0.6,
            'source': 'offline',
            'timestamp': DateTime.now().toIso8601String(),
            'success': false,
          }
        );
      }
    } catch (e) {
      print('❌ Error sending message: $e');
      
      // Fallback to local responses
      final localResponse = _getLocalResponse(text);
      _addBotMessage(
        localResponse,
        false,
        metadata: {
          'model_used': 'local_fallback',
          'confidence': 0.6,
          'source': 'error_fallback',
          'timestamp': DateTime.now().toIso8601String(),
          'success': false,
          'error': e.toString(),
        }
      );
    } finally {
      setState(() {
        _isLoading = false;
      });
    }
  }

  Future<Map<String, dynamic>> _sendToRAGBackend(String question) async {
    try {
      print('📡 Sending to RAG backend: $question');
      
      final url = Uri.parse('$_baseUrl$_chatbotEndpoint');
      
      // Prepare headers
      final headers = {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        'Connection': 'keep-alive',
      };
      
      // Prepare body sesuai dengan backend Laravel
      final body = json.encode({
        'question': question,
      });
      
      print('📤 Request URL: $url');
      print('📤 Request body: $body');
      
      // Send request
      final response = await http.post(
        url,
        headers: headers,
        body: body,
      ).timeout(_timeout);
      
      print('📥 Response status: ${response.statusCode}');
      print('📥 Response body: ${response.body}');
      
      // Handle response sesuai dengan format backend Laravel
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        
        // Debug print untuk melihat struktur response
        print('📊 Response structure:');
        print('- success: ${data['success']}');
        print('- has data: ${data.containsKey('data')}');
        if (data.containsKey('data')) {
          print('- data keys: ${data['data'].keys}');
        }
        
        if (data['success'] == true) {
          final responseData = data['data'] ?? data;
          
          // Perbaikan: Sesuaikan dengan struktur backend yang sebenarnya
          // Backen mengembalikan: success, data { answer, confidence, model_used, etc }
          return {
            'success': true,
            'question': question,
            'answer': responseData['answer']?.toString() ?? 
                     (data['answer']?.toString() ?? 'No response available'),
            'confidence': _parseDouble(responseData['confidence'] ?? data['confidence']),
            'model_used': responseData['model_used']?.toString() ?? 
                         data['model_used']?.toString() ?? 'rag',
            'source': responseData['source']?.toString() ?? 
                     data['source']?.toString() ?? 'rag_backend',
            'timestamp': responseData['timestamp']?.toString() ?? 
                        data['timestamp']?.toString() ?? DateTime.now().toIso8601String(),
            'raw_data': responseData,
          };
        } else {
          // Jika success = false, gunakan fallback
          throw Exception('API error: ${data['message'] ?? 'Unknown error'}');
        }
      } else if (response.statusCode == 422) {
        throw Exception('Validation error');
      } else {
        throw Exception('HTTP error ${response.statusCode}: ${response.body}');
      }
    } catch (e) {
      print('❌ RAG backend error: $e');
      rethrow;
    }
  }

  double _parseDouble(dynamic value) {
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

  String _getLocalResponse(String userMessage) {
    // Local fallback responses ketika offline
    final lowerMessage = userMessage.toLowerCase();
    
    final localResponses = [
      {
        'keywords': ['hai', 'hello', 'halo', 'hi', 'hey'],
        'responses': [
          'Yow! 👋 Mode offline nih, tapi gue tetep siap bantu!',
          'Wassup bro! 💪 Offline tapi still here for you!',
          'Hey! Server lagi offline, tapi gue masih bisa kasih tips! 🔥',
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
        'keywords': ['diet', 'makan', 'protein', 'nutrisi'],
        'responses': [
          'Protein is king! 🍗 Target 1.6-2.2g per kg berat badan setiap hari!',
          'Stay hydrated bro! 💧 Minum 3-4 liter air per hari, terutama saat workout!',
          'Carbs are fuel! 🍚 Makan complex carbs 1-2 jam sebelum workout!',
        ]
      },
      {
        'keywords': ['cardio', 'lari', 'treadmill', 'sepeda'],
        'responses': [
          'Cardio bagus buat heart health! ❤️ 150 menit per minggu recommended!',
          'HIIT > steady state cardio untuk fat loss! ⚡ Coba 20 menit HIIT!',
          'LISS cardio perfect untuk recovery days! 🧘‍♂️ Jalan cepat 30-45 menit!',
        ]
      },
      {
        'keywords': ['motivasi', 'malas', 'semangat', 'bosan'],
        'responses': [
          'Don\'t stop when you\'re tired, stop when you\'re done! 💯',
          'Progress takes time! Trust the process and stay consistent! 🌱',
          'The only bad workout is the one that didn\'t happen! 🚀',
        ]
      },
      {
        'keywords': ['squat', 'deadlift', 'bench', 'press'],
        'responses': [
          'Untuk squat: kaki selebar bahu, turun sampai paralel, jaga punggung lurus! 🦵',
          'Bench press: siku 45 derajat, turun ke dada, dorong kuat! 🏋️',
          'Deadlift: punggung lurus, angkat dengan kaki, bar dekat badan! 💪',
        ]
      },
    ];
    
    String answer = 'Yo! Maaf bro, server gue lagi offline nih! 😅\n'
                   'Tapi inget: Consistency is the real key to gains! 💪\n'
                   'Coba tanya lagi nanti ya bro! 🔥';
    
    // Cari response yang sesuai
    for (var responseGroup in localResponses) {
      for (var keyword in responseGroup['keywords']!) {
        if (lowerMessage.contains(keyword)) {
          final responses = responseGroup['responses'] as List<String>;
          final randomIndex = DateTime.now().millisecondsSinceEpoch % responses.length;
          answer = responses[randomIndex];
          break;
        }
      }
    }
    
    return answer;
  }

  void _showQuickReplies(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: _getCardBackgroundColor(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        final quickQuestions = [
          'Workout buat pemula?',
          'Tips diet yang sehat?',
          'Cardio vs strength training?',
          'Butuh motivasi!',
          'Berapa kali workout per minggu?',
          'Protein sources terbaik?',
          'Cara kurangi muscle soreness?',
          'Workout tanpa equipment?',
          'Apa itu progressive overload?',
          'Bagaimana form squat yang benar?',
        ];

        return Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: _getCardBackgroundColor(context),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Quick Questions 🤙',
                    style: TextStyle(
                      color: _getTextPrimaryColor(context),
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Chip(
                    label: Text(
                      _isConnected ? 'RAG Online 🟢' : 'Offline 🔴',
                      style: TextStyle(
                        fontSize: 12,
                        color: _isConnected ? Colors.green : Colors.red,
                      ),
                    ),
                    backgroundColor: _isConnected 
                        ? Colors.green.withOpacity(0.1)
                        : Colors.red.withOpacity(0.1),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: quickQuestions.map((question) {
                  return GestureDetector(
                    onTap: () {
                      Navigator.pop(context);
                      _messageController.text = question;
                      _sendMessage();
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: _getPrimaryColor(context).withOpacity(0.2),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: _getPrimaryColor(context).withOpacity(0.4),
                        ),
                      ),
                      child: Text(
                        question,
                        style: TextStyle(
                          color: _getPrimaryColor(context),
                          fontSize: 14,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 20),
              if (!_isConnected)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.orange.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.orange.withOpacity(0.3)),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.wifi_off,
                        color: Colors.orange,
                        size: 16,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Using offline mode. Some features limited.',
                          style: TextStyle(
                            color: Colors.orange,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () => _testConnection(),
                        child: Text(
                          'Retry',
                          style: TextStyle(
                            color: _getPrimaryColor(context),
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMessageBubble(BuildContext context, Message message) {
    final isUser = message.isUser;
    final primaryColor = _getPrimaryColor(context);
    final cardBackgroundColor = _getCardBackgroundColor(context);
    final textPrimaryColor = _getTextPrimaryColor(context);
    final textSecondaryColor = _getTextSecondaryColor(context);
    
    // Get metadata
    final modelUsed = message.metadata?['model_used']?.toString() ?? '';
    final confidence = message.metadata?['confidence'] ?? 0.0;
    final source = message.metadata?['source']?.toString() ?? '';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
      child: Column(
        crossAxisAlignment: isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
            children: [
              if (!isUser)
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: primaryColor,
                    borderRadius: BorderRadius.circular(12),
                    gradient: LinearGradient(
                      colors: [
                        primaryColor,
                        primaryColor.withOpacity(0.8),
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                  child: Center(
                    child: Text(
                      _getSourceIcon(source, modelUsed),
                      style: const TextStyle(fontSize: 18),
                    ),
                  ),
                ),
              if (!isUser) const SizedBox(width: 8),
              Flexible(
                child: Column(
                  crossAxisAlignment: isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                  children: [
                    if (!isUser && modelUsed.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: _getSourceColor(source, modelUsed).withOpacity(0.2),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: _getSourceColor(source, modelUsed).withOpacity(0.3),
                            ),
                          ),
                          child: Text(
                            _getSourceText(source, modelUsed),
                            style: TextStyle(
                              color: _getSourceColor(source, modelUsed),
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: isUser ? primaryColor : cardBackgroundColor,
                        borderRadius: BorderRadius.only(
                          topLeft: const Radius.circular(16),
                          topRight: const Radius.circular(16),
                          bottomLeft: isUser
                              ? const Radius.circular(16)
                              : const Radius.circular(4),
                          bottomRight: isUser
                              ? const Radius.circular(4)
                              : const Radius.circular(16),
                        ),
                        gradient: isUser
                            ? LinearGradient(
                                colors: [
                                  primaryColor,
                                  primaryColor.withOpacity(0.9),
                                ],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              )
                            : LinearGradient(
                                colors: [
                                  cardBackgroundColor.withOpacity(0.8),
                                  cardBackgroundColor,
                                ],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                        border: Border.all(
                          color: isUser
                              ? Colors.transparent
                              : _getDividerColor(context),
                        ),
                      ),
                      child: Text(
                        message.text,
                        style: TextStyle(
                          color: isUser ? Colors.white : textPrimaryColor,
                          fontSize: 15,
                          height: 1.4,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
                      children: [
                        Text(
                          _formatTime(message.timestamp),
                          style: TextStyle(
                            color: textSecondaryColor.withOpacity(0.6),
                            fontSize: 11,
                          ),
                        ),
                        if (!isUser && confidence > 0) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: _getConfidenceColor(confidence).withOpacity(0.1),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '${(confidence * 100).toInt()}%',
                              style: TextStyle(
                                color: _getConfidenceColor(confidence),
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              if (isUser) const SizedBox(width: 8),
              if (isUser)
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: primaryColor,
                    borderRadius: BorderRadius.circular(12),
                    gradient: LinearGradient(
                      colors: [
                        primaryColor,
                        primaryColor.withOpacity(0.8),
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                  child: const Center(
                    child: Icon(
                      FontAwesomeIcons.user,
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Color _getConfidenceColor(double confidence) {
    if (confidence >= 0.8) return Colors.green;
    if (confidence >= 0.6) return Colors.orange;
    return Colors.red;
  }

  Color _getSourceColor(String source, String modelUsed) {
    if (modelUsed.contains('rag') || source.contains('rag')) {
      return Colors.green;
    } else if (modelUsed.contains('fallback') || source.contains('offline')) {
      return Colors.orange;
    } else if (modelUsed.contains('error') || source.contains('error')) {
      return Colors.red;
    } else {
      return Colors.blue;
    }
  }

  String _getSourceText(String source, String modelUsed) {
    if (modelUsed.contains('rag')) return 'RAG AI 🧠';
    if (modelUsed.contains('fallback')) return 'Offline Mode 📴';
    if (source.contains('rag')) return 'RAG Backend ⚡';
    if (source.contains('offline')) return 'Offline 💾';
    return 'AI 🤖';
  }

  String _getSourceIcon(String source, String modelUsed) {
    if (modelUsed.contains('rag') || source.contains('rag')) return '🤖';
    if (modelUsed.contains('fallback') || source.contains('offline')) return '📴';
    return '💭';
  }

  String _formatTime(DateTime timestamp) {
    return '${timestamp.hour.toString().padLeft(2, '0')}:${timestamp.minute.toString().padLeft(2, '0')}';
  }

  void _showConnectionInfo(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: _getCardBackgroundColor(context),
          title: Row(
            children: [
              Icon(
                _isConnected ? Icons.wifi : Icons.wifi_off,
                color: _isConnected ? Colors.green : Colors.red,
              ),
              const SizedBox(width: 10),
              Text(
                'Connection Status',
                style: TextStyle(
                  color: _getTextPrimaryColor(context),
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _connectionStatus,
                style: TextStyle(
                  color: _getTextPrimaryColor(context),
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Server URL:',
                style: TextStyle(
                  color: _getTextSecondaryColor(context),
                  fontSize: 12,
                ),
              ),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.grey[100],
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SelectableText(
                  _baseUrl,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Chatbot Mode:',
                style: TextStyle(
                  color: _getTextSecondaryColor(context),
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _isConnected 
                      ? Colors.green.withOpacity(0.1)
                      : Colors.orange.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _isConnected ? '🟢 RAG AI Mode' : '🟠 Offline Mode',
                      style: TextStyle(
                        color: _isConnected ? Colors.green : Colors.orange,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _isConnected
                          ? '• Powered by RAG (Retrieval-Augmented Generation)\n• Access to knowledge base\n• Context-aware responses\n• Higher accuracy'
                          : '• Basic rule-based responses\n• Limited knowledge\n• No context awareness\n• Lower accuracy',
                      style: TextStyle(
                        color: _getTextSecondaryColor(context),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              if (!_isConnected) ...[
                const SizedBox(height: 16),
                Text(
                  'Troubleshooting:',
                  style: TextStyle(
                    color: _getTextSecondaryColor(context),
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.blue.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '1. Check Laravel server is running',
                        style: TextStyle(
                          color: _getTextPrimaryColor(context),
                          fontSize: 12,
                        ),
                      ),
                      Text(
                        '2. Verify IP address: $_baseUrl',
                        style: TextStyle(
                          color: _getTextPrimaryColor(context),
                          fontSize: 12,
                        ),
                      ),
                      Text(
                        '3. Test in browser: $_baseUrl/chatbot/test',
                        style: TextStyle(
                          color: _getTextPrimaryColor(context),
                          fontSize: 12,
                        ),
                      ),
                      Text(
                        '4. Check PHP logs for errors',
                        style: TextStyle(
                          color: _getTextPrimaryColor(context),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(
                'Close',
                style: TextStyle(color: _getPrimaryColor(context)),
              ),
            ),
            TextButton(
              onPressed: () {
                Navigator.pop(context);
                _testConnection();
              },
              child: Text(
                'Retry Connection',
                style: TextStyle(color: Colors.blue),
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final backgroundColor = _getBackgroundColor(context);
    final cardBackgroundColor = _getCardBackgroundColor(context);
    final textPrimaryColor = _getTextPrimaryColor(context);
    final textSecondaryColor = _getTextSecondaryColor(context);
    final primaryColor = _getPrimaryColor(context);
    final dividerColor = _getDividerColor(context);

    return Scaffold(
      backgroundColor: backgroundColor,
      appBar: AppBar(
        backgroundColor: cardBackgroundColor,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(FontAwesomeIcons.chevronLeft),
          color: primaryColor,
          onPressed: () => Navigator.pop(context),
        ),
        title: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    primaryColor,
                    primaryColor.withOpacity(0.8),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Center(
                child: Text(
                  _getSourceIcon('', _isConnected ? 'rag' : 'offline'),
                  style: const TextStyle(fontSize: 20),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'GymBro AI',
                  style: TextStyle(
                    color: textPrimaryColor,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  _isConnected ? 'RAG AI • Online 🟢' : 'Basic • Offline 🔴',
                  style: TextStyle(
                    color: _isConnected ? Colors.green : Colors.orange,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: Icon(
              _isConnected ? Icons.wifi : Icons.wifi_off,
              color: _isConnected ? Colors.green : Colors.orange,
            ),
            onPressed: () => _showConnectionInfo(context),
          ),
          IconButton(
            icon: const Icon(FontAwesomeIcons.bolt),
            color: primaryColor,
            onPressed: () => _showQuickReplies(context),
          ),
        ],
      ),
      body: Column(
        children: [
          // Connection status banner
          if (!_isConnected)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              color: Colors.orange.withOpacity(0.1),
              child: Row(
                children: [
                  Icon(Icons.wifi_off, size: 16, color: Colors.orange),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Offline mode - Using basic responses',
                      style: TextStyle(
                        color: Colors.orange,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => _testConnection(),
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      'Retry',
                      style: TextStyle(
                        color: Colors.orange,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          
          // Chat messages
          Expanded(
            child: _messages.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 80,
                          height: 80,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                primaryColor,
                                primaryColor.withOpacity(0.8),
                              ],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Center(
                            child: Text(
                              _getSourceIcon('', _isConnected ? 'rag' : 'offline'),
                              style: const TextStyle(fontSize: 36),
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),
                        Text(
                          _isConnected ? 'GymBro RAG AI 🤖' : 'GymBro AI 📴',
                          style: TextStyle(
                            color: textPrimaryColor,
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _isConnected
                              ? 'Ask me anything about fitness!\nPowered by RAG AI with Gen Z style 🔥'
                              : 'Offline mode - Basic responses available\nConnect to enable RAG AI features',
                          style: TextStyle(
                            color: textSecondaryColor,
                            fontSize: 14,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 20),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: cardBackgroundColor,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: primaryColor.withOpacity(0.3),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                FontAwesomeIcons.lightbulb,
                                color: primaryColor,
                                size: 16,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Try: "Workout buat pemula?"',
                                style: TextStyle(
                                  color: textSecondaryColor,
                                  fontSize: 14,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (!_isConnected) ...[
                          const SizedBox(height: 20),
                          ElevatedButton.icon(
                            onPressed: () => _testConnection(),
                            icon: const Icon(Icons.refresh, size: 16),
                            label: const Text('Retry Connection'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.blue,
                              foregroundColor: Colors.white,
                            ),
                          ),
                        ],
                      ],
                    ),
                  )
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.only(bottom: 16),
                    itemCount: _messages.length,
                    itemBuilder: (context, index) {
                      return _buildMessageBubble(context, _messages[index]);
                    },
                  ),
          ),

          // Typing indicator
          if (_isLoading)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: cardBackgroundColor,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Center(
                      child: Text(
                        _getSourceIcon('', _isConnected ? 'rag' : 'offline'),
                        style: const TextStyle(fontSize: 20),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: cardBackgroundColor,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _buildTypingDot(context, 0),
                        _buildTypingDot(context, 1),
                        _buildTypingDot(context, 2),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _isConnected ? 'Thinking with RAG...' : 'Processing...',
                    style: TextStyle(
                      color: textSecondaryColor,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),

          // Input area
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: cardBackgroundColor,
              border: Border(
                top: BorderSide(color: dividerColor),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _messageController,
                    style: TextStyle(color: textPrimaryColor),
                    decoration: InputDecoration(
                      hintText: 'Masukkan pesan anda...',
                      hintStyle: TextStyle(
                        color: textSecondaryColor.withOpacity(0.6),
                      ),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onSubmitted: (_) => _sendMessage(),
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        _isConnected ? Colors.green : Colors.orange,
                        _isConnected ? Colors.green.withOpacity(0.8) : Colors.orange.withOpacity(0.8),
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(25),
                  ),
                  child: IconButton(
                    icon: const Center(
                      child: Icon(
                        Icons.send,
                        color: Colors.white,
                        size: 24,
                      ),
                    ),
                    onPressed: _sendMessage,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTypingDot(BuildContext context, int index) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(
          color: _getPrimaryColor(context).withOpacity(0.5),
          borderRadius: BorderRadius.circular(4),
        ),
      ),
    );
  }
}