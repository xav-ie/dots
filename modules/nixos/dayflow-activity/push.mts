/**
 * Send Home Assistant the current Dayflow card from nox or praesidium, and
 * copy praesidium's blocks into nox's Dayflow timeline (see syncToNox).
 *
 * Each machine's screen counts as in use during a minute when one of its
 * frames differs from the frame before it by more than THRESHOLD bits of a
 * 16x16 average hash. The hash is coarse enough that a screen left alone,
 * menu bar clock included, measures 0 bits, while typing in a terminal moves
 * 5 to 15 and other use 30 or more. The current card comes from the machine
 * whose screen changed last. A minute both machines cover goes to a non-Idle
 * card over an Idle one, then to the machine in use then, then to the
 * later-started card. praesidium's frames are the ones dayflow-linux keeps
 * when the screen changes; nox's come from Dayflow's recordings, readable
 * only once a 10 minute segment is finished, so nox's activity lags by up to
 * 10 minutes.
 */

import { execFileSync, spawnSync } from "node:child_process";
import {
  existsSync,
  globSync,
  readFileSync,
  statSync,
  writeFileSync,
} from "node:fs";
import { join } from "node:path";
import { DatabaseSync } from "node:sqlite";

type Source = "nox" | "praesidium";

interface Card {
  category: string;
  title: string;
  start_ts: number;
  end_ts: number;
  day: string;
}

interface SourcedCard extends Card {
  source: Source;
}

interface Machine {
  /** Hex of the last frame's hash, compared with the next run's first frame. */
  hash?: string;
  /** Unix minutes in which the screen changed. */
  minutes?: number[];
  /** praesidium: the last hashed frame, as `<day>/<HHMMSS>.jpg`. */
  seen?: string;
  /** nox: the last hashed recording segment's file name. */
  segment?: string;
}

type Activity = Record<Source, Machine>;

const THRESHOLD = 8;
const KEEP_SECONDS = 36 * 3600;
const STALE_SECONDS = 30 * 60;
const NOX_DIR = "$HOME/Library/Application Support/Dayflow";
const WEBHOOK = "http://127.0.0.1:8123/api/webhook/dayflow-activity";
const HASH_FILTER = [
  "-vf",
  "scale=16:16:flags=area,format=gray",
  "-f",
  "rawvideo",
  "-",
];
const MAX_BUFFER = 256 * 1024 * 1024;

function env(name: string): string {
  const value = process.env[name];
  if (!value) throw new Error(`${name} is not set`);
  return value;
}

const PRAE_DB = env("PRAE_DB");
const PRAE_FRAMES = env("PRAE_FRAMES");
const STATE = env("STATE_DIRECTORY");
const SSH = [
  "-o",
  "BatchMode=yes",
  "-o",
  "IdentityAgent=none",
  "-o",
  "IdentitiesOnly=yes",
  "-o",
  "ConnectTimeout=10",
  "-i",
  env("SSH_KEY"),
  "nox",
];

const now = () => Date.now() / 1000;

function run(cmd: string, args: string[]): Buffer {
  return execFileSync(cmd, args, {
    maxBuffer: MAX_BUFFER,
    stdio: ["ignore", "pipe", "pipe"],
  });
}

/** 16x16 average hashes of consecutive 256 byte grayscale frames. */
function hashes(raw: Buffer): bigint[] {
  const out: bigint[] = [];
  for (let i = 0; i + 256 <= raw.length; i += 256) {
    const px = raw.subarray(i, i + 256);
    const avg = px.reduce((a, v) => a + v, 0) / 256;
    let h = 0n;
    px.forEach((v, j) => {
      if (v >= avg) h |= 1n << BigInt(j);
    });
    out.push(h);
  }
  return out;
}

function distance(a: bigint, b: bigint): number {
  let n = 0;
  for (let x = a ^ b; x; x &= x - 1n) n++;
  return n;
}

/** Record the minutes in which frames changed the screen. */
function mark(machine: Machine, frames: [ts: number, hash: bigint][]): void {
  let prev =
    machine.hash === undefined ? undefined : BigInt(`0x${machine.hash}`);
  const minutes = new Set(machine.minutes);
  for (const [ts, h] of frames) {
    if (prev !== undefined && distance(prev, h) > THRESHOLD)
      minutes.add(Math.floor(ts / 60));
    prev = h;
  }
  const cutoff = Math.floor((now() - KEEP_SECONDS) / 60);
  machine.hash = prev?.toString(16);
  machine.minutes = [...minutes]
    .filter((m) => m >= cutoff)
    .sort((a, b) => a - b);
}

