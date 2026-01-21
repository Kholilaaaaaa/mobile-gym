// lib/pages/camera.dart - PERBAIKAN SIMPLIFIKASI
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:flutter_application_1/service/local_ml_service.dart';
import 'package:path_provider/path_provider.dart';

class CameraWorkoutPage extends StatefulWidget {
  final String workoutName;
  final String workoutId;
  final String? workoutType;
  final List<String>? targetMuscles;
  final String? difficulty;
  final List<String>? equipment;
  
  const CameraWorkoutPage({
    super.key,
    required this.workoutName,
    required this.workoutId,
    this.workoutType,
    this.targetMuscles,
    this.difficulty,
    this.equipment,
  });

  @override
  State<CameraWorkoutPage> createState() => _CameraWorkoutPageState();
}

class _CameraWorkoutPageState extends State<CameraWorkoutPage> with WidgetsBindingObserver {
  // Camera variables
  CameraController? _controller;
  List<CameraDescription>? _cameras;
  bool _isCameraInitialized = false;
  bool _isLoading = true;
  
  // ML Kit Pose Detection
  late final PoseDetector _poseDetector;
  final LocalMLService _localMLService = LocalMLService();
  
  // Exercise detection
  String _currentExercise = '';
  
  // State variables
  bool _isProcessing = false;
  bool _isRecording = false;
  bool _isModelLoaded = false;
  bool _isPoseDetected = false;
  String _feedback = 'Siap untuk memulai workout...';
  int _repsCount = 0;
  double _confidence = 0.0;
  final List<String> _formIssues = [];
  String _sessionId = '';
  int _totalFrames = 0;
  int _correctFrames = 0;
  DateTime? _sessionStartTime;
  final List<Map<String, dynamic>> _repHistory = [];
  
  // Rep counting state
  int _currentRepCount = 0;
  bool _wasInTopPosition = false;
  bool _wasInBottomPosition = false;
  DateTime? _lastRepTime;
  
