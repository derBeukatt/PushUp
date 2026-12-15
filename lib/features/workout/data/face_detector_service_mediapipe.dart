import 'dart:typed_data';
import 'dart:developer' as developer;
import 'dart:io' show Platform;
import 'dart:ui';

import 'package:camera/camera.dart';
import 'package:mediapipe_vision/mediapipe_vision.dart';

import 'face_detector_service.dart';
import 'face_model.dart';

/// MediaPipe Tasks Vision implementation of [FaceDetectorService].
///
/// Uses Google's official MediaPipe FaceDetector task which works reliably
/// on both iOS (Metal) and Android (GPU/CPU).
class MediaPipeFaceDetectorService implements FaceDetectorService {
  MediaPipeFaceDetectorService();

  FaceDetector? _detector;

  @override
  Future<void> initialize() async {
    _detector = await FaceDetector.create(
      FaceDetectorOptions(
        model: VisionModels.faceDetector,
        runningMode: RunningMode.image,
        // Slightly below MediaPipe's 0.5 default so quick head movement and
        // imperfect lighting do not produce single-frame detection dropouts.
        minDetectionConfidence: 0.4,
      ),
    );
    developer.log('MediaPipe FaceDetector initialized', name: 'MediaPipeFaceDetector');
  }

  @override
  void configureForCamera(CameraDescription camera) {
    // MediaPipe handles rotation via VisionImage.rotationDegrees on detect()
    developer.log(
      'MediaPipeFaceDetector configured for camera: ${camera.lensDirection}, '
      'sensorOrientation=${camera.sensorOrientation}',
      name: 'MediaPipeFaceDetector',
    );
  }

  @override
  Future<void> dispose() async {
    await _detector?.dispose();
    _detector = null;
    developer.log('MediaPipe FaceDetector disposed', name: 'MediaPipeFaceDetector');
  }

  @override
  Future<List<Face>> detect(CameraImage image) async {
    final detector = _detector;
    if (detector == null) {
      throw StateError('MediaPipe FaceDetector not initialized');
    }

    final visionImage = _toVisionImage(image);
    if (visionImage == null) {
      developer.log('MediaPipe: failed to create VisionImage', name: 'MediaPipeFaceDetector');
      return const [];
    }

    try {
      // rotationDegrees is passed to detect(), not VisionImage.fromPixels()
      final rotationDegrees = _calculateRotationDegrees(image);
      final result = await detector.detect(
        visionImage,
        rotationDegrees: rotationDegrees,
      );
      final faces = _convertDetections(result.detections);
      developer.log(
        'MediaPipe: detected ${faces.length} face(s), '
        'image=${image.width}x${image.height}, format=${image.format.group}, '
        'rotation=$rotationDegrees',
        name: 'MediaPipeFaceDetector',
      );
      return faces;
    } catch (e, stack) {
      developer.log('MediaPipe detection error: $e', name: 'MediaPipeFaceDetector', error: e, stackTrace: stack);
      return const [];
    }
  }

  VisionImage? _toVisionImage(CameraImage image) {
    final format = image.format.group;

    switch (format) {
      case ImageFormatGroup.bgra8888:
        // iOS: single plane, BGRA format - MediaPipe natively supports BGRA
        final plane = image.planes.first;
        return VisionImage.fromPixels(
          pixels: plane.bytes,
          width: image.width,
          height: image.height,
          format: VisionPixelFormat.bgra,
          bytesPerRow: plane.bytesPerRow,
        );

      case ImageFormatGroup.nv21:
        // Android: YUV420SP (NV21) - convert to RGBA
        final rgbaBytes = _nv21ToRgba(
          image.planes[0].bytes,
          image.planes[1].bytes,
          image.width,
          image.height,
          image.planes[0].bytesPerRow,
        );
        return VisionImage.fromPixels(
          pixels: rgbaBytes,
          width: image.width,
          height: image.height,
          format: VisionPixelFormat.rgba,
        );

      case ImageFormatGroup.yuv420:
        // Android: YUV420P (I420) - convert to RGBA
        final rgbaBytes = _yuv420ToRgba(
          image.planes[0].bytes,
          image.planes[1].bytes,
          image.planes[2].bytes,
          image.width,
          image.height,
          image.planes[0].bytesPerRow,
          image.planes[1].bytesPerRow,
        );
        return VisionImage.fromPixels(
          pixels: rgbaBytes,
          width: image.width,
          height: image.height,
          format: VisionPixelFormat.rgba,
        );

      default:
        developer.log('MediaPipe: unsupported format: $format', name: 'MediaPipeFaceDetector');
        return null;
    }
  }

