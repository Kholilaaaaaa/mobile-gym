// lib/service/local_ml_service.dart - VERSI YANG SESUAI DENGAN BACKEND
import 'dart:io';
import 'dart:typed_data';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:tflite_flutter/tflite_flutter.dart';
import 'package:http/http.dart' as http;

class LocalMLService {
  static LocalMLService? _instance;
  Interpreter? _interpreter;
  List<String> _labels = ['incorrect', 'correct']; // Default untuk binary classification
  bool _isInitialized = false;
  String? _currentModelName;
  
  // Constants untuk LSTM model (sesuai dengan backend Python)
  static const int SEQUENCE_LENGTH = 20; // 20 timesteps untuk LSTM
  static const int FEATURES_PER_FRAME = 103; // 33 landmarks × 3 + 4 angles
  
  // Mapping nama workout ke model yang benar (sesuai backend Laravel)
  final Map<String, String> _modelMapping = {
    'pushup': 'pushup',
    'push-up': 'pushup',
    'push up': 'pushup',
    'shoulder_press': 'shoulder_press',
    'shoulder press': 'shoulder_press',
    't_bar_row': 't_bar_row',
    't bar row': 't_bar_row',
  };
  
  // Konfigurasi API
  final String _apiBaseUrl = 'http://192.168.0.13:8000'; // Ganti dengan IP backend Anda
  String? _authToken;
  
  // Cache untuk sequence buffer (untuk LSTM)
  final Map<String, List<List<double>>> _sequenceBuffers = {};
  
  factory LocalMLService() {
    _instance ??= LocalMLService._internal();
    return _instance!;
  }
  
  LocalMLService._internal();
  
  // Method untuk set auth token
  void setAuthToken(String token) {
    _authToken = token;
  }
  
  Future<bool> initializeModel(String workoutName) async {
    try {
      print('🚀 Initializing ML Service for: $workoutName');
      
      final modelKey = _getModelKey(workoutName);
      if (modelKey == null) {
        print('❌ No model mapping found for: $workoutName');
        return false;
      }
      
      _currentModelName = modelKey;
      
      // Coba load model dari assets terlebih dahulu
      final localModelLoaded = await _tryLoadLocalModel(modelKey);
      
      if (!localModelLoaded) {
        print('⚠️ Local model not available, will use API fallback');
        // Tetap return true karena bisa menggunakan API fallback
        _isInitialized = true;
        return true;
      }
      
      _isInitialized = true;
      print('✅ ML Service initialized successfully for: $modelKey');
      
      // Print model info
      _printModelInfo();
      
      return true;
    } catch (e) {
      print('❌ Error initializing model: $e');
      print('🔍 Stack trace: ${e.toString()}');
      _isInitialized = false;
      return false;
    }
  }
  
  Future<bool> _tryLoadLocalModel(String modelKey) async {
    try {
      // Coba load dari beberapa kemungkinan path
      final possiblePaths = [
        'assets/models/${_getModelFolder(modelKey)}/model_$modelKey.tflite',
        'assets/models/${_getModelFolder(modelKey)}/model_${modelKey}.keras.converted.tflite',
        'assets/models/${_getModelFolder(modelKey)}/$modelKey.tflite',
      ];
      
      for (final path in possiblePaths) {
        try {
          print('🔍 Trying to load model from: $path');
          final byteData = await rootBundle.load(path);
          final modelBytes = byteData.buffer.asUint8List(
            byteData.offsetInBytes, 
            byteData.lengthInBytes
          );
          
          print('📦 Model loaded from assets: ${modelBytes.length} bytes');
          
          // Simpan ke file sementara
          final appDir = await getApplicationDocumentsDirectory();
          final tempModelPath = '${appDir.path}/temp_$modelKey.tflite';
          
          await File(tempModelPath).writeAsBytes(modelBytes);
          print('💾 Model saved to: $tempModelPath');
          
          // Load interpreter
          final interpreterOptions = InterpreterOptions()
            ..threads = 4
            ..useNnApiForAndroid = true;
          
          _interpreter = await Interpreter.fromFile(
            File(tempModelPath),
            options: interpreterOptions,
          );
          
          print('✅ Local model loaded successfully');
          
          // Load metadata jika ada
          await _tryLoadMetadata(modelKey);
          
          return true;
        } catch (e) {
          print('⚠️ Failed to load from $path: $e');
          continue;
        }
      }
      
      print('❌ Could not load local model from any path');
      return false;
    } catch (e) {
      print('❌ Error in local model loading: $e');
      return false;
    }
  }
  
