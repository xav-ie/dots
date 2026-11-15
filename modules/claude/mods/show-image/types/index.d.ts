// One placed image: its PNG (absent once newer images collapse it), its size
// in pixels, how many times taller than wide a terminal cell was when shown,
// the height asked for (absent to fill the terminal's width), the path it was
// shown from and its caption.
export type Shown = {
  png?: string;
  width: number;
  height: number;
  cell: number;
  rows?: number;
  path: string;
  caption: string;
};

declare module "claude-code" {
  interface PluginState {
    "show-image": { shown: Shaped<Record<string, Shown>> };
  }
}