/** Hash the frames dayflow-linux saved since the last run. */
function scanPrae(machine: Machine): void {
  const seen = machine.seen ?? "";
  const settled = (now() - 5) * 1000;
  const fresh = globSync("*/*.jpg", { cwd: PRAE_FRAMES })
    .filter(
      (key) => key > seen && statSync(join(PRAE_FRAMES, key)).mtimeMs < settled,
    )
    .sort();
  const last = fresh.at(-1);
  if (!last) return;
  const listing = join(STATE, "frames.txt");
  writeFileSync(
    listing,
    fresh.map((key) => `file '${join(PRAE_FRAMES, key)}'\n`).join(""),
  );
  const hs = hashes(
    run("ffmpeg", [
      "-v",
      "error",
      "-f",
      "concat",
      "-safe",
      "0",
      "-i",
      listing,
      ...HASH_FILTER,
    ]),
  );
  if (hs.length !== fresh.length)
    throw new Error(`${fresh.length} frames gave ${hs.length} hashes`);
  mark(
    machine,
    fresh.map((key, i) => {
      const [, y, mo, d, h, mi, s] =
        /^(\d+)-(\d+)-(\d+)\/(\d\d)(\d\d)(\d\d)\.jpg$/.exec(key) ?? [];
      const ts = new Date(+y!, +mo! - 1, +d!, +h!, +mi!, +s!).getTime() / 1000;
      return [ts, hs[i]!];
    }),
  );
  machine.seen = last;
}

function noxQuery<T>(sql: string): T[] {
  const out = run("ssh", [
    ...SSH,
    `sqlite3 -init /dev/null -readonly -json "${NOX_DIR}/chunks.sqlite" "${sql}"`,
  ]);
  return JSON.parse(out.toString() || "[]") as T[];
}

/** Hash the recording segments Dayflow finished since the last run. */
function scanNox(machine: Machine): void {
  const seen = machine.segment ?? "";
  const rows = noxQuery<{
    file_path: string;
    frame_index: number;
    captured_at: number;
  }>(
    "SELECT file_path, frame_index, captured_at FROM screenshots " +
      `WHERE captured_at > ${Math.floor(now() - KEEP_SECONDS)} ` +
      "AND is_deleted = 0 AND frame_index IS NOT NULL",
  );
  const segments = new Map<string, Map<number, number>>();
  for (const row of rows) {
    const name = row.file_path.split("/").at(-1)!;
    if (name <= seen) continue;
    if (!segments.has(name)) segments.set(name, new Map());
    segments.get(name)!.set(row.frame_index, row.captured_at);
  }
  const names = [...segments.keys()].sort();
  for (const name of names) {
    const stream = spawnSync(
      "ssh",
      [
        ...SSH,
        `ffmpeg -v error -i "${NOX_DIR}/recordings/${name}" ${HASH_FILTER.join(" ")}`,
      ],
      { maxBuffer: MAX_BUFFER },
    );
    if (stream.status !== 0) {
      // Still being recorded: the mp4 has no index until it ends.
      if (name === names.at(-1)) break;
      console.error(`nox ${name}: ${stream.stderr.toString().trim()}`);
      machine.segment = name;
      continue;
    }
    const stamps = segments.get(name)!;
    mark(
      machine,
      hashes(stream.stdout).flatMap((h, i): [number, bigint][] => {
        const ts = stamps.get(i);
        return ts === undefined ? [] : [[ts, h]];
      }),
    );
    machine.segment = name;
  }
}

function noxOnline(): boolean {
  const status = JSON.parse(
    run("tailscale", ["status", "--json"]).toString(),
  ) as {
    Peer?: Record<string, { HostName?: string; Online?: boolean }>;
  };
  return Object.values(status.Peer ?? {}).some(
    (p) => p.HostName === "nox" && p.Online,
  );
}

/** Every card on nox's newest Dayflow day. */
function noxCards(): Card[] {
  const own = `is_deleted = 0 AND json_extract(metadata, '${SYNCED}') IS NULL`;
  return noxQuery<Card>(
    "SELECT category, title, start_ts, end_ts, day FROM timeline_cards " +
      `WHERE ${own} AND day = (SELECT day FROM timeline_cards ` +
      `WHERE ${own} ORDER BY end_ts DESC LIMIT 1) ORDER BY start_ts`,
  );
}

