#!/usr/bin/env bun
// diagram <file.mmd|file.d2>: renders a diagram in the terminal's palette on a
// transparent background to <file>.svg, writes <file>.preview.png (over black,
// fitting PREVIEW pixels a side, small enough to read cheaply but large
// enough to judge text) and prints one line: both paths, the size and shape.
//
// Mermaid is drawn by beautiful-mermaid (no browser), whose SVG is made
// readable by rsvg-convert: it colours through CSS custom properties and
// color-mix(), which rsvg-convert ignores (and with them the whole stylesheet,
// font included), so every var() is written out as its colour and the font is
// set on the root element. D2 gets theme.d2 put in front of it.
//
// A Mermaid diagram is also checked for labels cut off at the picture's edge,
// overlapping each other or straddling a box's edge, measured with the width
// estimate beautiful-mermaid lays out with, so a clean diagram needs no look.
import { renderMermaidSVG } from "beautiful-mermaid";
// Not among the package's exports, so imported by path from the source Bun
// runs it from.
import { estimateTextWidth } from "./node_modules/beautiful-mermaid/src/styles.ts";

const PREVIEW = 1100;

// The dark terminal palette (modules/home/ghostty/themes/XDark.sh): bg is the
// terminal's background, only mixed into the faint colours below, since the
// picture itself is transparent.
const colors = {
  bg: "#000000",
  fg: "#f6f6ef",
  line: "#58d1eb",
  accent: "#58d1eb",
  muted: "#c4c5b5",
  surface: "#1a1a1a",
  border: "#9d65ff",
};
const FONT = "Inter, sans-serif";

// `fg` mixed into `bg` by `share`, as color-mix(in srgb, fg share, bg).
const mix = (share: number) => {
  const rgb = (hex: string) =>
    [1, 3, 5].map((at) => parseInt(hex.slice(at, at + 2), 16));
  const [fg, bg] = [rgb(colors.fg), rgb(colors.bg)];
  return `#${fg
    .map((channel, at) =>
      Math.round(channel * share + bg[at] * (1 - share))
        .toString(16)
        .padStart(2, "0"),
    )
    .join("")}`;
};

// Every property the SVG reads, as beautiful-mermaid derives it, except that
// message and edge labels (`_text-muted`) are as bright as the rest of the text.
const properties: Record<string, string> = {
  bg: colors.bg,
  fg: colors.fg,
  _text: colors.fg,
  "_text-sec": colors.muted,
  "_text-muted": colors.fg,
  "_text-faint": mix(0.25),
  _line: colors.line,
  _arrow: colors.accent,
  "_node-fill": colors.surface,
  "_node-stroke": colors.border,
  "_group-fill": colors.bg,
  "_group-hdr": mix(0.05),
  "_inner-stroke": mix(0.12),
  "_key-badge": mix(0.1),
};

const fail = (message: string): never => {
  console.error(`diagram: ${message}`);
  process.exit(1);
};

const mermaid = (source: string) => {
  const unresolved = new Set<string>();
  const svg = renderMermaidSVG(source, {
    ...colors,
    font: "Inter",
    transparent: true,
  })
    .replace("<svg ", `<svg font-family="${FONT}" `)
    .replace(/@import[^;]*;/g, "")
    .replace(/var\(--([\w-]+)\)/g, (reference, name: string) => {
      if (name in properties) return properties[name];
      unresolved.add(name);
      return reference;
    });
  if (unresolved.size)
    fail(`colours left unresolved: ${[...unresolved].join(", ")}`);
  return svg;
};

const d2 = async (source: string) => {
  const theme = await Bun.file(`${import.meta.dir}/theme.d2`).text();
  const run = Bun.spawnSync(["d2", "--layout", "dagre", "-", "-"], {
    stdin: new TextEncoder().encode(`${theme}\n${source}`),
  });
  if (run.exitCode !== 0) fail(run.stderr.toString().trim());
  return run.stdout.toString();
};

type Box = { x0: number; y0: number; x1: number; y1: number };

const decode = (text: string) =>
  text
    .replace(/<[^>]*>/g, "")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'")
    .replace(/&amp;/g, "&");

const attribute = (tag: string, name: string) =>
  tag.match(new RegExp(`\\s${name}="([^"]*)"`))?.[1];

