#!/usr/bin/env node
// Preview the block-character mascot palettes in truecolor. Each variant's
// `paint` source is exactly what goes into mascotPalettes in ../npm.nix.
//   node blocks.mjs            all variants
//   node blocks.mjs sunset     variants whose name contains "sunset"

const rainbow = (lift) =>
  `(x,y)=>{let h=(x*26+y*12)%360/60,k=1-Math.abs(h%2-1),c=(h<1?[1,k,0]:h<2?[k,1,0]:h<3?[0,1,k]:h<4?[0,k,1]:h<5?[k,0,1]:[1,0,k]).map(v=>Math.round(${lift}+${255 - lift}*v));return"rgb("+c+")"}`;

const gradient = (stops, along = "(x+y*0.6)/10") =>
  `(x,y)=>{let s=${JSON.stringify(stops)},t=Math.max(0,Math.min(1,${along}))*(s.length-1),i=Math.min(s.length-2,Math.floor(t)),f=t-i,c=s[i].map((v,j)=>Math.round(v+(s[i+1][j]-v)*f));return"rgb("+c+")"}`;

const rows = (colors) => `(x,y)=>"rgb("+${JSON.stringify(colors)}[y]+")"`;

// A palette marked split draws the body row's full blocks as ▀: the top half
// in paint(x, 1), the bottom half in paint(x, 2). The ▜ above the left leg
// can't hold three colors, so `how` picks its compromise: fill (what the
// patch does), notch, corner, bottom or elbow.
const split = (paint, how = "fill") => ({ paint, split: how });

const TRANS = ["91,206,250", "245,169,184", "255,255,255"];
const BI = ["214,2,112", "155,79,150", "0,56,168"];

const variants = {
  "original orange": `(x,y)=>"rgb(215,119,87)"`,
  "rainbow vivid": rainbow(0),
  "rainbow bright": rainbow(60),
  "rainbow soft": rainbow(100),
  "rainbow light": rainbow(130),
  "rainbow pastel (current)": rainbow(160),
  sunset: gradient([
    [255, 94, 98],
    [255, 153, 102],
    [255, 214, 120],
  ]),
  "sunset deep": gradient([
    [120, 60, 200],
    [230, 70, 130],
    [255, 150, 80],
  ]),
  ocean: gradient([
    [60, 220, 200],
    [60, 140, 255],
    [150, 90, 255],
  ]),
  aurora: gradient([
    [80, 255, 160],
    [60, 200, 220],
    [170, 110, 255],
  ]),
  vaporwave: gradient([
    [255, 113, 206],
    [185, 103, 255],
    [1, 205, 254],
  ]),
  "cotton candy": gradient([
    [255, 160, 220],
    [200, 170, 255],
    [140, 210, 255],
  ]),
  fire: split(
    gradient(
      [
        [255, 230, 90],
        [255, 140, 40],
        [220, 40, 40],
      ],
      "y/2",
    ),
  ),
  "lava lamp": gradient(
    [
      [255, 80, 120],
      [255, 170, 60],
      [255, 80, 120],
    ],
    "(x*0.7+y)/9",
  ),
  matrix: split(
    gradient(
      [
        [180, 255, 180],
        [40, 220, 90],
        [0, 120, 50],
      ],
      "y/2",
    ),
  ),
  "trans flag": rows(TRANS),
  "trans flag split": split(rows(TRANS)),
  "trans flag split notch": split(rows(TRANS), "notch"),
  "trans flag split corner": split(rows(TRANS), "corner"),
  "trans flag split bottom": split(rows(TRANS), "bottom"),
  "trans flag split elbow": split(rows(TRANS), "elbow"),
  "bi flag": rows(BI),
  "bi flag split": split(rows(BI)),
  "bi flag split notch": split(rows(BI), "notch"),
  "bi flag split corner": split(rows(BI), "corner"),
  "bi flag split bottom": split(rows(BI), "bottom"),
  "bi flag split elbow": split(rows(BI), "elbow"),
  candy: `(x,y)=>"rgb("+((x+y)%2?"255,255,255":"255,90,120")+")"`,
  gold: gradient(
    [
      [255, 240, 170],
      [230, 180, 60],
      [180, 120, 30],
    ],
    "(x+y*1.5)/12",
  ),
};

// The default pose as the engine lays it out: [glyphs, column, row, on].
// `eyes` spans draw on the dark clawd_background.
const SPANS = [
  [" ▐", 0, 0],
  ["▛███▛█", 2, 0, "eyes"],
  ["▝▜", 0, 1],
  ["█████", 2, 1, "eyes"],
  ["█▀", 7, 1],
  [" ▝▝   ▝▝ ", 0, 2],
];

const ansi = (rgb, bg) =>
  `\x1b[${bg ? 48 : 38};2;${rgb
    .replace(/^rgb\(|\)$/g, "")
    .split(",")
    .join(";")}m`;

const draw = ({ paint, split }) => {
  const lines = ["", "", ""];
  for (const [glyphs, column, row, on] of SPANS) {
    let last;
    for (const [i, ch] of Array.from(glyphs).entries()) {
      const color = ch === " " && last ? last : paint(column + i, row);
      last = color;
      if (
        split &&
        row === 1 &&
        (ch === "█" || (ch === "▜" && split === "fill"))
      ) {
        lines[row] +=
          ansi(color) + ansi(paint(column + i, 2), true) + "▀\x1b[0m";
        continue;
      }
      if (split === "elbow" && row === 1 && ch === "▜") {
        lines[row] +=
          ansi(paint(column + i, 2)) + ansi(color, true) + "▗\x1b[0m";
        continue;
      }
      if (split === "bottom" && row === 1 && ch === "▜") {
        lines[row] += ansi(paint(column + i, 2)) + "▜\x1b[0m";
        continue;
      }
      if (split === "notch" && row === 1 && ch === "▜") {
        lines[row] += ansi(color) + "▀\x1b[0m";
        continue;
      }
      lines[row] +=
        ansi(color) + (on ? ansi("rgb(0,0,0)", true) : "") + ch + "\x1b[0m";
    }
  }
  return lines;
};

const filter = process.argv[2]?.toLowerCase();
const picked = Object.entries(variants).filter(
  ([name]) => !filter || name.includes(filter),
);
const showSource = picked.length <= 3;

for (const [name, source] of picked) {
  const art = draw(
    typeof source === "string"
      ? { paint: eval(source) }
      : { ...source, paint: eval(source.paint) },
  );
  console.log(`  ${art[0]}    \x1b[1m${name}\x1b[0m`);
  console.log(
    `  ${art[1]}    \x1b[1mClaude Code\x1b[0m \x1b[2mv2.1.322\x1b[0m`,
  );
  console.log(`  ${art[2]}`);
  if (showSource) console.log(`\n  \x1b[2m${source.paint ?? source}\x1b[0m`);
  console.log();
}
if (!showSource)
  console.log(
    "\x1b[2mPass a name (e.g. `sunset`) to also print its paint source for npm.nix.\x1b[0m",
  );