  String _getModelFolder(String modelKey) {
    switch (modelKey) {
      case 'pushup':
        return 'push-up';
      case 'shoulder_press':
        return 'Shoulder Press';
      case 't_bar_row':
        return 't bar row';
      default:
        return 'push-up';
    }
  }
  
  Future<void> _tryLoadMetadata(String modelKey) async {
    try {
      final metaPath = 'assets/models/${_getModelFolder(modelKey)}/meta.json';
      final jsonString = await rootBundle.loadString(metaPath);
      final data = json.decode(jsonString);
      
      if (data['labels'] != null && data['labels'] is List) {
        _labels = List<String>.from(data['labels']);
        print('🏷️ Loaded labels: $_labels');
      }
      
      print('📄 Metadata loaded successfully');
    } catch (e) {
      print('⚠️ Could not load metadata: $e');
      _labels = ['incorrect', 'correct']; // Default labels
    }
  }
  
  String? _getModelKey(String workoutName) {
    final lowerName = workoutName.toLowerCase();
    
    // Cari mapping yang sesuai
    for (var key in _modelMapping.keys) {
      if (lowerName.contains(key)) {
        return _modelMapping[key];
      }
    }
    
    // Default fallback berdasarkan kata kunci
    if (lowerName.contains('push')) return 'pushup';
    if (lowerName.contains('shoulder')) return 'shoulder_press';
    if (lowerName.contains('row')) return 't_bar_row';
    
    return null;
  }
  
  Future<Map<String, dynamic>> processPoseLandmarks({
    required List<double> landmarks,
    required String workoutName,
  }) async {
    // Jika model lokal tidak tersedia, gunakan API
    if (_interpreter == null || !_isInitialized) {
      print('⚠️ Local model not available, using API fallback');
      return await _processViaAPI(landmarks, workoutName);
    }
    
    try {
      // Validasi input length
      if (landmarks.length != SEQUENCE_LENGTH * FEATURES_PER_FRAME) {
        print('⚠️ Input length mismatch! Expected ${SEQUENCE_LENGTH * FEATURES_PER_FRAME}, got ${landmarks.length}');
        
        // Coba adjust input
        final adjustedLandmarks = _adjustInputForLSTM(landmarks);
        return _runLocalInference(adjustedLandmarks, workoutName);
      }
      
      return _runLocalInference(landmarks, workoutName);
      
    } catch (e) {
      print('❌ Error in local processing: $e');
      // Fallback ke API
      return await _processViaAPI(landmarks, workoutName);
    }
  }
  
  Map<String, dynamic> _runLocalInference(List<double> landmarks, String workoutName) {
    final stopwatch = Stopwatch()..start();
    
    try {
      // Prepare input tensor
      final input = Float32List.fromList(landmarks);
      
      // Get output tensor info
      final outputTensors = _interpreter!.getOutputTensors();
      if (outputTensors.isEmpty) {
        throw Exception('No output tensors found');
      }
      
      final outputShape = outputTensors[0].shape;
      final outputSize = outputShape.reduce((a, b) => a * b);
      final outputBuffer = Float32List(outputSize);
      
      // Run inference
      _interpreter!.run([input], [outputBuffer]);
      
      stopwatch.stop();
      final inferenceTime = stopwatch.elapsedMilliseconds;
      
      // Process output
      final predictions = List<double>.from(outputBuffer);
      
      print('🔍 Raw predictions: $predictions');
      print('⏱️  Local inference time: ${inferenceTime}ms');
      
      // Interpretasi output
      double confidence;
      bool isCorrect;
      
      if (predictions.length == 1) {
        // Binary classification dengan sigmoid output
        confidence = predictions[0];
        isCorrect = confidence >= 0.6; // Default threshold
      } else if (predictions.length == 2) {
        // Binary classification dengan softmax output [incorrect, correct]
        confidence = predictions[1]; // Probability kelas "correct"
        isCorrect = confidence >= 0.6;
      } else {
        // Multi-class atau unknown format, ambil max
        confidence = predictions.reduce(max);
        isCorrect = confidence >= 0.6;
      }
      
      // Clamp confidence ke range 0-1
      confidence = confidence.clamp(0.0, 1.0);
      
      print('🎯 Local result: confidence=${confidence.toStringAsFixed(3)}, correct=$isCorrect');
      
      return {
        'success': true,
        'confidence': confidence,
        'is_correct': isCorrect,
        'predicted_label': isCorrect ? 'correct' : 'incorrect',
        'feedback': _getFeedback(isCorrect, confidence, workoutName),
        'form_issues': _getFormIssues(isCorrect, workoutName, confidence),
        'raw_predictions': predictions,
        'inference_time_ms': inferenceTime,
        'source': 'local',
      };
      
    } catch (e) {
      stopwatch.stop();
      print('❌ Local inference execution error: $e');
      return {
        'success': false,
        'error': 'Local inference failed: $e',
        'confidence': 0.5,
        'is_correct': false,
        'feedback': 'Processing via API...',
        'form_issues': ['Local processing failed'],
        'source': 'local_error',
      };
    }
  }
  
