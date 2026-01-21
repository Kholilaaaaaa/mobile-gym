// lib/service/local_ml_service.dart - PERBAIKAN
import 'dart:io';
import 'dart:typed_data';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

class LocalMLService {
  static LocalMLService? _instance;
  Interpreter? _interpreter;
  List<String> _labels = ['correct', 'incorrect']; // Default labels
  bool _isInitialized = false;
  String? _currentExercise;
  
  // Mapping nama workout ke model
  final Map<String, String> _modelMapping = {
    'push-up': 'pushup_model.tflite',
    'push up': 'pushup_model.tflite',
    'pushup': 'pushup_model.tflite',
    'shoulder press': 'model_Shoulder_Press.tflite',
    'shoulder_press': 'model_Shoulder_Press.tflite',
    't bar row': 'model_t_bar_row.tflite',
    't-bar row': 'model_t_bar_row.tflite',
    't_bar_row': 'model_t_bar_row.tflite',
  };
  
  // Mapping untuk scaler (jika ada)
  final Map<String, Map<String, dynamic>> _scalerData = {};
  
  factory LocalMLService() {
    _instance ??= LocalMLService._internal();
    return _instance!;
  }
  
  LocalMLService._internal();
  
  Future<bool> initializeModel(String workoutName) async {
    try {
      print('🚀 Initializing model for: $workoutName');
      
      // Reset state jika sebelumnya sudah ada model
      if (_isInitialized && _currentExercise != workoutName) {
        dispose();
      }
      
      _currentExercise = workoutName;
      
      final modelFileName = _getModelFileName(workoutName);
      if (modelFileName == null) {
        print('❌ Model tidak ditemukan untuk workout: $workoutName');
        return false;
      }
      
      // Load model dari assets
      await _loadModelFromAssets(modelFileName, workoutName);
      
      // Load labels dari meta.json
      await _loadMetaData(workoutName);
      
      // Load scaler data jika ada
      await _loadScalerData(workoutName);
      
      _isInitialized = true;
      print('✅ Model initialized successfully for: $workoutName');
      return true;
    } catch (e) {
      print('❌ Error initializing model: $e');
      _isInitialized = false;
      return false;
    }
  }
  
  String? _getModelFileName(String workoutName) {
    final lowerName = workoutName.toLowerCase();
    
    // Cari mapping yang sesuai
    for (var key in _modelMapping.keys) {
      if (lowerName.contains(key)) {
        return _modelMapping[key];
      }
    }
    
    // Default fallback
    if (lowerName.contains('push')) return 'pushup_model.tflite';
    if (lowerName.contains('shoulder')) return 'model_Shoulder_Press.tflite';
    if (lowerName.contains('row')) return 'model_t_bar_row.tflite';
    
    return null;
  }
  
  Future<void> _loadModelFromAssets(String modelFileName, String workoutName) async {
    try {
      print('📦 Loading model: $modelFileName for $workoutName');
      
      // Cari path model berdasarkan nama
      String modelPath = '';
      if (modelFileName.contains('pushup')) {
        modelPath = 'assets/models/push-up/$modelFileName';
      } else if (modelFileName.contains('Shoulder_Press')) {
        modelPath = 'assets/models/Shoulder Press/$modelFileName';
      } else if (modelFileName.contains('t_bar_row')) {
        modelPath = 'assets/models/t bar row/$modelFileName';
      } else {
        modelPath = 'assets/models/$modelFileName';
      }
      
      print('📁 Model path: $modelPath');
      
      // Load model dari assets
      final byteData = await rootBundle.load(modelPath);
      final buffer = byteData.buffer;
      
      // Simpan ke file sementara
      final appDir = await getApplicationDocumentsDirectory();
      final tempModelPath = '${appDir.path}/temp_${workoutName.replaceAll(' ', '_')}.tflite';
      
      await File(tempModelPath).writeAsBytes(
        buffer.asUint8List(byteData.offsetInBytes, byteData.lengthInBytes)
      );
      
      print('💾 Model saved to: $tempModelPath');
      
      // Load interpreter
      final interpreterOptions = InterpreterOptions()
        ..threads = 4
        ..useNnApiForAndroid = true;
      
      _interpreter = await Interpreter.fromFile(
        File(tempModelPath),
        options: interpreterOptions,
      );
      
      // Print model info untuk debugging
      if (_interpreter != null) {
        print('✅ Model loaded successfully');
        final inputTensors = _interpreter!.getInputTensors();
        final outputTensors = _interpreter!.getOutputTensors();
        
        print('📥 Input tensors (${inputTensors.length}):');
        for (var tensor in inputTensors) {
          print('  - ${tensor.name}: ${tensor.shape} ${tensor.type}');
        }
        print('📤 Output tensors (${outputTensors.length}):');
        for (var tensor in outputTensors) {
          print('  - ${tensor.name}: ${tensor.shape} ${tensor.type}');
        }
      }
      
    } catch (e) {
      print('❌ Error loading model from assets: $e');
      // Coba fallback ke model default
      if (workoutName.toLowerCase().contains('push')) {
        print('🔄 Trying fallback to pushup model...');
        await _loadModelFromAssets('pushup_model.tflite', 'push-up');
      } else {
        rethrow;
      }
    }
  }
  
