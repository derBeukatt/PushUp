import 'package:camera/camera.dart';

import 'face_model.dart';

/// Runs on-device face detection on camera frames.
abstract class FaceDetectorService {
  /// Initialize the ML model.
  Future<void> initialize();

  /// Configure image rotation for the active camera.
  void configureForCamera(CameraDescription camera);

  /// Release native resources.
  Future<void> dispose();

  /// Detect faces in a single camera frame.
  Future<List<Face>> detect(CameraImage image);
}

/// Production implementation backed by [`google_mlkit_face_detection`].
/// 
/// DEPRECATED: Use [MediaPipeFaceDetectorService] instead.
/// This implementation is kept for reference but requires the ML Kit dependency.
class FaceDetectorServiceImpl implements FaceDetectorService {
  FaceDetectorServiceImpl();

  @override
  Future<void> initialize() async {
    throw UnsupportedError('ML Kit FaceDetectorServiceImpl is deprecated. Use MediaPipeFaceDetectorService instead. Add google_mlkit_face_detection to pubspec.yaml to re-enable.');
  }

  @override
  void configureForCamera(CameraDescription camera) {
    throw UnsupportedError('ML Kit FaceDetectorServiceImpl is deprecated.');
  }

  @override
  Future<void> dispose() async {
    // No-op
  }

  @override
  Future<List<Face>> detect(CameraImage image) async {
    throw UnsupportedError('ML Kit FaceDetectorServiceImpl is deprecated.');
  }
}

/// In-memory fake for tests and previews. Always reports no faces.
class FakeFaceDetectorService implements FaceDetectorService {
  @override
  Future<void> initialize() async {}

  @override
  void configureForCamera(CameraDescription camera) {}

  @override
  Future<void> dispose() async {}

  @override
  Future<List<Face>> detect(CameraImage image) async => [];
}