  Future<Map<String, dynamic>> _processViaAPI(
    List<double> landmarks, 
    String workoutName
  ) async {
    try {
      print('🌐 Processing via API for: $workoutName');
      
      if (_authToken == null) {
        print('❌ No auth token available for API');
        return _createFallbackResult('No auth token', workoutName);
      }
      
      // Convert landmarks to format expected by API
      final poseLandmarks = _convertToPoseLandmarks(landmarks);
      
      final response = await http.post(
        Uri.parse('$_apiBaseUrl/api/detailworkout/process-frame'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $_authToken',
        },
        body: json.encode({
          'frame_data': {
            'pose_landmarks': poseLandmarks,
          },
          'expected_exercise': workoutName,
          'session_id': 'flutter_${DateTime.now().millisecondsSinceEpoch}',
          'frame_timestamp': DateTime.now().millisecondsSinceEpoch,
        }),
      );
      
      if (response.statusCode == 200) {
        final result = json.decode(response.body);
        print('✅ API processing successful');
        
        // Convert API result to local format
        return _convertApiResultToLocalFormat(result, workoutName);
      } else {
        print('❌ API request failed: ${response.statusCode}');
        return _createFallbackResult('API failed: ${response.statusCode}', workoutName);
      }
    } catch (e) {
      print('❌ API processing error: $e');
      return _createFallbackResult('API error: $e', workoutName);
    }
  }
  
  List<Map<String, dynamic>> _convertToPoseLandmarks(List<double> landmarks) {
    final poseLandmarks = <Map<String, dynamic>>[];
    
    // Asumsi landmarks adalah 33 points dengan 3 koordinat
    for (int i = 0; i < 33; i++) {
      final x = i * 3 < landmarks.length ? landmarks[i * 3] : 0.5;
      final y = i * 3 + 1 < landmarks.length ? landmarks[i * 3 + 1] : 0.5;
      final z = i * 3 + 2 < landmarks.length ? landmarks[i * 3 + 2] : 0.0;
      
      poseLandmarks.add({
        'x': x,
        'y': y,
        'z': z,
        'visibility': 0.8,
      });
    }
    
    return poseLandmarks;
  }
  
  Map<String, dynamic> _convertApiResultToLocalFormat(
    Map<String, dynamic> apiResult,
    String workoutName
  ) {
    try {
      final frameAnalysis = apiResult['frame_analysis'] ?? {};
      final prediction = frameAnalysis['prediction'] ?? {};
      final formCheck = frameAnalysis['form_check'] ?? {};
      
      final confidence = prediction['confidence']?.toDouble() ?? 
                       frameAnalysis['confidence_score']?.toDouble() ?? 0.5;
      
      final isCorrect = prediction['is_correct'] ?? (confidence > 0.6);
      
      return {
        'success': apiResult['success'] ?? true,
        'confidence': confidence,
        'is_correct': isCorrect,
        'predicted_label': isCorrect ? 'correct' : 'incorrect',
        'feedback': apiResult['feedback'] ?? 
                   apiResult['user_feedback'] ?? 
                   _getFeedback(isCorrect, confidence, workoutName),
        'form_issues': formCheck['issues'] is List 
            ? List<String>.from(formCheck['issues'])
            : _getFormIssues(isCorrect, workoutName, confidence),
        'raw_predictions': [confidence],
        'inference_time_ms': apiResult['frame_info']?['processing_time_ms'] ?? 0,
        'source': 'api',
        'api_response': apiResult,
      };
    } catch (e) {
      print('❌ Error converting API result: $e');
      return _createFallbackResult('API conversion error', workoutName);
    }
  }
  
