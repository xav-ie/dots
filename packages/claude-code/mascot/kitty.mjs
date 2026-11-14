#!/usr/bin/env node
// Draws the mascot as a real image through the Kitty graphics protocol's
// Unicode placeholders (virtual placement + U+10EEEE cells), the only form
// a text-only renderer like Claude Code's could print.
//
//   kitty.mjs                 every variant, one cycle each, then still
//   kitty.mjs fire galaxy     only these
//   kitty.mjs --swap ...      double buffer two images instead of
//                             editing frame 1 in place (a=f,r=1)
//   kitty.mjs --png <file>    any PNG, scaled into the 9x3 cells

import { readFileSync } from "node:fs";
import {
  COLS,
  ESC,
  FPS,
  ROWS,
  VARIANTS,
  cell,
  command,
  create,
  editFrame,
  render,
} from "./variants.mjs";

const args = process.argv.slice(2);
const swap = args.includes("--swap");
const pngAt = args.indexOf("--png");
const names = args.filter(
  (a, i) => !a.startsWith("--") && (pngAt < 0 || i !== pngAt + 1),
);

const write = (out) => process.stdout.write(out);
const cells = (id, row) => {
  let line = `${ESC}[38;5;${id}m`;
  for (let col = 0; col < COLS; col++) line += cell(col, row);
  return `${line}${ESC}[39m`;
};

// ---- main ----------------------------------------------------------------

if (pngAt >= 0) {
  write(
    command(
      `a=T,U=1,f=100,i=1,c=${COLS},r=${ROWS.length},q=2`,
      readFileSync(args[pngAt + 1]),
    ),
  );
  for (let row = 0; row < ROWS.length; row++) console.log(`  ${cells(1, row)}`);
  process.exit(0);
}

const picked = Object.entries(VARIANTS).filter(
  ([n]) => !names.length || names.some((want) => n.includes(want)),
);
if (!picked.length)
  throw new Error(
    `no variant matches ${names.join(" ")}; have ${Object.keys(VARIANTS).join(", ")}`,
  );

// Each variant gets image ids 2i+1 (and 2i+2 as the swap buffer).
const shown = picked.map((_, i) => 2 * i + 1);
picked.forEach(([, v], i) => {
  write(create(shown[i], render(v.paint, 0)));
  if (swap) write(create(shown[i] + 1, render(v.paint, 0)));
});
const lines = [];
picked.forEach(([name], i) => {
  for (let row = 0; row < ROWS.length; row++)
    lines.push({ i, row, label: row === 1 ? `${ESC}[1m${name}${ESC}[0m` : "" });
  lines.push(null);
});
const draw = () =>
  lines
    .map((l) => (l ? `  ${cells(shown[l.i], l.row)}    ${l.label}` : ""))
    .join("\n") + "\n";
process.stdout.write(draw());

const start = Date.now();
const timer = setInterval(() => {
  const t = (Date.now() - start) / 1000;
  let live = false;
  picked.forEach(([, v], i) => {
    const at = Math.min(t, v.seconds);
    if (t <= v.seconds + 1 / FPS) live = true;
    else return;
    if (swap) {
      const hidden = shown[i] % 2 ? shown[i] + 1 : shown[i] - 1;
      write(editFrame(hidden, render(v.paint, at)));
      shown[i] = hidden;
    } else write(editFrame(shown[i], render(v.paint, at)));
  });
  if (swap)
    process.stdout.write(
      `${ESC}[?2026h${ESC}[${lines.length}F${draw()}${ESC}[?2026l`,
    );
  if (!live) clearInterval(timer);
}, 1000 / FPS);
