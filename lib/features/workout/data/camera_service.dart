import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';

/// Captures camera frames for on-device face detection.
abstract class CameraService {
  /// The list of available cameras.
  Future<List<CameraDescription>> get availableCameras;

  /// Whether the camera is currently initialized and streaming.
  bool get isInitialized;

  /// The underlying platform controller (exposed for preview widgets).
  CameraController? get controller;

  /// Initialize the front camera and begin streaming frames.
  Future<void> initialize();

  /// Stop streaming and release the camera.
  Future<void> dispose();

  /// Subscribe to raw camera frames.
  Stream<CameraImage> get frameStream;

  /// Toggle between available cameras (e.g. front <-> back).
  Future<void> switchCamera();

  /// Pause or resume frame delivery without releasing the camera.
  void setPaused(bool paused);
}

/// Production implementation backed by the [`camera`] plugin.
class CameraServiceImpl implements CameraService {
  CameraServiceImpl();

  CameraController? _controller;
  StreamController<CameraImage>? _frameController;
  bool _paused = false;

  @override
  Future<List<CameraDescription>> get availableCameras =>
      availableCamerasPlugin();

  @override
  bool get isInitialized => _controller?.value.isInitialized ?? false;

  @override
  CameraController? get controller => _controller;

  @override
  Future<void> initialize() async {
    final cameras = await availableCamerasPlugin();
    final front = cameras.firstWhere(
      (camera) => camera.lensDirection == CameraLensDirection.front,
      orElse: () => cameras.first,
    );

    _controller = CameraController(
      front,
      ResolutionPreset.medium,
      enableAudio: false,
      imageFormatGroup: Platform.isAndroid
          ? ImageFormatGroup.nv21
          : ImageFormatGroup.bgra8888,
    );
    await _controller!.initialize();

    _frameController = StreamController<CameraImage>.broadcast();
    _controller!.startImageStream((CameraImage image) {
      final fc = _frameController;
      if (!_paused && fc != null && !fc.isClosed && fc.hasListener) {
        fc.add(image);
      }
    });
  }

  @override
  Future<void> dispose() async {
    final controller = _controller;
    _controller = null;
    if (controller != null) {
      try {
        if (controller.value.isStreamingImages) {
          await controller.stopImageStream();
        }
      } catch (_) {
        // Best-effort; the controller may already be stopping.
      }
      await controller.dispose();
    }
    final frameController = _frameController;
    _frameController = null;
    await frameController?.close();
    _paused = false;
  }

  @override
  Stream<CameraImage> get frameStream =>
      _frameController?.stream ?? const Stream.empty();

  @override
  Future<void> switchCamera() async {
    if (_controller == null) return;
    final cameras = await availableCamerasPlugin();
    if (cameras.length < 2) return;
    final current = _controller!.description;
    final next = cameras.firstWhere(
      (c) => c.lensDirection != current.lensDirection,
      orElse: () => current,
    );
    await dispose();
    _frameController = StreamController<CameraImage>.broadcast();
    _controller = CameraController(
      next,
      ResolutionPreset.medium,
      enableAudio: false,
    );
    await _controller!.initialize();
    _controller!.startImageStream((CameraImage image) {
      final fc = _frameController;
      if (!_paused && fc != null && !fc.isClosed && fc.hasListener) {
        fc.add(image);
      }
    });
  }

  @override
  void setPaused(bool paused) {
    _paused = paused;
  }
}

Future<List<CameraDescription>> availableCamerasPlugin() => availableCameras();
