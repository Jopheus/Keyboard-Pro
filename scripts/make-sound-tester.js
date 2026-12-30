// Builds build/sound-tester.html: a page for trying the key sounds on a PC.
// Run from anywhere:  node scripts/make-sound-tester.js
// Needs only Node. The sounds are embedded, so the page works by double-clicking it.
// It holds the app's sounds (Keyboard/Sounds) and, if present, the kbsim mp3 originals
// (kbsim-master, else Design/AudioSource). Run it again after make_sounds.py.
const fs = require("fs");
const path = require("path");

const ROOT = path.resolve(__dirname, "..");
const APP = path.join(ROOT, "Keyboard", "Sounds");
const ORIGINALS = [path.join(ROOT, "kbsim-master", "src", "assets", "audio"),
                   path.join(ROOT, "Design", "AudioSource")].find(fs.existsSync);
const OUT = path.join(ROOT, "build", "sound-tester.html");

// title in the app, app file prefix, kbsim folder, real switch, Tac Tile preset
const PACKS = [
  ["Cream", "Cream", "cream", "NovelKeys Cream", "Red"],
  ["Panda", "Panda", "holypanda", "Holy Panda"],
  ["Alpaca", "Alpaca", "alpaca", "Alpaca"],
  ["Tea", "Tea", "turquoise", "Turquoise Tealios"],
  ["Black Ink", "BlackInk", "blackink", "Gateron Black Ink"],
  ["Red Ink", "RedInk", "redink", "Gateron Red Ink"],
  ["Clacky", "Clacky", "mxblack", "Cherry MX Black"],
  ["Typewriter", "Typewriter", "mxbrown", "Cherry MX Brown", "Brown"],
  ["Clicky", "Clicky", "mxblue", "Cherry MX Blue", "Blue"],
  ["Spring", "Spring", "buckling", "Buckling Spring"],
  ["Hollow", "Hollow", "bluealps", "SKCM Blue Alps"],
  ["Tofu", "Tofu", "topre", "Topre", "Tofu"],
  ["Box Navy", null, "boxnavy", "Kailh Box Navy, not in the app"],
];
const CLIPS = {
  press_generic_0: "press/GENERIC_R0", press_generic_1: "press/GENERIC_R1",
  press_generic_2: "press/GENERIC_R2", press_generic_3: "press/GENERIC_R3",
  press_generic_4: "press/GENERIC_R4", press_space: "press/SPACE",
  press_enter: "press/ENTER", press_backspace: "press/BACKSPACE",
  release_generic: "release/GENERIC", release_space: "release/SPACE",
  release_enter: "release/ENTER", release_backspace: "release/BACKSPACE",
};

// Browsers can't open .caf, so take out the raw samples (16-bit mono 44.1 kHz).
function cafSamples(file) {
  const b = fs.readFileSync(file);
  for (let at = 8; at + 12 <= b.length;) {
    const size = Number(b.readBigInt64BE(at + 4));
    if (b.toString("latin1", at, at + 4) === "data") return b.subarray(at + 16, at + 12 + size);
    at += 12 + size;
  }
  throw new Error("No audio data in " + file);
}

const packs = PACKS.map(([title, app, src, real, preset]) => {
  const pack = { title, real, preset, app: {}, original: {} };
  for (const [name, file] of Object.entries(CLIPS)) {
    const caf = app && path.join(APP, app, `${app}_${name}.caf`);
    if (caf && fs.existsSync(caf)) pack.app[name] = cafSamples(caf).toString("base64");
    const mp3 = ORIGINALS && path.join(ORIGINALS, src, file + ".mp3");
    if (mp3 && fs.existsSync(mp3)) pack.original[name] = fs.readFileSync(mp3).toString("base64");
  }
  return pack;
}).filter(p => Object.keys(p.app).length || Object.keys(p.original).length);

const template = fs.readFileSync(path.join(__dirname, "sound-tester.template.html"), "utf8");
fs.mkdirSync(path.dirname(OUT), { recursive: true });
fs.writeFileSync(OUT, template.replace("/*PACKS*/[]", () => JSON.stringify(packs)));
for (const p of packs) {
  console.log(p.title.padEnd(11), "app", Object.keys(p.app).length, " original", Object.keys(p.original).length);
}
console.log("Wrote " + OUT);
