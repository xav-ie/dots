// The mascot as a Kitty graphics image inside Claude Code. npm.nix appends
// this to variants.mjs (exports stripped) and runs the result once as a
// function body, the first time the mascot draws: it uploads a random variant,
// plays one cycle, and returns what a mascot cell prints instead of its block
// glyph. It returns false where the terminal can't show Kitty graphics, and
// the block palettes draw as before.
//
//   CLAUDE_MASCOT_KITTY=1|0   force on or off (default: on in Ghostty, herdr,
//                             kitty and WezTerm, by TERM_PROGRAM, which SSH
//                             doesn't forward)
//   CLAUDE_MASCOT=<variant>   pick a variant instead of a random one

const env = process.env;
const supported =
  env.CLAUDE_MASCOT_KITTY !== undefined
    ? env.CLAUDE_MASCOT_KITTY !== "0"
    : process.stdout.isTTY &&
      (["ghostty", "herdr", "kitty", "WezTerm"].includes(env.TERM_PROGRAM) ||
        env.TERM === "xterm-kitty");
if (!supported) return false;

const variantNames = Object.keys(VARIANTS);
const variant =
  VARIANTS[env.CLAUDE_MASCOT] ??
  VARIANTS[variantNames[Math.floor(Math.random() * variantNames.length)]];

// A 24-bit id, carried by each placeholder cell's truecolor foreground. Its
// top byte is never 0, so it can't collide with ids other programs pick from
// the low range.
const id = 0x010000 + Math.floor(Math.random() * 0xfeffff);
const write = (out) => process.stdout.write(out);

// Images live per screen, and this first runs while the first frame is being
// built, before fullscreen mode switches to the alternate screen. Upload once
// that frame is out, so the image lands on the screen its placeholders are on.
setTimeout(() => {
  write(create(id, render(variant.paint, 0)));
  const start = Date.now();
  const timer = setInterval(() => {
    const t = Math.min((Date.now() - start) / 1000, variant.seconds);
    write(editFrame(id, render(variant.paint, t)));
    if (t >= variant.seconds) clearInterval(timer);
  }, 1000 / FPS);
  timer.unref?.();
}, 150).unref?.();

return { cell, color: `rgb(${id >> 16},${(id >> 8) & 255},${id & 255})` };