  List<double> _adjustInputForLSTM(List<double> landmarks) {
    final expectedLength = SEQUENCE_LENGTH * FEATURES_PER_FRAME;
    
    if (landmarks.length == expectedLength) {
      return landmarks;
    }
    
    final adjusted = List<double>.filled(expectedLength, 0.0);
    
    if (landmarks.length > expectedLength) {
      // Truncate jika terlalu panjang
      for (int i = 0; i < expectedLength; i++) {
        adjusted[i] = landmarks[i];
      }
      print('✂️ Input truncated from ${landmarks.length} to $expectedLength');
    } else {
      // Pad dengan 0 jika terlalu pendek
      final copyLength = min(landmarks.length, expectedLength);
      for (int i = 0; i < copyLength; i++) {
        adjusted[i] = landmarks[i];
      }
      print('➕ Input padded from ${landmarks.length} to $expectedLength');
    }
    
    return adjusted;
  }
  
  String _getFeedback(bool isCorrect, double confidence, String workoutName) {
    if (isCorrect) {
      if (confidence > 0.9) {
        return 'Perfect form! 💪🔥';
      } else if (confidence > 0.8) {
        return 'Excellent form! 👏';
      } else if (confidence > 0.7) {
        return 'Good form! Keep it up 👍';
      } else {
        return 'Form is acceptable, maintain focus';
      }
    } else {
      if (confidence > 0.5) {
        return 'Almost there, minor adjustments needed';
      } else if (confidence > 0.3) {
        return 'Form needs improvement';
      } else {
        return _getSpecificFeedback(workoutName);
      }
    }
  }
  
  String _getSpecificFeedback(String workoutName) {
    final modelKey = _getModelKey(workoutName) ?? 'pushup';
    
    switch (modelKey) {
      case 'pushup':
        return '• Keep body straight like a plank\n• Lower chest close to ground\n• Keep elbows close to body\n• Don\'t let hips sag';
      case 'shoulder_press':
        return '• Keep back straight\n• Don\'t lock elbows at top\n• Control the movement\n• Engage your core';
      case 't_bar_row':
        return '• Maintain straight back\n• Pull weight to chest\n• Squeeze shoulder blades\n• Avoid using momentum';
      default:
        return '• Focus on proper form\n• Control your movements\n• Target the correct muscles';
    }
  }
  
  List<String> _getFormIssues(bool isCorrect, String workoutName, double confidence) {
    if (isCorrect && confidence > 0.8) {
      return ['Perfect form! 💯'];
    }
    
    if (isCorrect) {
      return [];
    }
    
    final modelKey = _getModelKey(workoutName) ?? 'pushup';
    final issues = <String>[];
    
    switch (modelKey) {
      case 'pushup':
        issues.addAll([
          'Body not straight',
          'Elbows too wide',
          'Not lowering enough',
          'Hips sagging/raising',
          'Head position wrong',
          'Movement too fast',
        ]);
        break;
      case 'shoulder_press':
        issues.addAll([
          'Locking elbows',
          'Core not engaged',
          'Using momentum',
          'Unstable movement',
          'Back arching',
          'Incomplete range',
        ]);
        break;
      case 't_bar_row':
        issues.addAll([
          'Rounded back',
          'Not pulling to chest',
          'Using arm muscles',
          'Uncontrolled movement',
          'Unstable hips',
          'Shrugging shoulders',
        ]);
        break;
      default:
        issues.add('Form needs improvement');
    }
    
    // Return jumlah issues berdasarkan confidence
    if (confidence > 0.5) {
      return issues.take(1).toList();
    } else if (confidence > 0.3) {
      return issues.take(2).toList();
    } else if (confidence > 0.1) {
      return issues.take(3).toList();
    }
    
    return issues.take(4).toList();
  }
  
  Map<String, dynamic> _createFallbackResult(String error, String workoutName) {
    final confidence = 0.5;
    final isCorrect = confidence > 0.6;
    
    return {
      'success': false,
      'message': error,
      'confidence': confidence,
      'is_correct': isCorrect,
      'predicted_label': isCorrect ? 'correct' : 'incorrect',
      'feedback': 'Fallback: Adjust your position',
      'form_issues': ['System in fallback mode', 'Continue with caution'],
      'is_fallback': true,
      'source': 'fallback',
    };
  }
  
