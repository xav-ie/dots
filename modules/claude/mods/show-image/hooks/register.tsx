import { atom, read, update } from "claude-code";
import type { EngineInterface, Register } from "claude-code";

import type { Shown } from "../types";

const TOOL = "mcp__show-image__show_image";
const MAX_ROWS = 50;
// Rows of the screen an image leaves for the prompt, status line and caption.
const CHROME_ROWS = 12;
// How many of the newest images stay drawn; older ones collapse to a line.
const KEEP = 3;

// Every image placed this session, by its transcript row id. Change the tag
// when Shown's fields change.
const shown = atom(
  { plugin: "show-image", key: "shown" } as const,
  {} as Record<string, Shown>,
  {
    shape: "shown-4",
  },
);

// A PNG's size, from its IHDR chunk (bytes 16 to 23).
const pngSize = (base64: string) => {
  const head = atob(base64.slice(0, 32));
  const word = (at: number) =>
    ((head.charCodeAt(at) << 24) |
      (head.charCodeAt(at + 1) << 16) |
      (head.charCodeAt(at + 2) << 8) |
      head.charCodeAt(at + 3)) >>>
    0;
  return { width: word(16), height: word(20) };
};

// The largest side an Image accepts, in pixels.
const MAX_SIDE = 4096;

// Claude's terminal from the pixel size it reports for Claude's pty
// (TIOCGWINSZ), found by walking up from the child to the first process
// holding a /dev/pts: how many times taller than wide a cell is, and the
// screen's size in pixels (no side over MAX_SIDE). A cell twice as tall as wide
// and a MAX_SIDE square screen where that fails (no /proc, no python3, or no
// pixels reported).
const MEASURE = `
import fcntl, os, struct, termios
p = os.getpid()
while p > 1:
    for fd in (0, 1, 2):
        try:
            tty = os.readlink(f"/proc/{p}/fd/{fd}")
        except OSError:
            continue
        if tty.startswith("/dev/pts/"):
            size = fcntl.ioctl(os.open(tty, os.O_RDONLY | os.O_NOCTTY), termios.TIOCGWINSZ, bytes(8))
            rows, columns, width, height = struct.unpack("HHHH", size)
            if rows and columns and width and height:
                print((height / rows) / (width / columns), width, height)
                raise SystemExit
    p = int(open(f"/proc/{p}/stat").read().rsplit(")", 1)[1].split()[1])
`;
const measure = async ($: EngineInterface) => {
  try {
    const { exitCode, stdout } = await $.process.run([
      "python3",
      "-c",
      MEASURE,
    ]);
    const [cell = 0, width = 0, height = 0] = stdout
      .trim()
      .split(" ")
      .map(Number);
    if (exitCode === 0 && cell > 0.5 && cell < 5 && width > 0 && height > 0)
      return {
        cell,
        width: Math.min(width, MAX_SIDE),
        height: Math.min(height, MAX_SIDE),
      };
  } catch {}
  return { cell: 2, width: MAX_SIDE, height: MAX_SIDE };
};

// Writes the picture at $1 to $0 as a PNG fitting $2 by $3 pixels: an SVG
// drawn by rsvg-convert at the largest size that fits (it has no size of its
// own worth keeping), anything else scaled down by ImageMagick, never
// enlarged. pngquant then cuts it to a palette,
// keeping the full colour PNG when it would be larger, would fall below the
// quality floor, or isn't installed.
const CONVERT = `
case $1 in
  *.svg|*.SVG) rsvg-convert --width "$2" --height "$3" --keep-aspect-ratio -f png "$1" > "$0.full" ;;
  *) magick -density 192 -background none "$1" -resize "$2x$3>" "png:$0.full" ;;
esac || exit 1
pngquant --quality 70-95 --speed 3 --skip-if-larger --force --output "$0" "$0.full" 2>/dev/null ||
  mv "$0.full" "$0"
rm -f "$0.full"
`;

// The picture at `path` as base64 PNG fitting the `screen`, compressed. $.process.run returns text, so the PNG is
// written to a temporary file, read back as bytes and then removed.
const readPng = async (
  $: EngineInterface,
  path: string,
  screen: { width: number; height: number },
) => {
  const converted = `/tmp/show-image-${Date.now()}.png`;
  const { exitCode, stderr } = await $.process.run([
    "sh",
    "-c",
    CONVERT,
    converted,
    path,
    String(screen.width),
    String(screen.height),
  ]);
  if (exitCode !== 0)
    throw new Error(`could not convert ${path}: ${stderr.trim()}`);
  const { base64 } = await $.fs.read(converted, { as: "bytes" });
  await $.process.run(["rm", "-f", converted]);
  return base64;
};

