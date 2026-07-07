open! Core
open Virtual_dom

(** The dashboard's shared visual vocabulary: named inline-style tokens every
    pane draws from.

    This project has no [ppx_css] dependency, so [{%html| |}]'s [style="..."]
    attribute is unavailable (it desugars to [ppx_css]). Styles are instead
    plain string [style] attributes built with {!Vdom.Attr.create}.
    Collecting them here — rather than sprinkling literals through the panes
    — is what keeps the colors, spacing, and fonts coherent: one dense,
    data-first dev-tool look across the whole page.

    Panes interpolate these straight into their markup as attributes:
    {[
      {%html|
        <div %{Styles.panel}>
          <div %{Styles.panel_heading}>#{title}</div>
          <span %{Styles.metric_value}>%{live_words#Int}</span>
        </div>
      |}
    ]}

    The lowercase-string values ({!bg_page}, {!accent}, {!bar_fill}, ...) are
    the raw palette, exposed so a pane can build a one-off style (e.g. a bar
    width it computes at render time) from the same tokens the shared attrs
    use. Prefer the {!Vdom.Attr.t} tokens when one already fits. *)

(** {1 Raw tokens} *)

(** Monospace stack — everything on this dashboard is numbers and labels, so
    the whole page is monospaced for column alignment. *)
let font_stack = "'JetBrains Mono', 'SF Mono', Menlo, Consolas, monospace"

(** Page backdrop: near-black, easy on the eyes. *)
let bg_page = "#0d1117"

(** Panel/card surface, one step lighter than the page. *)
let bg_panel = "#161b22"

(** Empty-track fill behind a bar. *)
let bg_track = "#21262d"

(** Hairline borders between surfaces and rows. *)
let border_color = "#30363d"

(** Default body text. *)
let text_primary = "#e6edf3"

(** Labels, units, and secondary text. *)
let text_muted = "#8b949e"

(** Links, headings, and highlighted numbers. *)
let accent = "#58a6ff"

(** Histogram / sparkline bar color. *)
let bar_fill = "#3fb950"

(** {1 Composed attributes} *)

(** The page root: full-height dark backdrop, monospaced, tight leading. A
    flex column so the grid below can grow to fill the viewport. Put this on
    the outermost [<div>]. *)
let page =
  Vdom.Attr.create
    "style"
    [%string
      "margin: 0; min-height: 100vh; box-sizing: border-box; padding: 16px; \
       display: flex; flex-direction: column; background: %{bg_page}; \
       color: %{text_primary}; font-family: %{font_stack}; font-size: 13px; \
       line-height: 1.4;"]
;;

(** The grid the panes sit in: two equal-width columns, equal-height rows,
    and [flex: 1] so it fills the remaining viewport height — every pane is
    the same size and the whole thing fills the screen. [minmax(0, 1fr)] lets
    cells shrink instead of overflowing. *)
let grid =
  Vdom.Attr.create
    "style"
    "flex: 1 1 auto; display: grid; grid-template-columns: repeat(2, \
     minmax(0, 1fr)); grid-auto-rows: 1fr; gap: 12px;"
;;

(** A single pane surface: bordered card that fills its grid cell (so all
    panes are the same size); its own content scrolls if it overflows. Wrap
    each pane's contents in a [<div>] carrying this. *)
let panel =
  Vdom.Attr.create
    "style"
    [%string
      "height: 100%; box-sizing: border-box; overflow: auto; background: \
       %{bg_panel}; border: 1px solid %{border_color}; border-radius: 6px; \
       padding: 12px 14px;"]
;;

(** A pane's title line: small, muted, uppercase, letter-spaced — a dev-tool
    section header, not a document heading. *)
let panel_heading =
  Vdom.Attr.create
    "style"
    [%string
      "margin: 0 0 10px 0; font-size: 11px; font-weight: 600; \
       text-transform: uppercase; letter-spacing: 0.08em; color: \
       %{text_muted};"]
;;

(** A big headline number (e.g. current live-words). Tabular figures keep
    digits from jittering as the value ticks. *)
let metric_value =
  Vdom.Attr.create
    "style"
    [%string
      "font-size: 22px; font-weight: 600; color: %{accent}; \
       font-variant-numeric: tabular-nums;"]
;;

(** Any inline number in running text or a table: monospace, tabular figures,
    so columns of digits line up. *)
let mono_number =
  Vdom.Attr.create
    "style"
    [%string
      "font-family: %{font_stack}; font-variant-numeric: tabular-nums; \
       color: %{text_primary};"]
;;

(** Secondary text: labels, units, "n snapshots" captions. *)
let muted =
  Vdom.Attr.create "style" [%string "color: %{text_muted}; font-size: 12px;"]
;;

(** The empty track a bar is drawn on. Give it an explicit height and pair it
    with a child carrying {!bar} whose width encodes the value. *)
let bar_track =
  Vdom.Attr.create
    "style"
    [%string
      "background: %{bg_track}; border-radius: 3px; height: 12px; width: \
       100%; overflow: hidden;"]
;;

(** The filled portion of a bar. A pane sets its [width] itself (computed
    from the datum), composing this with an inline [width: N%] attribute. *)
let bar =
  Vdom.Attr.create
    "style"
    [%string "background: %{bar_fill}; height: 100%; border-radius: 3px;"]
;;

(** A dense data table: full width, collapsed borders, monospaced cells. *)
let table =
  Vdom.Attr.create
    "style"
    [%string
      "width: 100%; border-collapse: collapse; font-family: %{font_stack}; \
       font-size: 12px;"]
;;

(** A table header cell: left-aligned, muted, with an underline rule. *)
let table_header_cell =
  Vdom.Attr.create
    "style"
    [%string
      "text-align: left; padding: 4px 8px; color: %{text_muted}; \
       font-weight: 600; border-bottom: 1px solid %{border_color};"]
;;

(** A table body cell: tight padding, tabular figures, hairline row rule. *)
let table_cell =
  Vdom.Attr.create
    "style"
    [%string
      "padding: 4px 8px; border-bottom: 1px solid %{border_color}; \
       font-variant-numeric: tabular-nums; color: %{text_primary};"]
;;
