
# AI Data Protocol – Driver Fatigue Detection

## 1. Module AI
- Developer: Do Van Chung
- Language: Python 3.13
- Libraries: OpenCV, MediaPipe, NumPy
- Inputs: Webcam or MP4 video
- Outputs: EAR, MAR, face detection status

## 2. CSV format

timestamp_ms,ear,mar,ear_int,mar_int,face_detected

| Field | Description |
|---|---|
| timestamp_ms | Time in milliseconds |
| ear | Average Eye Aspect Ratio |
| mar | Mouth Aspect Ratio |
| ear_int | EAR converted to integer |
| mar_int | MAR converted to integer |
| face_detected | 1 = detected, 0 = not detected |

## 3. Fixed-point conversion

Scale factor: 1000

ear_int = round(ear * 1000)
mar_int = round(mar * 1000)

For valid nonnegative measurements, rounding is
implemented as int(value * 1000 + 0.5).

## 4. Missing face

When no face is detected:

- ear = empty
- mar = empty
- ear_int = -1
- mar_int = -1
- face_detected = 0

A missing face must not be interpreted as closed eyes.

## 5. Integration

MIPS and Verilog modules receive:

- ear_int
- mar_int
- face_detected

Timestamp is available for temporal processing.

Classification thresholds and temporal rules
must be agreed upon by the team.

## 6. Testing

See test_vectors.csv for sample input records.

These samples test the data interface.
They are not classification accuracy results.
