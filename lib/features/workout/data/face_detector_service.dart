import 'dart:typed_data';
import 'dart:ui';

import 'package:camera/camera.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

/// Runs on-device face detection on camera frames.
abstract class FaceDetectorService {
  /// Initialize the ML model.
  Future<void> initialize();

  /// Release native resources.
  Future<void> dispose();

  /// Detect faces in a single camera frame.
  Future<List<Face>> detect(CameraImage image);
}

/// Production implementation backed by [`google_mlkit_face_detection`].
class FaceDetectorServiceImpl implements FaceDetectorService {
  FaceDetectorServiceImpl();

  FaceDetector? _detector;
  final InputImageRotation _rotation = InputImageRotation.rotation0deg;

  @override
  Future<void> initialize() async {
    _detector = FaceDetector(
      options: FaceDetectorOptions(
        enableContours: true,
        enableClassification: false,
        enableLandmarks: false,
        minFaceSize: 0.1,
        performanceMode: FaceDetectorMode.fast,
      ),
    );
  }

  @override
  Future<void> dispose() async {
    await _detector?.close();
    _detector = null;
  }

  @override
  Future<List<Face>> detect(CameraImage image) async {
    final detector = _detector;
    if (detector == null) {
      throw StateError('Face detector not initialized');
    }

    final inputImage = _toInputImage(image);
    return detector.processImage(inputImage);
  }

  InputImage _toInputImage(CameraImage image) {
    final inputImage = InputImage.fromBytes(
      bytes: _concatenatePlanes(image.planes),
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: _rotation,
        format: _formatFromCameraPlugin(image.format.raw),
        bytesPerRow: image.planes.first.bytesPerRow,
      ),
    );
    return inputImage;
  }

  /// Best-effort mapping from the camera plugin's raw format code to an
  /// ML Kit input format. Camera hardware differs between Android and iOS,
  /// so the real app should tune this per platform.
  InputImageFormat _formatFromCameraPlugin(int raw) {
    switch (raw) {
      case 35: // ImageFormat.YUV_420_888 (common on Android)
        return InputImageFormat.yuv_420_888;
      case 17: // ImageFormat.NV21
        return InputImageFormat.nv21;
      case 842094169: // ImageFormat.YV12
        return InputImageFormat.yv12;
      default:
        return InputImageFormat.yuv_420_888;
    }
  }

  Uint8List _concatenatePlanes(List<Plane> planes) {
    final allBytes = <int>[];
    for (final plane in planes) {
      allBytes.addAll(plane.bytes);
    }
    return Uint8List.fromList(allBytes);
  }
}

/// In-memory fake for tests and previews. Always reports no faces.
class FakeFaceDetectorService implements FaceDetectorService {
  @override
  Future<void> initialize() async {}

  @override
  Future<void> dispose() async {}

  @override
  Future<List<Face>> detect(CameraImage image) async => [];
}
