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
    final sensorOrientation = camera.sensorOrientation;
    _rotation = _mapSensorOrientationToInputRotation(sensorOrientation, camera.lensDirection);
    developer.log(
      'FaceDetector configured: sensorOrientation=$sensorOrientation, '
      'lensDirection=${camera.lensDirection}, mappedRotation=$_rotation',
      name: 'FaceDetectorService',
    );
  }

  /// Map camera sensor orientation to ML Kit's InputImageRotation.
  /// iOS front camera typically reports 90° but the image needs 270° (or vice versa)
  /// due to the mirrored preview. Android varies by device.
  InputImageRotation _mapSensorOrientationToInputRotation(
    int sensorOrientation,
    CameraLensDirection lensDirection,
  ) {
    // ML Kit expects the rotation to apply to the image buffer to make it upright.
    // The camera plugin's sensorOrientation is the clockwise rotation of the sensor
    // relative to the device's natural orientation.
    int rotation = sensorOrientation % 360;

    // On iOS front camera, the image buffer is already rotated for the mirrored preview,
    // so we need to compensate. This is a known quirk.
    if (Platform.isIOS && lensDirection == CameraLensDirection.front) {
      // iOS front camera: sensor reports 90, but buffer is effectively at 270
      // (or 90 depending on device). The most reliable mapping:
      rotation = (360 - rotation) % 360;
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