  Future<void> _loadMetaData(String workoutName) async {
    try {
      String metaPath = '';
      
      if (workoutName.toLowerCase().contains('push')) {
        metaPath = 'assets/models/push-up/meta.json';
      } else if (workoutName.toLowerCase().contains('shoulder')) {
        metaPath = 'assets/models/Shoulder Press/meta.json';
      } else if (workoutName.toLowerCase().contains('row')) {
        metaPath = 'assets/models/t bar row/meta.json';
      }
      
      if (metaPath.isNotEmpty) {
        final jsonString = await rootBundle.loadString(metaPath);
        final data = json.decode(jsonString);
        
        if (data['labels'] != null && data['labels'] is List) {
          _labels = List<String>.from(data['labels']);
          print('🏷️ Loaded labels: $_labels');
        }
        
        // Load info tambahan jika ada
        if (data['num_classes'] != null) {
          print('🎯 Number of classes: ${data['num_classes']}');
        }
        
        if (data['input_shape'] != null) {
          print('📐 Input shape: ${data['input_shape']}');
        }
      } else {
        print('ℹ️ No metadata found for: $workoutName, using default labels');
      }
    } catch (e) {
      print('⚠️ Error loading metadata: $e');
      // Tetap gunakan default labels
      _labels = ['correct', 'incorrect'];
    }
  }
  
  Future<void> _loadScalerData(String workoutName) async {
    try {
      // Coba load scaler untuk exercise spesifik
      String scalerPath = '';
      
      if (workoutName.toLowerCase().contains('push')) {
        scalerPath = 'assets/models/push-up/scaler.json';
      } else if (workoutName.toLowerCase().contains('shoulder')) {
        scalerPath = 'assets/models/Shoulder Press/scaler.pkl';
      } else if (workoutName.toLowerCase().contains('row')) {
        scalerPath = 'assets/models/t bar row/scaler.pkl';
      }
      
      if (scalerPath.isNotEmpty) {
        bool scalerExists = true;
        try {
          await rootBundle.load(scalerPath);
        } catch (e) {
          scalerExists = false;
        }

        if (scalerExists) {
          if (scalerPath.endsWith('.json')) {
            final jsonString = await rootBundle.loadString(scalerPath);
            final data = json.decode(jsonString);
            
            if (data is Map) {
              _scalerData[workoutName] = Map<String, dynamic>.from(data);
              print('📊 Scaler data loaded for: $workoutName');
            }
          } else {
            print('⚠️ Non-JSON scaler format not supported yet: $scalerPath');
          }
        } else {
          print('ℹ️ No scaler data found for: $workoutName');
        }
      } else {
        print('ℹ️ No scaler data found for: $workoutName');
      }
    } catch (e) {
      print('⚠️ Error loading scaler data: $e');
      // Lanjut tanpa scaler
    }
  }
  
  List<double> _normalizeLandmarks(List<double> landmarks, String exerciseType) {
    try {
      if (_scalerData.containsKey(exerciseType)) {
        final scaler = _scalerData[exerciseType]!;
        final mean = List<double>.from(scaler['mean'] ?? []);
        final scale = List<double>.from(scaler['scale'] ?? []);
        
        if (mean.length == landmarks.length && scale.length == landmarks.length) {
          final normalized = <double>[];
          for (int i = 0; i < landmarks.length; i++) {
            // Hindari pembagian dengan nol
            final scaleValue = scale[i] == 0 ? 1.0 : scale[i];
            normalized.add((landmarks[i] - mean[i]) / scaleValue);
          }
          print('📈 Landmarks normalized');
          return normalized;
        } else {
          print('⚠️ Scaler dimension mismatch: landmarks=${landmarks.length}, mean=${mean.length}, scale=${scale.length}');
        }
      }
    } catch (e) {
      print('⚠️ Error normalizing landmarks: $e');
    }
    
    // Return as-is jika normalisasi gagal
    print('ℹ️ Using raw landmarks (no normalization)');
    return landmarks;
  }
  