  void _printModelInfo() {
    if (_interpreter == null) {
      print('📊 Model Info: Using API fallback mode');
      return;
    }
    
    try {
      final inputTensors = _interpreter!.getInputTensors();
      final outputTensors = _interpreter!.getOutputTensors();
      
      print('\n📋 LOCAL MODEL INFORMATION');
      print('=' * 40);
      print('Model: $_currentModelName');
      print('Status: ${_isInitialized ? "Initialized" : "Not Initialized"}');
      
      print('\n📥 INPUT TENSORS (${inputTensors.length}):');
      for (var i = 0; i < inputTensors.length; i++) {
        final tensor = inputTensors[i];
        print('  [$i] Shape: ${tensor.shape}');
        print('      Type: ${tensor.type}');
      }
      
      print('\n📤 OUTPUT TENSORS (${outputTensors.length}):');
      for (var i = 0; i < outputTensors.length; i++) {
        final tensor = outputTensors[i];
        print('  [$i] Shape: ${tensor.shape}');
        print('      Type: ${tensor.type}');
      }
      
      print('\n⚙️  CONFIGURATION:');
      print('  Labels: $_labels');
      print('  Sequence Length: $SEQUENCE_LENGTH');
      print('  Features per Frame: $FEATURES_PER_FRAME');
      print('  Expected Input Size: ${SEQUENCE_LENGTH * FEATURES_PER_FRAME}');
      print('=' * 40);
    } catch (e) {
      print('⚠️ Error printing model info: $e');
    }
  }
  
  // Method untuk mendapatkan status service
  Map<String, dynamic> getModelStatus() {
    final inputShape = getInputShape();
    final outputShape = getOutputShape();
    
    return {
      'is_initialized': _isInitialized,
      'current_model': _currentModelName,
      'has_local_model': _interpreter != null,
      'labels': _labels,
      'input_shape': inputShape,
      'output_shape': outputShape,
      'sequence_length': SEQUENCE_LENGTH,
      'features_per_frame': FEATURES_PER_FRAME,
      'expected_input_size': SEQUENCE_LENGTH * FEATURES_PER_FRAME,
      'available_models': _modelMapping.keys.toList(),
      'api_available': _authToken != null,
      'source': _interpreter != null ? 'local' : 'api',
    };
  }
  
  // Method untuk mendapatkan input shape
  List<int>? getInputShape() {
    if (_interpreter == null) return null;
    
    try {
      final tensors = _interpreter!.getInputTensors();
      return tensors.isNotEmpty ? tensors[0].shape : null;
    } catch (e) {
      print('❌ Error getting input shape: $e');
      return null;
    }
  }
  
  // Method untuk mendapatkan output shape
  List<int>? getOutputShape() {
    if (_interpreter == null) return null;
    
    try {
      final tensors = _interpreter!.getOutputTensors();
      return tensors.isNotEmpty ? tensors[0].shape : null;
    } catch (e) {
      print('❌ Error getting output shape: $e');
      return null;
    }
  }
  
  // Method untuk test inference
  Future<Map<String, dynamic>> testInference() async {
    if (_interpreter == null) {
      print('🧪 No local model, testing API connection...');
      return await _testApiConnection();
    }
    
    try {
      // Create dummy data
      final dummyData = List<double>.filled(SEQUENCE_LENGTH * FEATURES_PER_FRAME, 0.1);
      
      print('🧪 Running test inference with dummy data...');
      final result = await processPoseLandmarks(
        landmarks: dummyData,
        workoutName: _currentModelName ?? 'pushup',
      );
      
      print('🧪 Test inference completed: ${result['success']}, source: ${result['source']}');
      return result;
    } catch (e) {
      print('❌ Test inference failed: $e');
      return {'success': false, 'error': e.toString()};
    }
  }
  
  Future<Map<String, dynamic>> _testApiConnection() async {
    try {
      if (_authToken == null) {
        return {'success': false, 'error': 'No auth token for API test'};
      }
      
      final response = await http.get(
        Uri.parse('$_apiBaseUrl/api/detailworkout/ml-health'),
        headers: {
          'Authorization': 'Bearer $_authToken',
        },
      );
      
      if (response.statusCode == 200) {
        final result = json.decode(response.body);
        return {
          'success': true,
          'message': 'API connection successful',
          'api_health': result,
        };
      } else {
        return {
          'success': false,
          'error': 'API test failed: ${response.statusCode}',
        };
      }
    } catch (e) {
      return {'success': false, 'error': 'API test error: $e'};
    }
  }
  
  void dispose() {
    try {
      _interpreter?.close();
      _interpreter = null;
      _instance = null;
      _isInitialized = false;
      _currentModelName = null;
      _sequenceBuffers.clear();
      print('♻️ ML Service disposed');
    } catch (e) {
      print('⚠️ Error disposing ML Service: $e');
    }
  }
}