// Problems with the labels of a Mermaid SVG, as lines to print.
const check = (svg: string) => {
  const [, , viewWidth = 0, viewHeight = 0] = (attribute(svg, "viewBox") ?? "")
    .split(/\s+/)
    .map(Number);
  const SLACK = 2;
  // Markers in <defs> are drawn at their own origin, not where they sit.
  const body = svg.replace(/<defs>[\s\S]*?<\/defs>/g, "");
  const labels = [...body.matchAll(/<text([^>]*)>([\s\S]*?)<\/text>/g)].map(
    ([, tag, content]) => {
      const lines = content.includes("<tspan")
        ? [...content.matchAll(/<tspan[^>]*>([\s\S]*?)<\/tspan>/g)].map(
            ([, line]) => decode(line),
          )
        : [decode(content)];
      const size = Number(attribute(tag, "font-size") ?? 11);
      const weight = Number(attribute(tag, "font-weight") ?? 400);
      const width = Math.max(
        ...lines.map((line) => estimateTextWidth(line, size, weight)),
      );
      const x = Number(attribute(tag, "x") ?? 0);
      const y =
        Number(attribute(tag, "y") ?? 0) + Number(attribute(tag, "dy") ?? 0);
      const anchor = attribute(tag, "text-anchor") ?? "start";
      const x0 =
        anchor === "middle" ? x - width / 2 : anchor === "end" ? x - width : x;
      return {
        text: lines.join(" "),
        box: {
          x0,
          x1: x0 + width,
          y0: y - size,
          y1: y - size + lines.length * size * 1.2,
        },
      };
    },
  );
  // Boxes (rects, and polygons such as notes by their bounds), and whether
  // each is filled, so hides the lines beneath it.
  const filled = (tag: string) =>
    !["none", "transparent"].includes(attribute(tag, "fill") ?? "black");
  const rects = [
    ...[...body.matchAll(/<rect([^>]*)>/g)].map(([, tag]) => {
      const x0 = Number(attribute(tag, "x") ?? 0);
      const y0 = Number(attribute(tag, "y") ?? 0);
      return {
        x0,
        y0,
        x1: x0 + Number(attribute(tag, "width") ?? 0),
        y1: y0 + Number(attribute(tag, "height") ?? 0),
        filled: filled(tag),
      };
    }),
    ...[...body.matchAll(/<polygon([^>]*)>/g)].map(([, tag]) => {
      const points = (attribute(tag, "points") ?? "")
        .split(/[\s,]+/)
        .filter(Boolean)
        .map(Number);
      const xs = points.filter((_, at) => at % 2 === 0);
      const ys = points.filter((_, at) => at % 2 === 1);
      return {
        x0: Math.min(...xs),
        y0: Math.min(...ys),
        x1: Math.max(...xs),
        y1: Math.max(...ys),
        filled: filled(tag),
      };
    }),
  ];
  // A sequence diagram's lifelines, drawn under its labels.
  const lifelines = [...body.matchAll(/<line class="lifeline"([^>]*)>/g)].map(
    ([, tag]) => ({
      actor: attribute(tag, "data-actor") ?? "",
      x: Number(attribute(tag, "x1") ?? 0),
      y0: Number(attribute(tag, "y1") ?? 0),
      y1: Number(attribute(tag, "y2") ?? 0),
    }),
  );
  const overlap = (a: Box, b: Box) =>
    a.x0 < b.x1 - SLACK &&
    b.x0 < a.x1 - SLACK &&
    a.y0 < b.y1 - SLACK &&
    b.y0 < a.y1 - SLACK;
  const inside = (a: Box, b: Box) =>
    a.x0 >= b.x0 - SLACK &&
    a.x1 <= b.x1 + SLACK &&
    a.y0 >= b.y0 - SLACK &&
    a.y1 <= b.y1 + SLACK;
  const problems: string[] = [];
  for (const [at, { text, box }] of labels.entries()) {
    const edges = [
      box.x0 < -SLACK && "left",
      box.x1 > viewWidth + SLACK && "right",
      box.y0 < -SLACK && "top",
      box.y1 > viewHeight + SLACK && "bottom",
    ].filter(Boolean);
    if (edges.length)
      problems.push(`"${text}" is cut off at the ${edges.join(" and ")} edge`);
    for (const other of labels.slice(at + 1))
      if (overlap(box, other.box))
        problems.push(`"${text}" overlaps "${other.text}"`);
    if (rects.some((rect) => overlap(box, rect) && !inside(box, rect)))
      problems.push(`"${text}" runs over the edge of a box`);
    if (!rects.some((rect) => rect.filled && inside(box, rect)))
      for (const line of lifelines)
        if (
          line.x > box.x0 + SLACK &&
          line.x < box.x1 - SLACK &&
          line.y0 < box.y1 &&
          box.y0 < line.y1
        )
          problems.push(
            `"${text}" is struck through by ${line.actor}'s lifeline`,
          );
  }
  return problems;
};

const input = process.argv[2] ?? fail("usage: diagram <file.mmd|file.d2>");
const stem = input.replace(/\.(mmd|d2)$/, "");
if (stem === input) fail(`${input}: expected a .mmd or .d2 file`);
const source = await Bun.file(input).text();
const isMermaid = !/\.d2$/.test(input);
const svg = isMermaid ? mermaid(source) : await d2(source);
await Bun.write(`${stem}.svg`, svg);

const preview = Bun.spawnSync([
  "sh",
  "-c",
  'rsvg-convert --zoom 2 "$0" | magick - -background black -flatten -resize "$1x$1" "$2" && magick identify -format "%w %h" "$2"',
  `${stem}.svg`,
  String(PREVIEW),
  `${stem}.preview.png`,
]);
if (preview.exitCode !== 0) fail(preview.stderr.toString().trim());
const [width, height] = preview.stdout.toString().split(" ").map(Number);
const ratio = width >= height ? width / height : height / width;
console.log(
  `${stem}.svg, preview ${stem}.preview.png ${width}x${height}: ` +
    `${ratio.toFixed(1)}:1 ${width >= height ? "wide" : "tall"}`,
);
if (isMermaid) {
  const problems = check(svg);
  console.log(
    problems.length
      ? `labels: ${problems.slice(0, 6).join("; ")}`
      : "labels: none cut off or overlapping",
  );
}