  Future<Map<String, dynamic>> processPoseLandmarks({
    required List<double> landmarks,
    required String workoutName,
  }) async {
    if (!_isInitialized || _interpreter == null) {
      return {
        'success': false,
        'message': 'Model not initialized',
        'confidence': 0.0,
        'is_correct': false,
        'feedback': 'Model tidak siap. Coba restart.',
        'form_issues': ['Sistem belum siap'],
      };
    }
    
    try {
      // Normalize landmarks jika ada scaler data
      final normalizedLandmarks = _normalizeLandmarks(landmarks, workoutName);
      
      // Validasi panjang input
      final inputTensors = _interpreter!.getInputTensors();
      if (inputTensors.isEmpty) {
        return {
          'success': false,
          'message': 'No input tensors found',
          'confidence': 0.0,
          'is_correct': false,
          'feedback': 'Error model',
          'form_issues': ['Error sistem'],
        };
      }
      
      final inputShape = inputTensors[0].shape;
      final expectedLength = inputShape.reduce((a, b) => a * b);
      
      if (normalizedLandmarks.length != expectedLength) {
        print('⚠️ Input length mismatch: expected=$expectedLength, got=${normalizedLandmarks.length}');
        // Pad atau truncate jika perlu
        final adjustedLandmarks = _adjustInputLength(normalizedLandmarks, expectedLength);
        return _runInference(adjustedLandmarks, workoutName);
      }
      
      return _runInference(normalizedLandmarks, workoutName);
      
    } catch (e) {
      print('❌ Error processing pose landmarks: $e');
      return {
        'success': false,
        'message': 'Processing error: $e',
        'confidence': 0.0,
        'is_correct': false,
        'feedback': 'Error memproses gerakan',
        'form_issues': ['Sistem error, coba ulangi'],
      };
    }
  }
  
  Map<String, dynamic> _runInference(List<double> landmarks, String workoutName) {
    try {
      // Reshape input untuk model
      final input = Float32List.fromList(landmarks);
      
      // Siapkan output buffer berdasarkan output tensor
      final outputTensors = _interpreter!.getOutputTensors();
      if (outputTensors.isEmpty) {
        throw Exception('No output tensors found');
      }
      
      final outputShape = outputTensors[0].shape;
      final outputSize = outputShape.reduce((a, b) => a * b);
      final outputBuffer = Float32List(outputSize);
      
      // Run inference
      _interpreter!.run(input.buffer, outputBuffer.buffer);
      
      // Process output
      final predictions = List<double>.from(outputBuffer);
      
      // Debug predictions
      print('🔍 Raw predictions: $predictions');
      
      // Temukan confidence tertinggi
      double maxConfidence = 0.0;
      int predictedIndex = 0;
      
      for (int i = 0; i < predictions.length; i++) {
        if (predictions[i] > maxConfidence) {
          maxConfidence = predictions[i];
          predictedIndex = i;
        }
      }
      
      // Dapatkan label
      final predictedLabel = predictedIndex < _labels.length 
          ? _labels[predictedIndex] 
          : 'unknown';
      
      // Tentukan apakah form benar
      final isCorrect = _determineIfCorrect(predictedLabel, maxConfidence);
      
      print('🎯 Prediction: label=$predictedLabel, confidence=${maxConfidence.toStringAsFixed(3)}, correct=$isCorrect');
      
      return {
        'success': true,
        'confidence': maxConfidence,
        'is_correct': isCorrect,
        'predicted_label': predictedLabel,
        'feedback': _getFeedback(isCorrect, maxConfidence, workoutName),
        'form_issues': _getFormIssues(isCorrect, workoutName, maxConfidence),
        'raw_predictions': predictions,
      };
    } catch (e) {
      print('❌ Error in inference: $e');
      rethrow;
    }
  }
  
