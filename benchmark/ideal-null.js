const N = 391, A = 56, B = 5000, R = 10000;
const base = 491031;
let a, b, c, d;

function uniform() {
  let t = ((a + b) | 0) + d | 0;
  d = d + 1 | 0;
  a = b ^ (b >>> 9);
  b = c + (c << 3) | 0;
  c = (c << 21 | c >>> 11) + t | 0;
  return (t >>> 0) / 4294967296;
}

function seed(rep, stream) {
  a = base;
  b = rep;
  c = stream;
  d = 1;
  for (let i = 0; i < 32; i++) uniform();
}

function normal() {
  return Math.sqrt(-2 * Math.log(1 - uniform()))
       * Math.cos(2 * Math.PI * uniform());
}

function swap(x, i, j) {
  let tmp = x[i];
  x[i] = x[j];
  x[j] = tmp;
}

function sampleSum(x) {
  let result = 0;
  for (let i = 0; i < A; i++) {
    let j = i + Math.floor(uniform() * (N - i));
    swap(x, i, j);
    result += x[i];
  }
  return result;
}

let w = new Float64Array(N);
let ww = 0;

for (let i = 0; i < N; i++) {
  w[i] = +(i < A) - A / N;
  ww += w[i] ** 2;
}

for (let i = 0; i < N; i++)
  w[i] /= Math.sqrt(ww);

const cuts = [.05, .001, .05 / 51, .05 / 68];

let counts = Array.from(
  {length: 4}, () => [0, 0, 0, 0, 0]
);

let y = new Float64Array(N);
let p = new Float64Array(N);

for (let r = 0; r < R; r++) {
  seed(r, 0);

  let sum = 0, ss = 0, h = 0;

  for (let i = 0; i < N; i++)
    y[i] = normal();

  for (let i = 0; i < N; i++) {
    sum += y[i];
    ss += y[i] * y[i];
    h += w[i] * y[i];
  }

  ss -= sum * sum / N;

  let ratio = h * h / (ss - h * h);
  let hits = 0, stop = 0, stoppedHits = 0;
  let ph = 0;

  seed(r, 1);
  p.set(y);

  for (let t = 1; t <= B; t++) {
    let i = Math.floor(uniform() * N);
    let j = Math.floor(uniform() * N);

    if (t === 1) {
      for (let k = 0; k < N; k++)
        swap(p, k, Math.floor(uniform() * (k + 1)));

      for (let k = 0; k < N; k++)
        ph += w[k] * p[k];
    } else {
      ph += (p[i] - p[j]) * (w[j] - w[i]);
      swap(p, i, j);
    }

    if (ph * ph + 1e-8 > ratio * (ss - ph * ph))
      hits++;

    if (!stop && t > 50 &&
        hits / t >= 1 / (1 + t * (.1 * .1))) {
      stop = t;
      stoppedHits = hits;
    }
  }

  if (!stop) {
    stop = B;
    stoppedHits = hits;
  }

  seed(r, 2);
  p.set(y);

  let independentHits = 0;

  for (let t = 0;
       t < B && independentHits < 250;
       t++) {
    let contrast =
      (sampleSum(p) - A * sum / N) / Math.sqrt(ww);

    if (Math.abs(contrast) >= Math.abs(h) - 1e-12)
      independentHits++;
  }

  let values = [
    stoppedHits / stop,
    hits / B,
    (hits + 1) / (B + 1),
    (independentHits + 1) / (B + 1)
  ];

  let rawCounts = [
    stoppedHits, hits, hits, independentHits
  ];

  for (let i = 0; i < 4; i++) {
    for (let j = 0; j < cuts.length; j++) {
      if (values[i] < cuts[j])
        counts[i][j]++;
    }
    if (rawCounts[i] === 0)
      counts[i][4]++;
  }
}

console.log(counts);