// The cells an image takes in a room `columns` wide and `rows` tall, keeping
// its aspect ratio: `rows` tall when asked, else the full width, and never
// larger than the room or taller than MAX_ROWS.
const fit = (image: Shown, room: { columns: number; rows: number }) => {
  const ratio = (image.cell * image.width) / image.height;
  let columns = image.rows ? image.rows * ratio : room.columns;
  columns = Math.min(
    columns,
    room.columns,
    Math.min(MAX_ROWS, room.rows) * ratio,
  );
  return {
    columns: Math.max(1, Math.round(columns)),
    rows: Math.max(1, Math.round(columns / ratio)),
  };
};

// Places the picture at `path` as a new transcript row, and drops the PNG of
// every image but the KEEP newest, so those rows collapse to a line.
const show = async (
  $: EngineInterface,
  path: string,
  rows: number | undefined,
  caption: string,
) => {
  const absolute = path.startsWith("/")
    ? path
    : `${await $.session.cwd()}/${path}`;
  const terminal = await measure($);
  const base64 = await readPng($, absolute, terminal);
  const { width, height } = pngSize(base64);
  if (!width || !height) throw new Error(`${absolute} is not a PNG`);
  const cell = terminal.cell;
  const id = `image-${Date.now()}`;
  await update($, shown, (all) => {
    const next = Object.entries({
      ...all,
      [id]: { png: base64, width, height, cell, rows, path: absolute, caption },
    });
    return Object.fromEntries(
      next.map(([key, image], at) =>
        at < next.length - KEEP
          ? [key, { ...image, png: undefined }]
          : [key, image],
      ),
    );
  });
  await $.ui.place({ id });
  return { width, height };
};

export const register: Register = (on) => {
  on("session.start", async ($, e, next) => {
    const started = await next(e);
    await $.tool.register({
      name: "show_image",
      description:
        "Show an image file (PNG, SVG, JPEG, WebP, GIF, PDF) inline in the terminal for the person to see; never open a browser. " +
        "Only the 3 newest stay drawn, so put candidates to compare in one labelled contact sheet (magick montage). " +
        "For a diagram, follow the diagrams skill first.",
      inputSchema: {
        type: "object",
        properties: {
          path: {
            type: "string",
            description: "Absolute path, or relative to the session directory",
          },
          rows: {
            type: "number",
            description:
              "Height in terminal rows, only to draw it smaller than the screen allows",
          },
          caption: {
            type: "string",
            description: "A short line drawn under the image",
          },
        },
        required: ["path"],
      },
      isDeferred: false,
    });
    await $.command.register({
      name: "image",
      description:
        "Show an image file inline: /image <path> [rows], filling the width without rows",
    });
    return started;
  });

  on("tool.call", { tool: TOOL }, async ($, e) => {
    // A tool call carries its arguments as the event's own fields.
    const input = e as unknown as {
      path: string;
      rows?: number;
      caption?: string;
    };
    try {
      const { width, height } = await show(
        $,
        input.path,
        input.rows,
        input.caption ?? "",
      );
      return {
        result: `Shown inline: ${input.path} (${width}x${height} px).`,
      };
    } catch (error) {
      return {
        deny: `show_image: ${error instanceof Error ? error.message : String(error)}`,
      };
    }
  }).catch(($, e, next) =>
    next.called ? next(e) : { deny: "show_image failed." },
  );

  on("command.run", { command: "image" }, async ($, e) => {
    const [path, rows] = e.args.trim().split(/\s+/);
    if (!path) return { text: "Usage: /image <path> [rows]" };
    try {
      await show($, path, Number(rows) || undefined, path);
      return { text: "" };
    } catch (error) {
      return {
        text: `/image: ${error instanceof Error ? error.message : String(error)}`,
      };
    }
  });

  on("ui.render", { component: "Placed" }, async ($, e, next) => {
    if (e.props.plugin !== "show-image") return next(e);
    const image = (await read($, shown))[e.props.id];
    // Image is a terminal element; other surfaces draw nothing for the row.
    if (!image || e.surface !== "terminal") return next(e);
    const { Box, Image, Text } = $.ui.resolve(e);
    if (!image.png)
      return (
        <Text dimColor>
          ▸ image: {image.caption || image.path} (collapsed for newer images)
        </Text>
      );
    // The whole picture fits on one screen, below the transcript's chrome.
    const { columns, rows } = fit(image, {
      columns: Math.max(1, (e.viewport?.columns ?? 100) - 2),
      rows: Math.max(1, (e.viewport?.rows ?? MAX_ROWS) - CHROME_ROWS),
    });
    return (
      <Box flexDirection="column" marginTop={1}>
        <Image
          source={{ png: image.png }}
          columns={columns}
          rows={rows}
          alt={image.caption || "image"}
        />
        {image.caption ? <Text dimColor>{image.caption}</Text> : null}
      </Box>
    );
  });
};
