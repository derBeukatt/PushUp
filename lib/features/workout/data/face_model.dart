import 'dart:ui';

/// Platform-agnostic face detection result.
///
/// Used by both ML Kit and MediaPipe implementations.
class Face {
  Face({
    required this.boundingBox,
    this.confidence = 1.0,
    this.landmarks = const [],
    this.contours = const [],
    this.smilingProbability,
    this.leftEyeOpenProbability,
    this.rightEyeOpenProbability,
    this.headEulerAngleX,
    this.headEulerAngleY,
    this.headEulerAngleZ,
    this.trackingId,
  });

  /// Bounding box of the face in image coordinates.
  final Rect boundingBox;

  /// Detection confidence (0.0 to 1.0).
  final double confidence;

  /// Facial landmarks (eyes, nose, mouth, etc.).
  final List<FaceLandmark> landmarks;

  /// Facial contours (face oval, eyebrows, lips, etc.).
  final List<FaceContour> contours;

  /// Probability that the face is smiling (0.0 to 1.0).
  final double? smilingProbability;

  /// Probability that the left eye is open (0.0 to 1.0).
  final double? leftEyeOpenProbability;

  /// Probability that the right eye is open (0.0 to 1.0).
  final double? rightEyeOpenProbability;

  /// Head rotation around X axis (pitch, in degrees).
  final double? headEulerAngleX;

  /// Head rotation around Y axis (yaw, in degrees).
  final double? headEulerAngleY;

  /// Head rotation around Z axis (roll, in degrees).
  final double? headEulerAngleZ;

  /// Unique tracking ID for this face across frames.
  final int? trackingId;
}

/// A facial landmark point.
class FaceLandmark {
  FaceLandmark({
    required this.type,
    required this.position,
  });

  final FaceLandmarkType type;
  final Offset position;
}

/// Types of facial landmarks.
enum FaceLandmarkType {
  leftEye,
  rightEye,
  noseBase,
  leftCheek,
  rightCheek,
  leftMouth,
  rightMouth,
  bottomMouth,
}

/// A facial contour (polyline).
class FaceContour {
  FaceContour({
    required this.type,
    required this.points,
  });

  final FaceContourType type;
  final List<Offset> points;
}

/// Types of facial contours.
enum FaceContourType {
  face,
  leftEyebrow,
  rightEyebrow,
  leftEye,
  rightEye,
  upperLip,
  lowerLip,
}