const SYNCED = "$.praesidium";
const SYNC_SECONDS = 3 * 24 * 3600;

const sqlText = (s: string | null) =>
  s === null ? "NULL" : `'${s.replaceAll("'", "''")}'`;

/** "9:45 PM", the clock string Dayflow stores beside each timestamp. */
function clock(ts: number): string {
  const d = new Date(ts * 1000);
  const h = d.getHours() % 12 || 12;
  const m = String(d.getMinutes()).padStart(2, "0");
  return `${h}:${m} ${d.getHours() < 12 ? "AM" : "PM"}`;
}

/**
 * Copy praesidium's blocks into nox's Dayflow timeline beside nox's own
 * cards, each marked with its block's start in metadata.praesidium.
 * Dayflow soft-deletes every card overlapping a batch it analyzes, so a
 * copy deleted after a later overlapping batch is put back, while one
 * deleted with no such batch was deleted by hand and stays deleted.
 */
function syncToNox(): void {
  if (!existsSync(PRAE_DB)) return;
  const db = new DatabaseSync(PRAE_DB, { readOnly: true });
  let blocks: (Card & { summary: string; app: string; activities: string })[];
  try {
    blocks = db
      .prepare(
        `
        SELECT start_ts, end_ts, title, summary, category, app, activities,
          date(start_ts - 4 * 3600, 'unixepoch', 'localtime') AS day
        FROM blocks
        WHERE status = 'done' AND category != '' AND start_ts > ?
        ORDER BY start_ts`,
      )
      .all(Math.floor(now() - SYNC_SECONDS)) as unknown as typeof blocks;
  } finally {
    db.close();
  }
  const copies = noxQuery<{
    block: number;
    is_deleted: number;
    overrun: number;
  }>(
    `SELECT json_extract(c.metadata, '${SYNCED}') AS block, c.is_deleted, ` +
      "EXISTS(SELECT 1 FROM analysis_batches b WHERE b.created_at > c.created_at " +
      "AND b.batch_start_ts < c.end_ts AND b.batch_end_ts > c.start_ts) AS overrun " +
      `FROM timeline_cards c WHERE json_extract(c.metadata, '${SYNCED}') IS NOT NULL ` +
      "ORDER BY c.id",
  );
  const latest = new Map(copies.map((c) => [c.block, c]));
  const missing = blocks.filter((b) => {
    const copy = latest.get(b.start_ts);
    return !copy || (copy.is_deleted === 1 && copy.overrun === 1);
  });
  if (missing.length === 0) return;

  const rows = missing.map((b) => {
    let activities: { title?: string; summary?: string }[] = [];
    try {
      activities = JSON.parse(b.activities || "[]") as typeof activities;
    } catch {
      activities = [];
    }
    const detail = activities
      .map((a) => [a.title, a.summary].filter(Boolean).join(": "))
      .join("\n\n");
    const metadata = JSON.stringify({
      appSites: { primary: b.app, secondary: "praesidium" },
      distractions: [],
      praesidium: b.start_ts,
    });
    const offset = -new Date(b.start_ts * 1000).getTimezoneOffset() * 60;
    return `(${[
      sqlText(clock(b.start_ts)),
      sqlText(clock(b.end_ts)),
      b.start_ts,
      b.end_ts,
      sqlText(b.day),
      sqlText(b.title),
      sqlText(b.summary),
      sqlText(b.category),
      sqlText(detail || null),
      sqlText(metadata),
      offset,
    ].join(", ")})`;
  });
  const sql =
    ".timeout 10000\n" +
    "INSERT INTO timeline_cards (start, end, start_ts, end_ts, day, title, summary, " +
    "category, detailed_summary, metadata, utc_offset) VALUES\n" +
    rows.join(",\n") +
    ";\n";
  execFileSync(
    "ssh",
    [...SSH, `sqlite3 -init /dev/null "${NOX_DIR}/chunks.sqlite"`],
    { input: sql, maxBuffer: MAX_BUFFER, stdio: ["pipe", "pipe", "pipe"] },
  );
  console.log(`copied ${missing.length} praesidium block(s) to nox`);
}

