let ready;
export async function loadModels() {
  if (!ready)
    ready = Promise.all(
      [
        faceapi.nets.tinyFaceDetector,
        faceapi.nets.faceLandmark68TinyNet,
        faceapi.nets.faceRecognitionNet,
      ].map((net) => net.loadFromUri("./models")),
    ).catch((error) => {
      ready = null;
      throw error;
    });
  await ready;
}
export async function detect(video) {
  return faceapi
    .detectAllFaces(
      video,
      new faceapi.TinyFaceDetectorOptions({
        inputSize: 320,
        scoreThreshold: 0.55,
      }),
    )
    .withFaceLandmarks(true)
    .withFaceDescriptors();
}
function distance(a, b) {
  let s = 0;
  for (let i = 0; i < a.length; i++) s += (a[i] - b[i]) ** 2;
  return Math.sqrt(s);
}
export function identify(descriptor, faces) {
  const scores = faces
    .map((f) => ({
      worker: f.worker,
      score: Math.min(...f.descriptors.map((v) => distance(v, descriptor))),
    }))
    .sort((a, b) => a.score - b.score);
  if (
    !scores.length ||
    scores[0].score > 0.48 ||
    (scores[1] && scores[1].score - scores[0].score < 0.07)
  )
    return null;
  return scores[0].worker;
}
function yaw(face) {
  const pts = face.landmarks.positions,
    left = pts[36],
    right = pts[45],
    nose = pts[30];
  return (nose.x - (left.x + right.x) / 2) / (right.x - left.x);
}
// Challenge spans multiple fresh frames from the same face: centre → random side → centre.
export class FaceChallenge {
  constructor() {
    this.reset();
  }
  reset() {
    this.reference = null;
    this.stage = 0;
    this.direction = crypto.getRandomValues(new Uint8Array(1))[0] % 2 ? 1 : -1;
    this.until = 0;
  }
  get prompt() {
    return this.stage === 1
      ? this.direction === 1
        ? "حرّك أنفك نحو يسار الصورة"
        : "حرّك أنفك نحو يمين الصورة"
      : this.stage === 2
        ? "ارجع وانظر للكاميرا"
        : "انظر إلى الكاميرا مباشرة";
  }
  step(face, now) {
    const angle = yaw(face);
    if (
      this.reference &&
      (now > this.until || distance(this.reference, face.descriptor) > 0.5)
    )
      this.reset();
    if (this.stage === 0 && Math.abs(angle) < 0.14) {
      this.reference = Array.from(face.descriptor);
      this.centre = angle;
      this.until = now + 14000;
      this.stage = 1;
      return null;
    }
    if (this.stage === 1 && (angle - this.centre) * this.direction > 0.18) {
      this.stage = 2;
      return null;
    }
    if (this.stage === 2 && Math.abs(angle - this.centre) < 0.09) {
      const pair = [this.reference, Array.from(face.descriptor)];
      this.reset();
      return pair;
    }
    return null;
  }
}
