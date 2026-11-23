---
name: diagrams
description: Draw a diagram as an image (architecture with nested groups, or a diagram too large or detailed for text art) and show it inline with show_image. Use when the person asks for an image or a diagram the reply's mermaid text art can't carry; a small flowchart, sequence, state, ER or class diagram, xychart, pie or gantt goes in the reply as a mermaid block instead.
---

# Diagrams for the terminal

A small diagram goes in the reply as a ` ```mermaid ` block, which prismantis
draws as colored text art: flowcharts, sequence, state, class and ER diagrams,
`xychart-beta`, `pie` and `gantt`. It costs no tool call and copies as text.
Draw an image with these steps instead when the picture needs nested groups
(D2), more than about 12 nodes, more than 80 columns or lines (prismantis
leaves those as code), or when the person asks for an image.

1. **Decide the one question it answers.** At most about 12 nodes or messages
   and 3 groups (more is two diagrams). Labels name things in 1 to 4 words,
   with their real names, never shortened (labels get the room they need);
   code, flags and paths go in the reply. Draw the notation people expect: a
   protocol or request flow is a sequence diagram.

2. **Write it** in `/tmp/<name>/<name>.mmd` (Mermaid) or `.d2`, and read the
   source once against the subject before rendering: the order of events, and
   who sends, has or knows what at each point. Then run
   `diagram /tmp/<name>/<name>.mmd`. It writes the `.svg` and a
   `.preview.png`, and prints the shape and, for Mermaid, any label cut off,
   overlapping, running over a box or struck through by a lifeline. The palette,
   transparent background and fonts are built in: write no colours, themes,
   `%%{init}%%` or D2 `vars`.
   - Mermaid for `sequenceDiagram`, `stateDiagram-v2`, `erDiagram`,
     `classDiagram`, `xychart-beta` and `flowchart`. It is not Mermaid's own
     renderer: `rect` shading and per-item colours don't work, and a frame
     (`loop`, `alt`, `opt`, `par`) prints its keyword, so use one only when
     that is what it means. In a sequence, mark a change of state in the
     labels (`{Finished}` under handshake keys, `[data]` under traffic keys) or
     a `Note over A,B`, and draw messages one side sends in a row as one arrow.
   - D2 for architecture with nested groups: containers, `class: step` on
     nodes, `class: main` on the 1 to 3 that matter (yellow).

3. **Check it, and fix what fails**, rendering again; stop after about three
   rounds.
   - Shape: flowcharts, architecture and charts 2:1 to 4:1 wide; sequence,
     state, ER and class diagrams may be tall, up to about 1:2.
   - Labels: fix whatever `diagram` reports (move, shorten or reorder; a
     message crossing a lifeline usually means reordering participants).
   - Sequence, state, ER and class diagrams with a good shape and no label
     problems are done: don't read the preview. Read it only for flowcharts
     and D2 (crossing arrows, large empty areas, groups that overlap), or when
     a reported problem needs seeing to fix. D2 sets an edge label in a gap in
     its line; that is fine.

4. **Show it**: `show_image` with the `.svg` path, no `rows` (it fits the
   screen), and a caption stating the takeaway. In the reply, give the reading
   key (what brackets or highlights mean) and at most three things the picture
   left out, in a few lines. No closing offers unless the request was truly
   ambiguous.