/** Every finished block on praesidium's newest Dayflow day (which starts at 4 AM). */
function praeCards(): Card[] {
  if (!existsSync(PRAE_DB)) return [];
  const db = new DatabaseSync(PRAE_DB, { readOnly: true });
  try {
    return db
      .prepare(
        `
        WITH done AS (
          SELECT category, title, start_ts, end_ts,
            date(start_ts - 4 * 3600, 'unixepoch', 'localtime') AS day
          FROM blocks WHERE status = 'done' AND category != '')
        SELECT * FROM done
        WHERE day = (SELECT day FROM done ORDER BY end_ts DESC LIMIT 1)
        ORDER BY start_ts`,
      )
      .all() as unknown as Card[];
  } finally {
    db.close();
  }
}

function maxBy<T>(
  items: T[],
  key: (item: T) => number | boolean | (number | boolean)[],
): T | undefined {
  const rank = (item: T) => [key(item)].flat().map(Number);
  return items.reduce<T | undefined>((best, item) => {
    if (best === undefined) return item;
    const [a, b] = [rank(item), rank(best)];
    const i = a.findIndex((v, j) => v !== b[j]);
    return i !== -1 && a[i]! > b[i]! ? item : best;
  }, undefined);
}

/** The newest non-Idle card ending within 15 minutes of the newest, else the newest. */
function current(cards: SourcedCard[]): SourcedCard | undefined {
  const newest = maxBy(cards, (c) => c.end_ts);
  if (!newest) return undefined;
  const recent = cards.filter(
    (c) => c.end_ts >= newest.end_ts - 900 && c.category !== "Idle",
  );
  return maxBy(recent, (c) => c.end_ts) ?? newest;
}

async function main(): Promise<void> {
  const activityFile = join(STATE, "activity.json");
  const activity: Activity = existsSync(activityFile)
    ? (JSON.parse(readFileSync(activityFile, "utf8")) as Activity)
    : { nox: {}, praesidium: {} };

  try {
    scanPrae(activity.praesidium);
  } catch (e) {
    console.error(`praesidium frames: ${String(e)}`);
  }

  const noxFile = join(STATE, "nox");
  try {
    if (noxOnline()) {
      scanNox(activity.nox);
      syncToNox();
      writeFileSync(noxFile, JSON.stringify(noxCards()));
    }
  } catch (e) {
    console.error(`nox: ${String(e)}`);
  }
  writeFileSync(activityFile, JSON.stringify(activity));

  let cards: SourcedCard[] = praeCards().map((c) => ({
    ...c,
    source: "praesidium",
  }));
  if (existsSync(noxFile)) {
    const nox = JSON.parse(readFileSync(noxFile, "utf8")) as Card[];
    cards.push(...nox.map((c) => ({ ...c, source: "nox" as const })));
  }
  const newest = maxBy(cards, (c) => c.end_ts);
  if (!newest) return;
  cards = cards.filter((c) => c.day === newest.day);
  const used = {
    nox: new Set(activity.nox.minutes),
    praesidium: new Set(activity.praesidium.minutes),
  };

  const covering = new Map<number, SourcedCard[]>();
  for (const c of cards) {
    for (
      let m = Math.floor(c.start_ts / 60);
      m < Math.floor(c.end_ts / 60);
      m++
    ) {
      covering.set(m, [...(covering.get(m) ?? []), c]);
    }
  }
  const totals: Record<string, number> = {};
  for (const [m, cs] of covering) {
    const c = maxBy(cs, (c) => [
      c.category !== "Idle",
      used[c.source].has(m),
      c.start_ts,
    ])!;
    totals[c.category] = (totals[c.category] ?? 0) + 1;
  }

  const lastUse = (Object.keys(used) as Source[]).flatMap(
    (source): [Source, number][] => {
      const last = Math.max(...used[source]);
      return last * 60 >= now() - STALE_SECONDS ? [[source, last]] : [];
    },
  );
  const active = maxBy(lastUse, ([, last]) => last)?.[0];
  const card =
    (active && current(cards.filter((c) => c.source === active))) ??
    current(cards)!;
  const body = JSON.stringify({ ...card, totals });

  const lastFile = join(STATE, "last");
  if (existsSync(lastFile) && readFileSync(lastFile, "utf8") === body) return;
  const res = await fetch(WEBHOOK, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body,
    signal: AbortSignal.timeout(10_000),
  });
  if (!res.ok) throw new Error(`webhook: ${res.status} ${res.statusText}`);
  writeFileSync(lastFile, body);
}

await main();