  /// Convert NV21 (YUV420SP) to RGBA.
  Uint8List _nv21ToRgba(Uint8List yPlane, Uint8List vuPlane, int width, int height, int yBytesPerRow) {
    final rgba = Uint8List(width * height * 4);
    final uvRowStride = yBytesPerRow;
    final uvPixelStride = 2;

    for (int y = 0; y < height; y++) {
      final yOffset = y * yBytesPerRow;
      final uvOffset = (y ~/ 2) * uvRowStride;

      for (int x = 0; x < width; x++) {
        final yIndex = yOffset + x;
        final uvIndex = uvOffset + (x ~/ 2) * uvPixelStride;

        final yVal = yPlane[yIndex];
        final v = vuPlane[uvIndex];
        final u = vuPlane[uvIndex + 1];

        final rgbaIndex = (y * width + x) * 4;

        // YUV to RGB conversion (BT.601)
        final r = (yVal + 1.402 * (v - 128)).clamp(0, 255).toInt();
        final g = (yVal - 0.344 * (u - 128) - 0.714 * (v - 128)).clamp(0, 255).toInt();
        final b = (yVal + 1.772 * (u - 128)).clamp(0, 255).toInt();

        rgba[rgbaIndex] = r;
        rgba[rgbaIndex + 1] = g;
        rgba[rgbaIndex + 2] = b;
        rgba[rgbaIndex + 3] = 255;
      }
    }
    return rgba;
  }

  /// Convert YUV420P (I420) to RGBA.
  Uint8List _yuv420ToRgba(Uint8List yPlane, Uint8List uPlane, Uint8List vPlane, int width, int height, int yBytesPerRow, int uvBytesPerRow) {
    final rgba = Uint8List(width * height * 4);

    for (int y = 0; y < height; y++) {
      final yOffset = y * yBytesPerRow;
      final uvOffset = (y ~/ 2) * uvBytesPerRow;

      for (int x = 0; x < width; x++) {
        final yIndex = yOffset + x;
        final uvIndex = uvOffset + (x ~/ 2);

        final yVal = yPlane[yIndex];
        final u = uPlane[uvIndex];
        final v = vPlane[uvIndex];

        final rgbaIndex = (y * width + x) * 4;

        // YUV to RGB conversion (BT.601)
        final r = (yVal + 1.402 * (v - 128)).clamp(0, 255).toInt();
        final g = (yVal - 0.344 * (u - 128) - 0.714 * (v - 128)).clamp(0, 255).toInt();
        final b = (yVal + 1.772 * (u - 128)).clamp(0, 255).toInt();

        rgba[rgbaIndex] = r;
        rgba[rgbaIndex + 1] = g;
        rgba[rgbaIndex + 2] = b;
        rgba[rgbaIndex + 3] = 255;
      }
    }
    return rgba;
  }

  /// Calculate rotation degrees for MediaPipe VisionImage.
  /// rotationDegrees is passed to detector.detect(), clockwise and a multiple of 90.
  int _calculateRotationDegrees(CameraImage image) {
    if (Platform.isIOS) {
      // iOS front camera typically has sensorOrientation = 90
      // The buffer is rotated 90° CW from upright
      // MediaPipe rotates by rotationDegrees clockwise to make upright
      // So we need 270° CW (or equivalently -90°)
      return 270;
    } else {
      // Android: use 0 as default
      return 0;
    }
  }

  List<Face> _convertDetections(List<Detection> detections) {
    return detections.map((detection) {
      final box = detection.boundingBox;
      return Face(
        boundingBox: Rect.fromLTWH(
          box.left.toDouble(),
          box.top.toDouble(),
          (box.right - box.left).toDouble(),
          (box.bottom - box.top).toDouble(),
        ),
        confidence: detection.categories.first.score,
      );
    }).toList();
  }
}