  // Stream control
  bool _isDetecting = false;
  bool _isStreamActive = false;
  
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initializeApp();
  }
  
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopImageStream();
    _controller?.dispose();
    _poseDetector.close();
    _localMLService.dispose();
    super.dispose();
  }
  
  Future<void> _initializeApp() async {
    try {
      _initializePoseDetector();
      await _initializeCamera();
      _determineExerciseType();
      await _initializeMLModel();
    } catch (e) {
      debugPrint('Error initializing app: $e');
    }
  }
  
  void _initializePoseDetector() {
    final options = PoseDetectorOptions(
      mode: PoseDetectionMode.stream,
      model: PoseDetectionModel.accurate,
    );
    
    _poseDetector = PoseDetector(options: options);
  }
  
  void _determineExerciseType() {
    final name = widget.workoutName.toLowerCase();
    
    if (name.contains('push up') || name.contains('push-up')) {
      _currentExercise = 'push-up';
    } else if (name.contains('shoulder press')) {
      _currentExercise = 'shoulder press';
    } else if (name.contains('t bar row') || name.contains('t-bar row')) {
      _currentExercise = 't bar row';
    } else {
      _currentExercise = 'push-up';
    }
    
    debugPrint('Detected exercise: $_currentExercise');
  }
  
  Future<void> _initializeMLModel() async {
    try {
      setState(() {
        _isProcessing = true;
        _feedback = 'Loading AI model...';
      });
      
      debugPrint('Initializing ML model for: $_currentExercise');
      
      final success = await _localMLService.initializeModel(_currentExercise);
      
      if (success) {
        setState(() {
          _isModelLoaded = true;
          _feedback = 'Model loaded. Tekan START untuk mulai!';
        });
        debugPrint('ML model initialized successfully');
      } else {
        setState(() {
          _feedback = 'Gagal load model. Coba restart aplikasi';
          _isModelLoaded = false;
        });
      }
    } catch (e) {
      debugPrint('Error initializing ML model: $e');
      setState(() {
        _feedback = 'Error loading AI model';
        _isModelLoaded = false;
      });
    } finally {
      setState(() {
        _isProcessing = false;
      });
    }
  }
  
  Future<void> _initializeCamera() async {
    try {
      _cameras = await availableCameras();
      
      if (_cameras!.isEmpty) {
        throw Exception('No cameras available');
      }
      
      // Pilih kamera belakang
      final backCamera = _cameras!.firstWhere(
        (camera) => camera.lensDirection == CameraLensDirection.back,
        orElse: () => _cameras![0],
      );
      
      _controller = CameraController(
        backCamera,
        ResolutionPreset.medium,
        enableAudio: false,
      );
      
      await _controller!.initialize();
      
      setState(() {
        _isCameraInitialized = true;
        _isLoading = false;
      });
      
      debugPrint('Camera initialized successfully');
      
    } catch (e) {
      debugPrint("Error initializing camera: $e");
      setState(() {
        _isLoading = false;
      });
      
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Failed to initialize camera'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }
  
  InputImage _convertCameraImage(CameraImage image) {
    final WriteBuffer buffer = WriteBuffer();
    for (final plane in image.planes) {
      buffer.putUint8List(plane.bytes);
    }

    final bytes = buffer.done().buffer.asUint8List();

    return InputImage.fromBytes(
      bytes: bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: InputImageRotation.rotation0deg,
        format: InputImageFormat.nv21,
        bytesPerRow: image.planes.first.bytesPerRow,
      ),
    );
  }
  
  List<double> _extractPoseLandmarks(Pose pose) {
    final landmarks = <double>[];
    
    final allLandmarks = pose.landmarks;
    
    for (var type in PoseLandmarkType.values) {
      final landmark = allLandmarks[type];
      if (landmark != null) {
        landmarks.add(landmark.x.toDouble());
        landmarks.add(landmark.y.toDouble());
        landmarks.add(landmark.z?.toDouble() ?? 0.0);
        landmarks.add(landmark.likelihood?.toDouble() ?? 0.0);
      } else {
        landmarks.addAll([0.0, 0.0, 0.0, 0.0]);
      }
    }
    
    return landmarks;
  }
  
  void _updateUIFromResult(Map<String, dynamic> result) {
    final confidence = result['confidence'] ?? 0.0;
    final isCorrect = result['is_correct'] ?? false;
    final feedback = result['feedback'] ?? '';
    final formIssues = List<String>.from(result['form_issues'] ?? []);
    
    setState(() {
      _confidence = confidence;
      _feedback = feedback;
      _formIssues.clear();
      _formIssues.addAll(formIssues);
    });
    
    if (isCorrect && confidence > 0.7) {
      setState(() {
        _correctFrames++;
      });
    }
  }
  
  void _checkForRepCompletion(Pose pose, Map<String, dynamic> result) {
    final confidence = result['confidence'] ?? 0.0;
    final isCorrect = result['is_correct'] ?? false;
    
    if (!isCorrect || confidence <= 0.7) return;
    
    switch (_currentExercise.toLowerCase()) {
      case 'push-up':
      case 'push up':
        _countPushupRep(pose);
        break;
      case 'shoulder press':
        _countShoulderPressRep(pose);
        break;
      case 't bar row':
      case 't-bar row':
        _countTBarRowRep(pose);
        break;
    }
  }
  
  void _countPushupRep(Pose pose) {
    try {
      final leftShoulder = pose.landmarks[PoseLandmarkType.leftShoulder];
      final rightShoulder = pose.landmarks[PoseLandmarkType.rightShoulder];
      final leftWrist = pose.landmarks[PoseLandmarkType.leftWrist];
      final rightWrist = pose.landmarks[PoseLandmarkType.rightWrist];
      
      if (leftShoulder == null || rightShoulder == null) return;
      
      final shoulderY = (leftShoulder.y + rightShoulder.y) / 2;
      
      double? wristY;
      if (leftWrist != null && rightWrist != null) {
        wristY = (leftWrist.y + rightWrist.y) / 2;
      }
      
      if (wristY == null) return;
      
      final distance = (wristY - shoulderY).abs();
      
      if (distance < 0.1 && !_wasInTopPosition) {
        _wasInTopPosition = true;
        _wasInBottomPosition = false;
      } else if (distance > 0.2 && _wasInTopPosition && !_wasInBottomPosition) {
        _wasInBottomPosition = true;
      } else if (distance < 0.1 && _wasInBottomPosition) {
        _completeRep();
      }
    } catch (e) {
      debugPrint('Error counting push-up rep: $e');
    }
  }
  
  void _countShoulderPressRep(Pose pose) {
    final leftWrist = pose.landmarks[PoseLandmarkType.leftWrist];
    final rightWrist = pose.landmarks[PoseLandmarkType.rightWrist];
    final leftShoulder = pose.landmarks[PoseLandmarkType.leftShoulder];
    final rightShoulder = pose.landmarks[PoseLandmarkType.rightShoulder];
    
    if (leftWrist != null && rightWrist != null && leftShoulder != null && rightShoulder != null) {
      final wristsAboveShoulders = leftWrist.y < leftShoulder.y && rightWrist.y < rightShoulder.y;
      
      if (wristsAboveShoulders && !_wasInTopPosition) {
        _wasInTopPosition = true;
      } else if (!wristsAboveShoulders && _wasInTopPosition) {
        _completeRep();
      }
    }
  }
  
  void _countTBarRowRep(Pose pose) {
    final leftElbow = pose.landmarks[PoseLandmarkType.leftElbow];
    final rightElbow = pose.landmarks[PoseLandmarkType.rightElbow];
    final leftShoulder = pose.landmarks[PoseLandmarkType.leftShoulder];
    final rightShoulder = pose.landmarks[PoseLandmarkType.rightShoulder];
    
    if (leftElbow != null && rightElbow != null && leftShoulder != null && rightShoulder != null) {
      final elbowsPulledBack = leftElbow.x > leftShoulder.x && rightElbow.x > rightShoulder.x;
      
      if (elbowsPulledBack && !_wasInTopPosition) {
        _wasInTopPosition = true;
      } else if (!elbowsPulledBack && _wasInTopPosition) {
        _completeRep();
      }
    }
  }
  
  void _completeRep() {
    final now = DateTime.now();
    if (_lastRepTime != null && now.difference(_lastRepTime!) < Duration(seconds: 1)) {
      return;
    }
    
    setState(() {
      _currentRepCount++;
      _repsCount = _currentRepCount;
      _feedback = 'Rep $_currentRepCount selesai! 💪';
    });
    
    _lastRepTime = now;
    
    _repHistory.add({
      'rep_number': _currentRepCount,
      'timestamp': now.millisecondsSinceEpoch,
      'confidence': _confidence,
    });
    
    _wasInTopPosition = false;
    _wasInBottomPosition = false;
  }
  
  Future<void> _startWorkoutSession() async {
    if (_controller == null || !_controller!.value.isInitialized) {
      debugPrint('Camera controller not initialized');
      return;
    }
    
    if (_isStreamActive) {
      debugPrint('Stream already active');
      return;
    }
    
    if (!_isModelLoaded) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Model AI belum siap. Tunggu sebentar...'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }
    
    try {
      setState(() {
        _isRecording = true;
        _repsCount = 0;
        _currentRepCount = 0;
        _totalFrames = 0;
        _correctFrames = 0;
        _sessionStartTime = DateTime.now();
        _sessionId = 'local_${DateTime.now().millisecondsSinceEpoch}';
        _repHistory.clear();
        _feedback = 'Deteksi pose aktif...';
        _wasInTopPosition = false;
        _wasInBottomPosition = false;
        _lastRepTime = null;
      });

      _isStreamActive = true;
      await _controller!.startImageStream((CameraImage image) async {
        if (_isDetecting || !_isRecording) return;
        _isDetecting = true;

        try {
          setState(() {
            _totalFrames++;
          });
          
          final inputImage = _convertCameraImage(image);
          final poses = await _poseDetector.processImage(inputImage);

          if (poses.isNotEmpty) {
            setState(() {
              _isPoseDetected = true;
            });

            final pose = poses.first;
            final landmarks = _extractPoseLandmarks(pose);

            final result = await _localMLService.processPoseLandmarks(
              landmarks: landmarks,
              workoutName: _currentExercise,
            );

            if (result['success'] == true) {
              _updateUIFromResult(result);
              _checkForRepCompletion(pose, result);
            } else {
              setState(() {
                _feedback = 'Pose terdeteksi, analisis form...';
              });
            }
          } else {
            setState(() {
              _isPoseDetected = false;
              _feedback = 'Posisikan tubuh dalam frame kamera';
            });
          }
        } catch (e) {
          debugPrint('Pose error: $e');
          setState(() {
            _feedback = 'Error mendeteksi pose';
          });
        } finally {
          _isDetecting = false;
        }
      });

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Workout dimulai! AI sedang mendeteksi form Anda'),
          backgroundColor: Colors.green,
          duration: Duration(seconds: 2),
        ),
      );
      
    } catch (e) {
      debugPrint('Error starting workout session: $e');
      _isStreamActive = false;
      
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal memulai workout: $e'),
          backgroundColor: Colors.red,
        ),
      );
      
      setState(() {
        _isRecording = false;
      });
    }
  }
  
  Future<void> _stopImageStream() async {
    if (_controller != null && _controller!.value.isStreamingImages) {
      try {
        await _controller!.stopImageStream();
        debugPrint('Image stream stopped');
      } catch (e) {
        debugPrint('Error stopping image stream: $e');
      }
    }
    _isStreamActive = false;
    _isDetecting = false;
  }
  
  Future<void> _endWorkoutSession() async {
    await _stopImageStream();
    
    if (!_isRecording) return;
    
    await _saveWorkoutSummary();
    
    setState(() {
      _isRecording = false;
    });
    
    _showWorkoutSummary();
  }
  
  Future<void> _saveWorkoutSummary() async {
    try {
      final directory = await getApplicationDocumentsDirectory();
      final file = File('${directory.path}/workout_history.json');
      
      List<dynamic> history = [];
      
      if (await file.exists()) {
        final content = await file.readAsString();
        history = jsonDecode(content);
      }
      
      final workoutData = {
        'id': widget.workoutId,
        'name': widget.workoutName,
        'exercise_type': _currentExercise,
        'date': DateTime.now().toIso8601String(),
        'total_reps': _repsCount,
        'total_frames': _totalFrames,
        'correct_frames': _correctFrames,
        'accuracy': _totalFrames > 0 ? (_correctFrames / _totalFrames * 100) : 0.0,
        'duration_seconds': _sessionStartTime != null 
            ? DateTime.now().difference(_sessionStartTime!).inSeconds 
            : 0,
        'average_confidence': _confidence,
        'rep_history': _repHistory,
      };
      
      history.add(workoutData);
      
      await file.writeAsString(jsonEncode(history));
      
      debugPrint('Workout data saved locally');
      
    } catch (e) {
      debugPrint("Error saving workout data: $e");
    }
  }
  
  void _showWorkoutSummary() {
    final accuracy = _totalFrames > 0 ? (_correctFrames / _totalFrames * 100) : 0.0;
    final duration = _sessionStartTime != null 
        ? DateTime.now().difference(_sessionStartTime!).inSeconds 
        : 0;
    
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Workout Selesai! 🎉'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(widget.workoutName, 
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
              const SizedBox(height: 16),
              _buildSummaryRow('Total Reps:', '$_repsCount'),
              _buildSummaryRow('Durasi:', '$duration detik'),
              _buildSummaryRow('Akurasi:', '${accuracy.toStringAsFixed(1)}%'),
              _buildSummaryRow('Frame Diproses:', '$_totalFrames'),
              const SizedBox(height: 16),
              if (_formIssues.isNotEmpty) ...[
                const Text('Saran Perbaikan:', 
                  style: TextStyle(fontWeight: FontWeight.bold)),
                ..._formIssues.map((issue) => 
                  Padding(
                    padding: const EdgeInsets.only(top: 4, left: 8),
                    child: Text('• $issue', style: const TextStyle(fontSize: 12)),
                  )
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('TUTUP'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(context);
              setState(() {
                _resetState();
              });
            },
            child: const Text('MULAI LAGI'),
          ),
        ],
      ),
    );
  }
  
  void _resetState() {
    _isProcessing = false;
    _isRecording = false;
    _isModelLoaded = true; // Tetap true karena model sudah loaded
    _isPoseDetected = false;
    _feedback = 'Siap untuk memulai workout...';
    _repsCount = 0;
    _currentRepCount = 0;
    _confidence = 0.0;
    _formIssues.clear();
    _sessionId = '';
    _totalFrames = 0;
    _correctFrames = 0;
    _sessionStartTime = null;
    _repHistory.clear();
    _wasInTopPosition = false;
    _wasInBottomPosition = false;
    _lastRepTime = null;
  }
  
  Widget _buildSummaryRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontWeight: FontWeight.w500)),
          Text(value, style: const TextStyle(fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }
  
  void _toggleWorkout() async {
    if (!_isRecording) {
      if (!_isModelLoaded) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Model AI belum siap. Tunggu sebentar...'),
            backgroundColor: Colors.orange,
          ),
        );
        return;
      }
      
      await _startWorkoutSession();
    } else {
      await _endWorkoutSession();
    }
  }
  
  Widget _buildCameraPreview() {
    if (!_isCameraInitialized || _controller == null) {
      return Container(
        color: Colors.black,
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const CircularProgressIndicator(color: Colors.green),
              const SizedBox(height: 20),
              const Text(
                'Initializing camera...',
                style: TextStyle(color: Colors.white),
              ),
            ],
          ),
        ),
      );
    }
    
    return Stack(
      fit: StackFit.expand,
      children: [
        CameraPreview(_controller!),
        
        if (_isPoseDetected)
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                border: Border.all(
                  color: Colors.green,
                  width: 3,
                ),
              ),
            ),
          ),
        
        Positioned(
          top: 20,
          left: 0,
          right: 0,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withOpacity(0.8),
                  Colors.transparent,
                ],
              ),
            ),
            child: Column(
              children: [
                Text(
                  widget.workoutName,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    shadows: [
                      Shadow(blurRadius: 10, color: Colors.black),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _currentExercise.replaceAll('_', ' ').toUpperCase(),
                  style: TextStyle(
                    color: _isPoseDetected ? Colors.green : Colors.yellow,
                    fontSize: 14,
                    shadows: const [
                      Shadow(blurRadius: 5, color: Colors.black),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _feedback,
                  style: TextStyle(
                    color: _confidence > 0.7 ? Colors.green : 
                           _confidence > 0.4 ? Colors.yellow : Colors.red,
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                    shadows: const [
                      Shadow(blurRadius: 10, color: Colors.black),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        
        Positioned(
          top: 100,
          right: 20,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.7),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: _repsCount > 0 ? Colors.green : Colors.grey,
                width: 2,
              ),
            ),
            child: Column(
              children: [
                const Text(
                  'REPS',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '$_repsCount',
                  style: TextStyle(
                    color: _repsCount > 0 ? Colors.green : Colors.grey,
                    fontSize: 48,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _formatDuration(_sessionStartTime != null 
                      ? DateTime.now().difference(_sessionStartTime!).inSeconds 
                      : 0),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                  ),
                ),
              ],
            ),
          ),
        ),
        
        Positioned(
          bottom: 120,
          left: 20,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.6),
              borderRadius: BorderRadius.circular(15),
            ),
            child: Row(
              children: [
                Icon(
                  _confidence > 0.7 ? Icons.check_circle : 
                  _confidence > 0.4 ? Icons.warning : Icons.error,
                  color: _confidence > 0.7 ? Colors.green : 
                         _confidence > 0.4 ? Colors.yellow : Colors.red,
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Confidence',
                      style: TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                    Text(
                      '${(_confidence * 100).toStringAsFixed(0)}%',
                      style: TextStyle(
                        color: _confidence > 0.7 ? Colors.green : 
                               _confidence > 0.4 ? Colors.yellow : Colors.red,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        
        Positioned(
          bottom: 180,
          left: 20,
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: _isModelLoaded ? Colors.green.withOpacity(0.7) 
                     : Colors.orange.withOpacity(0.7),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Icon(
                  _isModelLoaded ? Icons.verified : Icons.error,
                  color: Colors.white,
                  size: 16,
                ),
                const SizedBox(width: 4),
                Text(
                  _isModelLoaded ? 'AI Ready' : 'AI Loading',
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
        
        if (!_isRecording && !_isProcessing)
          Positioned.fill(
            child: Container(
              color: Colors.black.withOpacity(0.85),
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.9),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: Colors.green, width: 2),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.green.withOpacity(0.3),
                              blurRadius: 20,
                              spreadRadius: 5,
                            ),
                          ],
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.fitness_center,
                              color: _isModelLoaded ? Colors.green : Colors.orange,
                              size: 64,
                            ),
                            const SizedBox(height: 20),
                            const Text(
                              'AI FORM DETECTION',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 24,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 2,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              _currentExercise.replaceAll('_', ' ').toUpperCase(),
                              style: const TextStyle(
                                color: Colors.green,
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 16),
                            
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: _isModelLoaded 
                                  ? Colors.green.withOpacity(0.2)
                                  : Colors.orange.withOpacity(0.2),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: _isModelLoaded 
                                    ? Colors.green 
                                    : Colors.orange,
                                ),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    _isModelLoaded 
                                      ? Icons.check_circle 
                                      : Icons.downloading,
                                    color: _isModelLoaded 
                                      ? Colors.green 
                                      : Colors.orange,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    _isModelLoaded
                                      ? 'Model AI siap digunakan'
                                      : 'Memuat model AI...',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            
                            const SizedBox(height: 20),
                            Text(
                              _getInstructionsForExercise(),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 16,
                                height: 1.5,
                              ),
                            ),
                            const SizedBox(height: 20),
                            
                            ElevatedButton.icon(
                              onPressed: _isModelLoaded ? _toggleWorkout : null,
                              icon: const Icon(Icons.play_arrow),
                              label: const Text('MULAI WORKOUT'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _isModelLoaded 
                                  ? Colors.green 
                                  : Colors.grey,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 32,
                                  vertical: 16,
                                ),
                                textStyle: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(15),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
  
  String _getInstructionsForExercise() {
    switch (_currentExercise.toLowerCase()) {
      case 'push-up':
        return '1. Mulai dengan posisi plank\n2. Turunkan tubuh hingga dada mendekati lantai\n3. Dorong kembali ke posisi awal\n4. Jaga tubuh tetap lurus seperti papan';
      case 'shoulder press':
        return '1. Pegang beban setinggi bahu\n2. Dorong ke atas hingga lengan lurus\n3. Turunkan dengan terkendali\n4. Jaga punggung lurus dan core aktif';
      case 't bar row':
        return '1. Tekuk pinggang dengan punggung lurus\n2. Tarik beban ke arah dada\n3. Tekan tulang belikat bersama\n4. Turunkan dengan kontrol penuh';
      default:
        return '1. Ikuti form yang benar\n2. Pertahankan pernapasan terkontrol\n3. Fokus pada kontraksi otot\n4. Hindari menggunakan momentum';
    }
  }
  
  String _formatDuration(int seconds) {
    final minutes = (seconds / 60).floor();
    final remainingSeconds = seconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${remainingSeconds.toString().padLeft(2, '0')}';
  }
  
  Widget _buildControlButton({
    required IconData icon,
    required String label,
    required Color color,
    required bool enabled,
    required VoidCallback onPressed,
  }) {
    return Column(
      children: [
        Container(
          decoration: BoxDecoration(
            color: enabled ? color.withOpacity(0.2) : Colors.grey.withOpacity(0.2),
            borderRadius: BorderRadius.circular(15),
            border: Border.all(
              color: enabled ? color : Colors.grey,
              width: 2,
            ),
          ),
          child: IconButton(
            onPressed: enabled ? onPressed : null,
            icon: Icon(icon, size: 32),
            color: enabled ? color : Colors.grey,
            disabledColor: Colors.grey,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          style: TextStyle(
            color: enabled ? color : Colors.grey,
            fontSize: 12,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }
  
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Colors.black, Colors.black87],
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.green.withOpacity(0.3),
                    blurRadius: 10,
                    spreadRadius: 2,
                  ),
                ],
              ),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () {
                      _endWorkoutSession();
                      Navigator.pop(context);
                    },
                    icon: const Icon(Icons.arrow_back, color: Colors.white),
                  ),
                  Expanded(
                    child: Center(
                      child: Column(
                        children: [
                          const Text(
                            'AI Workout Coach',
                            style: TextStyle(
                              color: Colors.green,
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 1,
                            ),
                          ),
                          Text(
                            _isModelLoaded ? 'READY' : 'LOADING MODEL',
                            style: TextStyle(
                              color: _isModelLoaded ? Colors.green : Colors.orange,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 48),
                ],
              ),
            ),
            
            Expanded(
              child: _isLoading
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const CircularProgressIndicator(color: Colors.green),
                          const SizedBox(height: 20),
                          Text(
                            _isModelLoaded
                              ? 'Camera ready'
                              : 'Loading AI model...',
                            style: const TextStyle(color: Colors.white, fontSize: 16),
                          ),
                        ],
                      ),
                    )
                  : _buildCameraPreview(),
            ),
            
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.9),
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(25),
                  topRight: Radius.circular(25),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.green.withOpacity(0.2),
                    blurRadius: 10,
                    spreadRadius: 5,
                  ),
                ],
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _buildControlButton(
                    icon: _isRecording ? Icons.stop : Icons.play_arrow,
                    label: _isRecording ? 'STOP' : 'START',
                    color: _isRecording ? Colors.red : Colors.green,
                    enabled: _isModelLoaded,
                    onPressed: _toggleWorkout,
                  ),
                  
                  _buildControlButton(
                    icon: Icons.replay,
                    label: 'RESET',
                    color: Colors.orange,
                    enabled: !_isRecording,
                    onPressed: () {
                      _stopImageStream();
                      setState(() {
                        _resetState();
                      });
                    },
                  ),
                  
                  _buildControlButton(
                    icon: Icons.exit_to_app,
                    label: 'EXIT',
                    color: Colors.grey,
                    enabled: true,
                    onPressed: () {
                      _endWorkoutSession();
                      Navigator.pop(context);
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}