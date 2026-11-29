// The hero's words. The correction and action results below are what Oops
// itself produced for these drafts, the correction on 28 Nov 2026 and the
// actions on 29 Nov 2026: its own prompts, decoding and validation (oops-eval),
// through the Claude Code connection. Fix ran on Haiku, the actions on Sonnet,
// both at low effort. Only `spoken` is written
// by hand: it stands for a sentence said aloud.

const SCENE = {
  typed: "Typos hapen. Oops fixs them rigth where you typed.",
  fixed: "Typos happen. Oops fixes them right where you typed.",
  fixes: 3,
  spoken: "Say it and it's written.",
  // The action the hero picks when it plays by itself.
  action: "Shorten",
};

// What each action answered, and how long the answer took in milliseconds.
// The first of a pair is for the draft as typed, the second for the draft
// once the dictated sentence has been added.
const RESULTS = {
  Shorten: [
    ["Oops fixes typos where you type.", 1344],
    ["Oops fixes typos where you type. Speak, and it writes.", 1953],
  ],
  "Translate:English": [
    ["Typos happen. Oops fixes them right where you typed.", 2160],
    ["Typos happen. Oops fixes them right where you typed. Say it and it's written.", 1404],
  ],
  "Translate:French": [
    ["Les fautes de frappe, ça arrive. Oops les corrige directement là où vous avez tapé.", 1425],
    ["Les fautes de frappe, ça arrive. Oops les corrige directement là où vous écrivez. Dites-le, et c'est écrit.", 1704],
  ],
  "Translate:Spanish": [
    ["Los errores tipográficos ocurren. Oops los corrige justo donde escribiste.", 1397],
    ["Los errores tipográficos pasan. Oops los corrige justo donde escribiste. Dilo y queda escrito.", 2254],
  ],
  "Translate:German": [
    ["Tippfehler passieren. Oops korrigiert sie genau dort, wo du sie getippt hast.", 1304],
    ["Tippfehler passieren. Oops korrigiert sie direkt dort, wo du tippst. Sprich es aus, und es steht da.", 2068],
  ],
  "Tone:Formal": [
    ["Typographical errors are inevitable. Oops corrects them directly where they were typed.", 2046],
    ["Typographical errors are inevitable. Oops corrects them at the very point where you typed. Speak, and your words are written.", 1376],
  ],
  "Tone:Friendly": [
    ["Typos happen to all of us! Oops fixes them for you, right where you typed.", 1320],
    ["Typos happen, and that's okay! Oops fixes them right where you typed. Just say it, and it's written.", 1335],
  ],
  "Tone:Direct": [
    ["Typos happen. Oops fixes them right where you type.", 1768],
    ["Typos happen. Oops fixes them right where you typed. Speak, and it's written.", 1865],
  ],
  "Tone:Softer": [
    ["Typos happen, and that's okay. Oops gently fixes them right where you typed.", 1285],
    ["Typos happen, and that's okay. Oops gently fixes them right where you typed. Just say it, and it's written.", 1227],
  ],
};