  List<double> _adjustInputLength(List<double> landmarks, int expectedLength) {
    if (landmarks.length == expectedLength) {
      return landmarks;
    }
    
    final adjusted = List<double>.filled(expectedLength, 0.0);
    
    if (landmarks.length > expectedLength) {
      // Truncate
      for (int i = 0; i < expectedLength; i++) {
        adjusted[i] = landmarks[i];
      }
      print('✂️ Input truncated from ${landmarks.length} to $expectedLength');
    } else {
      // Pad with zeros
      for (int i = 0; i < landmarks.length; i++) {
        adjusted[i] = landmarks[i];
      }
      print('➕ Input padded from ${landmarks.length} to $expectedLength');
    }
    
    return adjusted;
  }
  
  bool _determineIfCorrect(String label, double confidence) {
    final lowerLabel = label.toLowerCase();
    
    // Jika label mengandung "correct" atau confidence tinggi
    if (lowerLabel.contains('correct')) {
      return true;
    }
    
    // Jika label mengandung "incorrect" atau confidence rendah
    if (lowerLabel.contains('incorrect')) {
      return false;
    }
    
    // Fallback berdasarkan confidence
    return confidence > 0.7;
  }
  
  String _getFeedback(bool isCorrect, double confidence, String workoutName) {
    if (isCorrect && confidence > 0.9) {
      return 'Form SANGAT BAIK! 💪🔥';
    } else if (isCorrect && confidence > 0.7) {
      return 'Form baik! Lanjutkan 👍';
    } else if (isCorrect) {
      return 'Form cukup baik';
    } else if (confidence > 0.5) {
      return 'Form perlu sedikit perbaikan';
    } else {
      return _getSpecificFeedback(workoutName);
    }
  }
  
  String _getSpecificFeedback(String workoutName) {
    final lowerName = workoutName.toLowerCase();
    
    if (lowerName.contains('push')) {
      return '• Jaga tubuh lurus seperti papan\n• Turunkan dada mendekati lantai\n• Jangan biarkan pinggang turun';
    } else if (lowerName.contains('shoulder')) {
      return '• Jaga punggung lurus\n• Siku jangan terkunci\n• Kontrol gerakan naik-turun';
    } else if (lowerName.contains('row')) {
      return '• Punggung tetap lurus\n• Tarik beban ke dada\n• Kontraksikan punggung';
    } else {
      return '• Perhatikan form yang benar\n• Kontrol gerakan\n• Fokus pada otot target';
    }
  }
  
  List<String> _getFormIssues(bool isCorrect, String workoutName, double confidence) {
    if (isCorrect && confidence > 0.8) {
      return ['Form sempurna! 💯'];
    }
    
    if (isCorrect) {
      return [];
    }
    
    final lowerName = workoutName.toLowerCase();
    final issues = <String>[];
    
    if (lowerName.contains('push')) {
      issues.addAll([
        'Badan tidak lurus',
        'Siku terlalu melebar',
        'Tidak turun cukup rendah',
        'Pinggang turun/naik',
        'Kepala terlalu menunduk',
      ]);
    } else if (lowerName.contains('shoulder')) {
      issues.addAll([
        'Mengunci siku',
        'Tidak menjaga core',
        'Menggunakan momentum',
        'Beban tidak stabil',
        'Punggung melengkung',
      ]);
    } else if (lowerName.contains('row')) {
      issues.addAll([
        'Punggung membulat',
        'Tarik tidak sampai dada',
        'Menggunakan otot lengan',
        'Gerakan tidak terkontrol',
        'Pinggang tidak stabil',
      ]);
    } else {
      issues.add('Form perlu diperbaiki');
    }
    
    // Filter berdasarkan confidence
    if (confidence > 0.6) {
      return issues.take(1).toList();
    } else if (confidence > 0.4) {
      return issues.take(2).toList();
    } else if (confidence > 0.2) {
      return issues.take(3).toList();
    }
    
    return issues.take(4).toList();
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
  
  // Method untuk mendapatkan status model
  Map<String, dynamic> getModelStatus() {
    return {
      'is_initialized': _isInitialized,
      'current_exercise': _currentExercise,
      'labels': _labels,
      'has_scaler': _scalerData.containsKey(_currentExercise),
      'input_shape': getInputShape(),
    };
  }
  
  void dispose() {
    try {
      _interpreter?.close();
      _interpreter = null;
      _isInitialized = false;
      _currentExercise = null;
      print('♻️ ML Service disposed');
    } catch (e) {
      print('⚠️ Error disposing ML Service: $e');
    }
  }
}