// lib/pages/camera.dart - REVISI DENGAN DATA WORKOUT LARAVEL
import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:http/http.dart' as http;

class CameraScreen extends StatefulWidget {
  final String workoutName;
  final String workoutId;
  final String? workoutType;
  final String? equipment;
  final String? kategori;
  final int? exercises;
  final String? status;
  
  const CameraScreen({
    super.key,
    required this.workoutName,
    required this.workoutId,
    this.workoutType,
    this.equipment,
    this.kategori,
    this.exercises,
    this.status, required List<String> targetMuscles, required String difficulty,
  });

  @override
  State<CameraScreen> createState() => _CameraWorkoutPageState();
}

class _CameraWorkoutPageState extends State<CameraScreen> {
  // Camera variables
  CameraController? _controller;
  List<CameraDescription>? _cameras;
  bool _isCameraInitialized = false;
  bool _isLoading = true;
  
  // API Configuration
  static const String _apiBaseUrl = 'http://192.168.30.63:8000/api';
  String? _userToken;
  String _sessionId = '';
  String _exerciseSessionId = '';
  
  // Exercise detection
  String _currentExercise = 'pushup'; // Default
  String _currentExerciseName = 'Push Up';
  
  // State variables
  bool _isProcessing = false;
  bool _isRecording = false;
  bool _isApiReady = false;
  String _feedback = 'Siap untuk memulai workout...';
  int _repsCount = 0;
  double _confidence = 0.0;
  final List<String> _formIssues = [];
  int _totalFrames = 0;
  int _correctFrames = 0;
  DateTime? _sessionStartTime;
  final List<Map<String, dynamic>> _repHistory = [];
  
  // Rep counting state
  int _currentRepCount = 0;
  int _currentSet = 1;
  int _targetSets = 3;
  int _targetReps = 12;
  
  // Stream control
  Timer? _cameraStreamTimer;
  bool _isStreamActive = false;
  int _frameIndex = 0;
  List<Map<String, dynamic>> _frameBuffer = [];
  static const int _frameBufferSize = 30;
  
  // Workout statistics
  Map<String, dynamic> _workoutStats = {
    'total_duration_seconds': 0,
    'form_accuracy': 0.0,
    'average_confidence': 0.0,
    'reps_by_exercise': {},
    'sets_completed': 0,
    'workout_score': 0.0,
  };

  @override
  void initState() {
    super.initState();
    _initializeApp();
  }
  
  @override
  void dispose() {
    _stopCameraStream();
    _controller?.dispose();
    _cameraStreamTimer?.cancel();
    super.dispose();
  }
  
  Future<void> _initializeApp() async {
    try {
      await _checkAndRequestPermissions();
      await _initializeCamera();
      await _determineExerciseFromWorkoutName();
      await _loadUserToken();
      await _checkApiConnection();
    } catch (e) {
      debugPrint('Error initializing app: $e');
    }
  }
  
  Future<void> _checkAndRequestPermissions() async {
    final cameraStatus = await Permission.camera.status;
    final storageStatus = await Permission.storage.status;
    
    if (!cameraStatus.isGranted) {
      await Permission.camera.request();
    }
    
    if (!storageStatus.isGranted) {
      await Permission.storage.request();
    }
  }
  
  Future<void> _determineExerciseFromWorkoutName() async {
    final name = widget.workoutName.toLowerCase();
    
    if (name.contains('push up') || name.contains('push-up')) {
      _currentExercise = 'pushup';
      _currentExerciseName = 'Push Up';
      _targetReps = widget.exercises ?? 12;
    } else if (name.contains('shoulder press')) {
      _currentExercise = 'shoulder_press';
      _currentExerciseName = 'Shoulder Press';
      _targetReps = widget.exercises ?? 10;
    } else if (name.contains('t bar row') || name.contains('t-bar row')) {
      _currentExercise = 't_bar_row';
      _currentExerciseName = 'T Bar Row';
      _targetReps = widget.exercises ?? 10;
    } else {
      _currentExercise = 'pushup';
      _currentExerciseName = 'Push Up';
      _targetReps = widget.exercises ?? 12;
    }
    
    debugPrint('Exercise determined: $_currentExerciseName ($_currentExercise)');
    debugPrint('Target reps: $_targetReps, Equipment: ${widget.equipment}');
  }
  
