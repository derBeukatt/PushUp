import 'dart:typed_data';
import 'dart:ui';

import 'package:camera/camera.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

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
class FaceDetectorServiceImpl implements FaceDetectorService {
  FaceDetectorServiceImpl();

  FaceDetector? _detector;
  InputImageRotation _rotation = InputImageRotation.rotation0deg;

  @override
  Future<void> initialize() async {
    _detector = FaceDetector(
      options: FaceDetectorOptions(
        enableContours: false,
        enableClassification: false,
        enableLandmarks: false,
        minFaceSize: 0.1,
        performanceMode: FaceDetectorMode.fast,
      ),
    );
  }

  @override
  void configureForCamera(CameraDescription camera) {
    _rotation =
        InputImageRotationValue.fromRawValue(camera.sensorOrientation) ??
        InputImageRotation.rotation0deg;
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
    if (inputImage == null) return const [];
    return detector.processImage(inputImage);
  }

  InputImage? _toInputImage(CameraImage image) {
    final format = _formatFromCameraPlugin(image.format.group);
    if (format == null) return null;

    final bytes = _concatenatePlanes(image.planes);
    return InputImage.fromBytes(
      bytes: bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: _rotation,
        format: format,
        bytesPerRow: image.planes.first.bytesPerRow,
      ),
    );
  }

  /// Map the camera plugin's image format group to ML Kit's input format.
  InputImageFormat? _formatFromCameraPlugin(ImageFormatGroup group) {
    switch (group) {
      case ImageFormatGroup.nv21:
        return InputImageFormat.nv21;
      case ImageFormatGroup.yuv420:
        return InputImageFormat.yuv_420_888;
      case ImageFormatGroup.bgra8888:
        return InputImageFormat.bgra8888;
      case ImageFormatGroup.jpeg:
      case ImageFormatGroup.unknown:
        return null;
    }
  }

  Uint8List _concatenatePlanes(List<Plane> planes) {
    final allBytes = WriteBuffer();
    for (final plane in planes) {
      allBytes.putUint8List(plane.bytes);
    }
    return allBytes.done().buffer.asUint8List();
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
