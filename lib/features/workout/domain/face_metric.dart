import 'dart:ui';

/// Minimum clearance from each frame edge (as a fraction of the frame) that a
/// face bounding box must keep to be trusted for rep counting.
const double defaultFaceEdgeMarginFraction = 0.10;

/// Returns the face bounding-box area when the face is fully inside the frame
/// with safe edge clearance; otherwise returns null.
///
/// MediaPipe bounding boxes are not clipped to the image. As a face moves to
/// or past a frame edge, a partial or clipped box changes area erratically and
/// can fake a down/up cycle. Treating those detections as unreliable prevents
/// ghost reps near the frame edges.
double? reliableFaceAreaMetric(
  Rect boundingBox, {
  required int frameWidth,
  required int frameHeight,
  double edgeMarginFraction = defaultFaceEdgeMarginFraction,
}) {
  if (frameWidth <= 0 || frameHeight <= 0) return null;
  if (!boundingBox.left.isFinite ||
      !boundingBox.top.isFinite ||
      !boundingBox.right.isFinite ||
      !boundingBox.bottom.isFinite) {
    return null;
  }

  final width = boundingBox.right - boundingBox.left;
  final height = boundingBox.bottom - boundingBox.top;
  if (width <= 0 || height <= 0) return null;

  final marginX = frameWidth * edgeMarginFraction;
  final marginY = frameHeight * edgeMarginFraction;
  if (boundingBox.left < marginX ||
      boundingBox.top < marginY ||
      boundingBox.right > frameWidth - marginX ||
      boundingBox.bottom > frameHeight - marginY) {
    return null;
  }

  return width * height;
}

/// Normalized face center in the range 0..1 across frame width and height.
Offset? normalizedFaceCenter(
  Rect boundingBox, {
  required int frameWidth,
  required int frameHeight,
}) {
  if (frameWidth <= 0 || frameHeight <= 0) return null;
  return Offset(
    ((boundingBox.left + boundingBox.right) / 2) / frameWidth,
    ((boundingBox.top + boundingBox.bottom) / 2) / frameHeight,
  );
}