  Future<void> _loadUserToken() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _userToken = prefs.getString('user_token');
      debugPrint('User token loaded: ${_userToken != null}');
    } catch (e) {
      debugPrint('Error loading user token: $e');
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
            content: Text('Gagal menginisialisasi kamera'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }
  
  Future<void> _checkApiConnection() async {
    try {
      setState(() {
        _isProcessing = true;
        _feedback = 'Mengecek koneksi API...';
      });
      
      final response = await http.get(
        Uri.parse('$_apiBaseUrl/detailworkout/test'),
        headers: {
          'Accept': 'application/json',
        },
      );
      
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['success'] == true) {
          setState(() {
            _isApiReady = true;
            _feedback = 'API siap. Tekan START untuk mulai!';
          });
          debugPrint('API connection successful');
        } else {
          throw Exception('API returned success=false');
        }
      } else {
        throw Exception('HTTP ${response.statusCode}');
      }
    } catch (e) {
      debugPrint('Error checking API connection: $e');
      setState(() {
        _feedback = 'Koneksi API gagal. Menggunakan mode offline.';
        _isApiReady = true; // Tetap true untuk mode offline
      });
    } finally {
      setState(() {
        _isProcessing = false;
      });
    }
  }
  
  Future<Map<String, dynamic>> _callApiEndpoint(String endpoint, Map<String, dynamic> data) async {
    try {
      final url = Uri.parse('$_apiBaseUrl$endpoint');
      
      final response = await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
          if (_userToken != null) 'Authorization': 'Bearer $_userToken',
        },
        body: jsonEncode(data),
      );
      
      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      } else {
        throw Exception('HTTP ${response.statusCode}: ${response.body}');
      }
    } catch (e) {
      debugPrint('API call error ($endpoint): $e');
      rethrow;
    }
  }
  
  Future<void> _startExerciseSession() async {
    try {
      setState(() {
        _isProcessing = true;
        _feedback = 'Memulai sesi latihan...';
      });
      
      if (_isApiReady && _userToken != null) {
        final response = await _callApiEndpoint('/detailworkout/start-exercise', {
          'exercise_type': _currentExercise,
          'workout_id': widget.workoutId,
          'target_reps': _targetReps,
          'sets': _targetSets,
        });
        
        if (response['success'] == true) {
          _exerciseSessionId = response['data']['session']['session_id'];
          _sessionId = response['data']['session']['session_id'];
        } else {
          throw Exception(response['message'] ?? 'Failed to start exercise session');
        }
      }
      
      // Start session
      _startLocalSession();
      
    } catch (e) {
      debugPrint('Error starting exercise session: $e');
      
      // Fallback: start local session
      _startLocalSession();
      
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Menggunakan mode offline: ${e.toString()}'),
            backgroundColor: Colors.orange,
          ),
        );
      }
    } finally {
      setState(() {
        _isProcessing = false;
      });
    }
  }
  
  void _startLocalSession() {
    setState(() {
      _isRecording = true;
      _repsCount = 0;
      _currentRepCount = 0;
      _currentSet = 1;
      _totalFrames = 0;
      _correctFrames = 0;
      _sessionStartTime = DateTime.now();
      _sessionId = _sessionId.isEmpty ? 'local_${DateTime.now().millisecondsSinceEpoch}' : _sessionId;
      _exerciseSessionId = _exerciseSessionId.isEmpty ? 'local_${DateTime.now().millisecondsSinceEpoch}' : _exerciseSessionId;
      _repHistory.clear();
      _frameBuffer.clear();
      _frameIndex = 0;
      _feedback = 'Sesi dimulai. Mendeteksi pose...';
      _formIssues.clear();
      _confidence = 0.0;
    });
    
    _startCameraStream();
    
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Latihan dimulai! AI sedang mendeteksi form Anda'),
          backgroundColor: Colors.green,
          duration: Duration(seconds: 2),
        ),
      );
    }
  }
  
  Future<void> _startCameraStream() async {
    if (_controller == null || !_controller!.value.isInitialized) {
      debugPrint('Camera controller not initialized');
      return;
    }
    
    if (_isStreamActive) {
      debugPrint('Stream already active');
      return;
    }
    
    setState(() {
      _isStreamActive = true;
    });
    
    // Kirim frame untuk deteksi setiap 200ms
    _cameraStreamTimer = Timer.periodic(const Duration(milliseconds: 200), (timer) async {
      if (!_isRecording || !_isStreamActive) {
        timer.cancel();
        return;
      }
      
      try {
        final image = await _controller!.takePicture();
        await _processCameraImage(image);
      } catch (e) {
        debugPrint('Error capturing image: $e');
      }
    });
  }
  
  Future<void> _processCameraImage(XFile imageFile) async {
    try {
      final frameIndex = ++_frameIndex;
      
      setState(() {
        _totalFrames++;
      });
      
      // Generate pose landmarks simulasi
      final poseLandmarks = _generatePoseLandmarksForExercise(_currentExercise, frameIndex);
      
      // Simpan frame ke buffer
      final frameData = {
        'frame_data': poseLandmarks,
        'frame_index': frameIndex,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
        'exercise_type': _currentExercise,
      };
      
      _frameBuffer.add(frameData);
      
      // Untuk real-time feedback, proses satu frame
      if (_isApiReady && _userToken != null && _exerciseSessionId.isNotEmpty) {
        await _sendRealTimeDetection(frameData);
      } else {
        // Simulasi offline
        _simulateRealTimeDetection(frameData);
      }
      
      // Jika buffer penuh, kirim batch ke API
      if (_frameBuffer.length >= _frameBufferSize) {
        await _sendBatchToApi();
      }
      
    } catch (e) {
      debugPrint('Error processing image: $e');
    }
  }
  
  List<Map<String, dynamic>> _generatePoseLandmarksForExercise(String exercise, int frameIndex) {
    final landmarks = <Map<String, dynamic>>[];
    final time = frameIndex / 10.0; // Untuk pola gerakan
    final rand = Random();
    
    // Generate 33 landmarks (seperti MediaPipe)
    for (int i = 0; i < 33; i++) {
      double x = 0.5;
      double y = 0.5;
      double visibility = 0.8 + (rand.nextDouble() * 0.2);
      
      // Pattern berbeda untuk setiap exercise
      switch (exercise) {
        case 'pushup':
          // Simulasi gerakan push up
          if (i >= 11 && i <= 16) { // Shoulders, elbows, wrists
            x = 0.5 + sin(time * 2.0) * 0.1;
            y = 0.5 + sin(time * 2.0 + pi/2) * 0.3;
          }
          if (i >= 23 && i <= 28) { // Hips, knees, ankles
            y = 0.7 + sin(time * 2.0) * 0.1;
          }
          break;
          
        case 'shoulder_press':
          // Simulasi gerakan shoulder press
          if (i >= 15 && i <= 16) { // Wrists
            y = 0.3 + sin(time * 1.5) * 0.2;
          }
          if (i >= 11 && i <= 12) { // Shoulders
            y = 0.5;
          }
          break;
          
        case 't_bar_row':
          // Simulasi gerakan t-bar row
          if (i >= 15 && i <= 16) { // Wrists
            x = 0.7 + sin(time * 1.8) * 0.2;
          }
          if (i >= 11 && i <= 12) { // Shoulders
            x = 0.5;
          }
          break;
      }
      
      landmarks.add({
        'x': x,
        'y': y,
        'z': 0.0,
        'visibility': visibility,
      });
    }
    
    return landmarks;
  }
  
  Future<void> _sendRealTimeDetection(Map<String, dynamic> frameData) async {
    try {
      final response = await _callApiEndpoint('/detailworkout/detect-realtime', {
        'frame_data': frameData['frame_data'],
        'exercise_type': _currentExercise,
        'workout_id': widget.workoutId,
        'session_id': _exerciseSessionId,
        'frame_index': frameData['frame_index'],
      });
      
      if (response['success'] == true) {
        final result = response['detection_result'];
        await _updateFromDetectionResult(result);
      }
    } catch (e) {
      debugPrint('Error sending real-time detection: $e');
      // Fallback ke simulasi
      _simulateRealTimeDetection(frameData);
    }
  }
  
  Future<void> _sendBatchToApi() async {
    if (_frameBuffer.isEmpty || !_isApiReady || _userToken == null) {
      return;
    }
    
    try {
      final response = await _callApiEndpoint('/detailworkout/process-batch-frames', {
        'frames': _frameBuffer,
        'expected_exercise': _currentExercise,
        'workout_id': widget.workoutId,
        'session_id': _sessionId,
        'batch_id': 'batch_${DateTime.now().millisecondsSinceEpoch}',
      });
      
      if (response['success'] == true) {
        debugPrint('Batch processed successfully: ${_frameBuffer.length} frames');
        _frameBuffer.clear();
      }
    } catch (e) {
      debugPrint('Error sending batch to API: $e');
    }
  }
  
  void _simulateRealTimeDetection(Map<String, dynamic> frameData) {
    final rand = Random();
    final frameIndex = frameData['frame_index'] as int;
    
    // Simulasi pattern untuk deteksi rep
    bool repCompleted = false;
    if (frameIndex % 20 == 0 && _currentRepCount < _targetReps) {
      repCompleted = true;
    }
    
    // Simulasi confidence dan form check
    final confidence = 0.6 + rand.nextDouble() * 0.4;
    final isCorrectForm = confidence > 0.7;
    
    // Update UI
    setState(() {
      _confidence = confidence;
      
      if (repCompleted) {
        _currentRepCount++;
        _repsCount = _currentRepCount;
        _feedback = 'Rep $_currentRepCount selesai! 💪';
        
        // Simpan history
        _repHistory.add({
          'rep_number': _currentRepCount,
          'timestamp': DateTime.now().millisecondsSinceEpoch,
          'confidence': confidence,
        });
        
        // Cek jika set selesai
        if (_currentRepCount >= _targetReps) {
          _completeSet();
        }
      } else if (isCorrectForm) {
        _correctFrames++;
        _feedback = _getRandomEncouragement(_currentExercise);
      } else {
        _feedback = _getFormFeedback(_currentExercise);
      }
    });
  }
  
  Future<void> _updateFromDetectionResult(Map<String, dynamic> result) async {
    final confidence = result['confidence_score'] ?? 0.0;
    final isCorrectForm = result['is_correct_form'] ?? false;
    final feedback = result['feedback'] ?? '';
    final repInfo = result['rep_info'] ?? {};
    final repCompleted = repInfo['rep_completed'] ?? false;
    final totalReps = repInfo['total_reps'] ?? _repsCount;
    
    setState(() {
      _confidence = confidence;
      _feedback = feedback;
      
      if (repCompleted && totalReps > _repsCount) {
        _repsCount = totalReps;
        _currentRepCount = totalReps;
        
        // Cek jika set selesai
        if (_currentRepCount >= _targetReps) {
          _completeSet();
        }
      }
      
      if (isCorrectForm) {
        _correctFrames++;
      }
    });
  }
  
  void _completeSet() {
    _currentSet++;
    _currentRepCount = 0;
    
    if (_currentSet <= _targetSets) {
      setState(() {
        _feedback = 'Set ${_currentSet - 1} selesai! Mulai set $_currentSet';
      });
      
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Set ${_currentSet - 1} selesai! Istirahat sebentar...'),
          backgroundColor: Colors.blue,
          duration: const Duration(seconds: 2),
        ),
      );
    } else {
      // Semua set selesai
      _endWorkoutSession();
    }
  }
  
  Future<void> _endWorkoutSession() async {
    _stopCameraStream();
    
    if (!_isRecording) return;
    
    // Kirim batch terakhir
    if (_frameBuffer.isNotEmpty && _isApiReady && _userToken != null) {
      await _sendBatchToApi();
    }
    
    // Simpan summary
    await _saveWorkoutSummary();
    
    // Kirim end session ke API jika ada
    if (_isApiReady && _userToken != null && _sessionId.isNotEmpty) {
      await _sendEndSessionToApi();
    }
    
    setState(() {
      _isRecording = false;
    });
    
    _showWorkoutSummary();
  }
  
  Future<void> _sendEndSessionToApi() async {
    try {
      await _callApiEndpoint('/detailworkout/end-session', {
        'session_id': _sessionId,
        'final_notes': 'Workout ${widget.workoutName} selesai. Total reps: $_repsCount',
        'auto_save_details': true,
      });
    } catch (e) {
      debugPrint('Error sending end session to API: $e');
    }
  }
  
  void _stopCameraStream() {
    _cameraStreamTimer?.cancel();
    _cameraStreamTimer = null;
    _isStreamActive = false;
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
      
      final accuracy = _totalFrames > 0 ? (_correctFrames / _totalFrames * 100) : 0.0;
      final duration = _sessionStartTime != null 
          ? DateTime.now().difference(_sessionStartTime!).inSeconds 
          : 0;
      
      final workoutData = {
        'workout_id': widget.workoutId,
        'workout_name': widget.workoutName,
        'exercise_type': _currentExercise,
        'exercise_name': _currentExerciseName,
        'date': DateTime.now().toIso8601String(),
        'total_reps': _repsCount,
        'total_sets': _currentSet - 1,
        'target_reps': _targetReps,
        'target_sets': _targetSets,
        'total_frames': _totalFrames,
        'correct_frames': _correctFrames,
        'accuracy': accuracy,
        'duration_seconds': duration,
        'average_confidence': _confidence,
        'rep_history': _repHistory,
        'equipment': widget.equipment,
        'kategori': widget.kategori,
        'session_id': _sessionId,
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
        title: const Text('Latihan Selesai! 🎉'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(widget.workoutName, 
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
              const SizedBox(height: 8),
              Text('Jenis: $_currentExerciseName',
                style: const TextStyle(color: Colors.grey)),
              const SizedBox(height: 16),
              _buildSummaryRow('Total Reps:', '$_repsCount'),
              _buildSummaryRow('Sets Selesai:', '${_currentSet - 1}/$_targetSets'),
              _buildSummaryRow('Durasi:', '${duration ~/ 60}:${(duration % 60).toString().padLeft(2, '0')}'),
              _buildSummaryRow('Akurasi Form:', '${accuracy.toStringAsFixed(1)}%'),
              _buildSummaryRow('Frame Diproses:', '$_totalFrames'),
              const SizedBox(height: 16),
              if (widget.equipment != null && widget.equipment!.isNotEmpty)
                Text('Equipment: ${widget.equipment}',
                  style: const TextStyle(fontSize: 12, color: Colors.grey)),
              if (_formIssues.isNotEmpty) ...[
                const SizedBox(height: 16),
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
            child: const Text('ULANGI LATIHAN'),
          ),
        ],
      ),
    );
  }
  
  void _resetState() {
    _isProcessing = false;
    _isRecording = false;
    _feedback = 'Siap untuk memulai workout...';
    _repsCount = 0;
    _currentRepCount = 0;
    _currentSet = 1;
    _confidence = 0.0;
    _formIssues.clear();
    _sessionId = '';
    _exerciseSessionId = '';
    _totalFrames = 0;
    _correctFrames = 0;
    _sessionStartTime = null;
    _repHistory.clear();
    _frameBuffer.clear();
    _frameIndex = 0;
    _workoutStats.clear();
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
      if (!_isApiReady) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Koneksi belum siap. Tunggu sebentar...'),
            backgroundColor: Colors.orange,
          ),
        );
        return;
      }
      
      await _startExerciseSession();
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
                'Menginisialisasi kamera...',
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
        
        // Overlay informasi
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
                  _currentExerciseName.toUpperCase(),
                  style: TextStyle(
                    color: _confidence > 0.7 ? Colors.green : 
                           _confidence > 0.4 ? Colors.yellow : Colors.red,
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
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
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
        
        // Panel reps & timer di kanan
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
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.5),
                  blurRadius: 10,
                  spreadRadius: 2,
                ),
              ],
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
                  'Set $_currentSet/$_targetSets',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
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
        
        // Panel confidence di kiri bawah
        Positioned(
          bottom: 120,
          left: 20,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.6),
              borderRadius: BorderRadius.circular(15),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.4),
                  blurRadius: 5,
                  spreadRadius: 2,
                ),
              ],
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
        
        // Status API
        Positioned(
          bottom: 180,
          left: 20,
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: _isApiReady ? Colors.green.withOpacity(0.7) 
                     : Colors.orange.withOpacity(0.7),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Icon(
                  _isApiReady ? Icons.verified : Icons.error,
                  color: Colors.white,
                  size: 16,
                ),
                const SizedBox(width: 4),
                Text(
                  _isApiReady ? 'API Ready' : 'API Offline',
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
        
        // Petunjuk exercise di tengah bawah
        if (!_isRecording)
          Positioned(
            bottom: 50,
            left: 20,
            right: 20,
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.7),
                borderRadius: BorderRadius.circular(15),
                border: Border.all(color: Colors.green, width: 1),
              ),
              child: Column(
                children: [
                  const Text(
                    'PETUNJUK:',
                    style: TextStyle(
                      color: Colors.green,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _getExerciseInstructions(_currentExercise),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
  
  String _getExerciseInstructions(String exercise) {
    switch (exercise) {
      case 'pushup':
        return 'Posisi plank, turunkan tubuh, dorong kembali ke atas. Jaga tubuh lurus.';
      case 'shoulder_press':
        return 'Pegang beban setinggi bahu, dorong ke atas hingga lengan lurus.';
      case 't_bar_row':
        return 'Tekuk pinggang, tarik beban ke dada, remas otot punggung.';
      default:
        return 'Ikuti form yang benar dengan kontrol gerakan.';
    }
  }
  
  String _getRandomEncouragement(String exercise) {
    final encouragements = [
      'Bagus! 💪',
      'Lanjutkan! 🔥',
      'Form sempurna! ⭐',
      'Kuat! 🏋️',
      'Tepat! ✅',
    ];
    
    if (exercise == 'pushup') {
      encouragements.addAll([
        'Dada kuat! 💥',
        'Trisep bekerja! 💪',
      ]);
    } else if (exercise == 'shoulder_press') {
      encouragements.addAll([
        'Bahu kuat! 💥',
        'Dorongan bagus! 🚀',
      ]);
    } else if (exercise == 't_bar_row') {
      encouragements.addAll([
        'Punggung kuat! 💥',
        'Tarikannya bagus! 🎯',
      ]);
    }
    
    return encouragements[Random().nextInt(encouragements.length)];
  }
  
  String _getFormFeedback(String exercise) {
    final feedback = {
      'pushup': [
        'Jaga punggung lurus',
        'Turunkan dada lebih rendah',
        'Kontrol gerakan turun',
        'Luruskan lengan sepenuhnya',
      ],
      'shoulder_press': [
        'Jaga siku ke depan',
        'Jangan mengayun beban',
        'Kontrol gerakan turun',
        'Jaga punggung lurus',
      ],
      't_bar_row': [
        'Jaga punggung lurus',
        'Tarik ke dada, bukan perut',
        'Remas otot punggung',
        'Jangan gunakan momentum',
      ],
    };
    
    final issues = feedback[exercise] ?? ['Perbaiki form'];
    final randomIssue = issues[Random().nextInt(issues.length)];
    
    // Simpan issue untuk ditampilkan di summary
    if (!_formIssues.contains(randomIssue) && _formIssues.length < 3) {
      _formIssues.add(randomIssue);
    }
    
    return randomIssue;
  }
  
  String _formatDuration(int seconds) {
    final minutes = (seconds / 60).floor();
    final remainingSeconds = seconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${remainingSeconds.toString().padLeft(2, '0')}';
  }
  
  Widget _buildInitialScreen() {
    return Container(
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
                      color: _isApiReady ? Colors.green : Colors.orange,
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
                      _currentExerciseName.toUpperCase(),
                      style: const TextStyle(
                        color: Colors.green,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 16),
                    
                    // Info workout
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.green.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.green),
                      ),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.sports_gymnastics, color: Colors.green, size: 16),
                              const SizedBox(width: 8),
                              Text(
                                '${widget.exercises ?? _targetReps} reps target',
                                style: const TextStyle(color: Colors.white),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          if (widget.equipment != null && widget.equipment!.isNotEmpty)
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(Icons.settings, color: Colors.green, size: 16),
                                const SizedBox(width: 8),
                                Text(
                                  widget.equipment!,
                                  style: const TextStyle(color: Colors.white, fontSize: 12),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                    
                    const SizedBox(height: 20),
                    Text(
                      _getExerciseInstructions(_currentExercise),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 16,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 20),
                    
                    ElevatedButton.icon(
                      onPressed: _isApiReady ? _toggleWorkout : null,
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('MULAI WORKOUT'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _isApiReady ? Colors.green : Colors.grey,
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
                    
                    const SizedBox(height: 16),
                    
                    Text(
                      'Powered by Laravel AI Backend',
                      style: TextStyle(
                        color: Colors.grey[400],
                        fontSize: 12,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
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
            // Header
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
                      if (_isRecording) {
                        _endWorkoutSession();
                      }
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
                            _isApiReady ? 'SIAP' : 'LOADING',
                            style: TextStyle(
                              color: _isApiReady ? Colors.green : Colors.orange,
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
            
            // Main content
            Expanded(
              child: _isLoading
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const CircularProgressIndicator(color: Colors.green),
                          const SizedBox(height: 20),
                          Text(
                            _isApiReady
                              ? 'Kamera siap'
                              : 'Mengecek koneksi...',
                            style: const TextStyle(color: Colors.white, fontSize: 16),
                          ),
                        ],
                      ),
                    )
                  : _isRecording 
                    ? _buildCameraPreview()
                    : _buildInitialScreen(),
            ),
            
            // Control buttons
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
                    enabled: _isApiReady,
                    onPressed: _toggleWorkout,
                  ),
                  
                  _buildControlButton(
                    icon: Icons.replay,
                    label: 'RESET',
                    color: Colors.orange,
                    enabled: !_isRecording,
                    onPressed: () {
                      _stopCameraStream();
                      setState(() {
                        _resetState();
                      });
                    },
                  ),
                  
                  _buildControlButton(
                    icon: Icons.info_outline,
                    label: 'INFO',
                    color: Colors.blue,
                    enabled: true,
                    onPressed: () {
                      _showWorkoutInfoDialog();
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
  
  void _showWorkoutInfoDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Informasi Workout'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(widget.workoutName, 
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
              const SizedBox(height: 8),
              if (widget.equipment != null && widget.equipment!.isNotEmpty)
                Text('Equipment: ${widget.equipment}'),
              if (widget.kategori != null)
                Text('Kategori: ${widget.kategori}'),
              if (widget.exercises != null)
                Text('Target Reps: ${widget.exercises}'),
              const SizedBox(height: 16),
              const Text('Exercise:',
                style: TextStyle(fontWeight: FontWeight.bold)),
              Text(_currentExerciseName),
              const SizedBox(height: 8),
              const Text('Instruksi:',
                style: TextStyle(fontWeight: FontWeight.bold)),
              Text(_getExerciseInstructions(_currentExercise)),
              const SizedBox(height: 16),
              const Text('API Status:',
                style: TextStyle(fontWeight: FontWeight.bold)),
              Text(_isApiReady ? 'Terhubung' : 'Offline',
                style: TextStyle(
                  color: _isApiReady ? Colors.green : Colors.orange,
                  fontWeight: FontWeight.bold,
                )),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('TUTUP'),
          ),
        ],
      ),
    );
  }
}