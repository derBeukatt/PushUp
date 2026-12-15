import 'dart:ui';
import 'dart:developer' as developer;
import 'dart:io' show Platform;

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

  // Allow forcing rotation for testing (set via debug UI or hot reload)
  static InputImageRotation? forcedRotation;

  @override
  Future<void> initialize() async {
    _detector = FaceDetector(
      options: FaceDetectorOptions(
        enableContours: true,   // Enable contours for better detection
        enableClassification: true, // Enable classification (smiling, eyes open)
        enableLandmarks: true,  // Enable landmarks
        minFaceSize: 0.05,      // Smaller min face size (5% of frame)
        performanceMode: FaceDetectorMode.accurate, // Use accurate mode
      ),
    );
  }

  /// For testing: force a specific rotation to debug iOS front camera issues.
  static void setForcedRotation(InputImageRotation? rotation) {
    forcedRotation = rotation;
  }

  @override
  void configureForCamera(CameraDescription camera) {
    final sensorOrientation = camera.sensorOrientation;
    _rotation = forcedRotation ?? _mapSensorOrientationToInputRotation(sensorOrientation, camera.lensDirection);
    developer.log(
      'FaceDetector configured: sensorOrientation=$sensorOrientation, '
      'lensDirection=${camera.lensDirection}, mappedRotation=$_rotation'
      '${forcedRotation != null ? " (FORCED)" : ""}',
      name: 'FaceDetectorService',
    );
  }

  /// Map camera sensor orientation to ML Kit's InputImageRotation.
  /// iOS front camera typically reports 90°.
  /// ML Kit expects the rotation to apply to the image buffer to make it upright.
  InputImageRotation _mapSensorOrientationToInputRotation(
    int sensorOrientation,
    CameraLensDirection lensDirection,
  ) {
    // The camera plugin's sensorOrientation is the clockwise rotation of the sensor
    // relative to the device's natural orientation (portrait for iPhone).
    // ML Kit's InputImageRotation tells it how to rotate the buffer to make it upright.
    int rotation = sensorOrientation % 360;

    // For iOS front camera, try WITHOUT inversion first.
    // The buffer from startImageStream is in sensor native orientation.
    // sensorOrientation=90 means buffer is rotated 90° clockwise from upright.
    // To make upright, ML Kit needs to rotate 270° clockwise (or -90°).
    // So rotation should be 270.
    // But some reports say the buffer is already rotated for preview, so try 90 too.
    if (Platform.isIOS && lensDirection == CameraLensDirection.front) {
      // Try raw sensor orientation first (no inversion)
      // If sensorOrientation=90, rotation=90 means "rotate 90° CW to make upright"
      // which would make a 90° buffer upright? No, that would make it 180°.
      // Let's log both and try the one that works.
      developer.log(
        'iOS front camera: sensorOrientation=$sensorOrientation, '
        'trying rotation=$rotation (raw) vs ${(360 - rotation) % 360} (inverted)',
        name: 'FaceDetectorService',
      );
      // Use raw sensor orientation - no inversion
    }

    return InputImageRotationValue.fromRawValue(rotation) ??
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
    if (inputImage == null) {
      developer.log('FaceDetector: failed to create InputImage', name: 'FaceDetectorService');
      return const [];
    }

    final faces = await detector.processImage(inputImage);
    developer.log(
      'FaceDetector: detected ${faces.length} face(s), '
      'image=${image.width}x${image.height}, format=${image.format.group}, '
      'rotation=$_rotation',
      name: 'FaceDetectorService',
    );
    return faces;
  }

  InputImage? _toInputImage(CameraImage image) {
    final format = _formatFromCameraPlugin(image.format.group);
    if (format == null) {
      developer.log('FaceDetector: unsupported format ${image.format.group}', name: 'FaceDetectorService');
      return null;
    }

    // For bgra8888 (iOS), there's typically only 1 plane.
    // Use the first plane's bytes directly with its bytesPerRow.
    final plane = image.planes.first;
    final bytes = plane.bytes;

    developer.log(
      'FaceDetector: plane count=${image.planes.length}, '
      'bytesPerRow=${plane.bytesPerRow}, bytes.length=${bytes.length}, '
      'expected=${image.width * image.height * 4}',
      name: 'FaceDetectorService',
    );

    return InputImage.fromBytes(
      bytes: bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: _rotation,
        format: format,
        bytesPerRow: plane.bytesPerRow,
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
