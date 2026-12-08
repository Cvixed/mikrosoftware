"""
Generate publication-grade, clean engineering flowcharts & FSM diagrams
for STM32F411CEUx Bare-Metal Color Memory Pattern (Bab 4).

Outputs both 300-DPI PNG and crisp vector PDF for each figure, plus a combined
multi-page PDF portfolio in docs/diagrams/.
"""

import os
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import FancyBboxPatch, Polygon, Rectangle, FancyArrowPatch
from matplotlib.backends.backend_pdf import PdfPages

OUT_DIR = os.path.join(os.path.dirname(os.path.dirname(__file__)), "diagrams")
os.makedirs(OUT_DIR, exist_ok=True)

# Restrained, print-safe IEEE/academic palette
NAVY      = "#0F2942"
SLATE_DK  = "#1E293B"
SLATE_MD  = "#475569"
SLATE_LT  = "#CBD5E1"
BG_CARD   = "#F8FAFC"
BG_LANE   = "#F8FAFC"
BG_DEC    = "#FFFBEB"
AMBER     = "#B45309"
GREEN     = "#15803D"
BG_GREEN  = "#F0FDF4"
CRIMSON   = "#B91C1C"
BG_RED    = "#FEF2F2"
BLUE_ACC  = "#1D4ED8"
BG_BLUE   = "#EFF6FF"
WHITE     = "#FFFFFF"

FONT_SANS = "DejaVu Sans"
FONT_MONO = "DejaVu Sans Mono"


def setup_canvas(figsize, xlim, ylim):
    fig, ax = plt.subplots(figsize=figsize, dpi=300)
    fig.patch.set_facecolor(WHITE)
    ax.set_facecolor(WHITE)
    ax.set_xlim(xlim)
    ax.set_ylim(ylim)
    ax.set_aspect("equal")
    ax.axis("off")
    plt.subplots_adjust(left=0.01, right=0.99, top=0.99, bottom=0.01)
    return fig, ax


def draw_header_footer(ax, fig_code, title, subtitle, x0, x1, y_top, y_bot):
    # Top accent bar + title
    ax.text(x0 + 0.15, y_top - 0.18, fig_code, fontsize=8.5, fontweight="bold",
            color=BLUE_ACC, fontfamily=FONT_SANS, va="top", ha="left")
    ax.text(x0 + 0.15, y_top - 0.48, title, fontsize=12.5, fontweight="bold",
            color=NAVY, fontfamily=FONT_SANS, va="top", ha="left")
    ax.text(x0 + 0.15, y_top - 0.85, subtitle, fontsize=8.2,
            color=SLATE_MD, fontfamily=FONT_SANS, va="top", ha="left")
    ax.plot([x0 + 0.15, x1 - 0.15], [y_top - 1.15, y_top - 1.15],
            color=SLATE_LT, lw=1.0, zorder=1)
    # Footer rule + metadata
    ax.plot([x0 + 0.15, x1 - 0.15], [y_bot + 0.42, y_bot + 0.42],
            color=SLATE_LT, lw=0.8, zorder=1)
    ax.text(x0 + 0.15, y_bot + 0.22,
            "Color Memory Pattern  |  STM32F411CEUx (Cortex-M4F, 16 MHz HSI)  |  100% Bare-Metal ARM Thumb-2 Assembly",
            fontsize=7.0, color=SLATE_MD, fontfamily=FONT_SANS, va="center", ha="left")
    ax.text(x1 - 0.15, y_bot + 0.22, "Ref: ST RM0383 / PM0214",
            fontsize=7.0, color=SLATE_MD, fontfamily=FONT_MONO, va="center", ha="right")


def draw_terminal(ax, cx, cy, w, h, text, sub=None, bg=NAVY):
    patch = FancyBboxPatch(
        (cx - w / 2, cy - h / 2), w, h,
        boxstyle=f"round,pad=0,rounding_size={h * 0.48}",
        facecolor=bg, edgecolor=bg, lw=1.2, zorder=3
    )
    ax.add_patch(patch)
    if sub:
        ax.text(cx, cy + h * 0.16, text, fontsize=8.5, fontweight="bold",
                color=WHITE, fontfamily=FONT_SANS, ha="center", va="center", zorder=4)
        ax.text(cx, cy - h * 0.20, sub, fontsize=6.8,
                color="#CBD5E1", fontfamily=FONT_MONO, ha="center", va="center", zorder=4)
    else:
        ax.text(cx, cy, text, fontsize=8.5, fontweight="bold",
                color=WHITE, fontfamily=FONT_SANS, ha="center", va="center", zorder=4)


def draw_process(ax, cx, cy, w, h, title, detail=None,
                 border=SLATE_DK, fill=BG_CARD, accent=None, title_size=8.2, detail_size=6.8):
    patch = FancyBboxPatch(
        (cx - w / 2, cy - h / 2), w, h,
        boxstyle="round,pad=0,rounding_size=0.08",
        facecolor=fill, edgecolor=border, lw=1.15, zorder=3
    )
    ax.add_patch(patch)
    if accent:
        bar = Rectangle(
            (cx - w / 2 + 0.01, cy - h / 2 + 0.05), 0.10, h - 0.10,
            facecolor=accent, edgecolor="none", zorder=4
        )
        ax.add_patch(bar)
    tx = cx + (0.05 if accent else 0.0)
    if detail:
        lines = detail.split("\n")
        if len(lines) == 1:
            ax.text(tx, cy + h * 0.19, title, fontsize=title_size, fontweight="bold",
                    color=NAVY, fontfamily=FONT_SANS, ha="center", va="center", zorder=5)
            ax.text(tx, cy - h * 0.21, detail, fontsize=detail_size,
                    color=SLATE_MD, fontfamily=FONT_MONO, ha="center", va="center", zorder=5)
        else:
            ax.text(tx, cy + h * 0.27, title, fontsize=title_size, fontweight="bold",
                    color=NAVY, fontfamily=FONT_SANS, ha="center", va="center", zorder=5)
            ax.text(tx, cy - h * 0.15, detail, fontsize=detail_size,
                    color=SLATE_MD, fontfamily=FONT_MONO, ha="center", va="center",
                    linespacing=1.28, zorder=5)
    else:
        ax.text(tx, cy, title, fontsize=title_size, fontweight="bold",
                color=NAVY, fontfamily=FONT_SANS, ha="center", va="center", zorder=5)


def draw_decision(ax, cx, cy, w, h, text, border=AMBER, fill=BG_DEC, fontsize=7.6):
    pts = [(cx, cy + h / 2), (cx + w / 2, cy), (cx, cy - h / 2), (cx - w / 2, cy)]
    poly = Polygon(pts, closed=True, facecolor=fill, edgecolor=border, lw=1.2, zorder=3)
    ax.add_patch(poly)
    ax.text(cx, cy, text, fontsize=fontsize, fontweight="bold",
            color=SLATE_DK, fontfamily=FONT_SANS, ha="center", va="center",
            linespacing=1.18, zorder=4)


def draw_lane(ax, x, y, w, h, title, badge=None, border=SLATE_LT, fill="#FAFCFF"):
    rect = FancyBboxPatch(
        (x, y), w, h,
        boxstyle="round,pad=0,rounding_size=0.14",
        facecolor=fill, edgecolor=border, lw=1.0, linestyle="--", zorder=1
    )
    ax.add_patch(rect)
    ax.text(x + 0.18, y + h - 0.18, title, fontsize=8.4, fontweight="bold",
            color=NAVY, fontfamily=FONT_SANS, ha="left", va="top", zorder=2)
    if badge:
        ax.text(x + w - 0.18, y + h - 0.18, badge, fontsize=7.0, fontweight="bold",
                color=SLATE_MD, fontfamily=FONT_MONO, ha="right", va="top", zorder=2)


def route_ortho(ax, pts, color=SLATE_DK, lw=1.25, arrow=True, dashed=False,
                label=None, label_pos=None, label_color=None, label_bg=WHITE, label_size=6.9):
    ls = "--" if dashed else "-"
    if len(pts) < 2:
        return
    # Draw segments up to the last segment
    if len(pts) > 2:
        xs = [p[0] for p in pts[:-1]]
        ys = [p[1] for p in pts[:-1]]
        ax.plot(xs, ys, color=color, lw=lw, linestyle=ls, solid_joinstyle="miter", zorder=2)
    # Final segment (with or without arrowhead)
    p0, p1 = pts[-2], pts[-1]
    if arrow:
        arr = FancyArrowPatch(
            p0, p1,
            arrowstyle="-|>,head_length=5.5,head_width=3.2",
            color=color, lw=lw, linestyle=ls,
            shrinkA=0, shrinkB=0, zorder=4
        )
        ax.add_patch(arr)
    else:
        ax.plot([p0[0], p1[0]], [p0[1], p1[1]], color=color, lw=lw, linestyle=ls, zorder=2)

    if label and label_pos:
        ax.text(
            label_pos[0], label_pos[1], label,
            fontsize=label_size, fontweight="bold",
            color=label_color or color, fontfamily=FONT_SANS,
            ha="center", va="center",
            bbox=dict(boxstyle="round,pad=0.18", facecolor=label_bg, edgecolor="none", alpha=0.95),
            zorder=6
        )


def draw_state_card(ax, cx, cy, w, h, code, name, body_lines,
                    header_bg=NAVY, border=SLATE_DK, fill=WHITE):
    # Card body
    card = FancyBboxPatch(
        (cx - w / 2, cy - h / 2), w, h,
        boxstyle="round,pad=0,rounding_size=0.10",
        facecolor=fill, edgecolor=border, lw=1.25, zorder=3
    )
    ax.add_patch(card)
    # Header band
    hh = 0.42
    header = FancyBboxPatch(
        (cx - w / 2, cy + h / 2 - hh), w, hh,
        boxstyle="round,pad=0,rounding_size=0.10",
        facecolor=header_bg, edgecolor=border, lw=1.0, zorder=4
    )
    ax.add_patch(header)
    # Square off bottom edge of header
    cover = Rectangle((cx - w / 2 + 0.02, cy + h / 2 - hh), w - 0.04, 0.14,
                      facecolor=header_bg, edgecolor="none", zorder=4)
    ax.add_patch(cover)
    ax.text(cx - w / 2 + 0.14, cy + h / 2 - hh / 2, f"{code}  {name}",
            fontsize=7.9, fontweight="bold", color=WHITE,
            fontfamily=FONT_SANS, ha="left", va="center", zorder=5)
    # Body bullet lines
    y_start = cy + h / 2 - hh - 0.22
    step = (h - hh - 0.26) / max(len(body_lines), 1)
    for i, line in enumerate(body_lines):
        is_mono = line.startswith("[")
        ax.text(cx - w / 2 + 0.14, y_start - i * step, line,
                fontsize=6.5 if is_mono else 6.8,
                color=SLATE_MD if is_mono else SLATE_DK,
                fontfamily=FONT_MONO if is_mono else FONT_SANS,
                ha="left", va="center", zorder=5)


# =============================================================================
# FIGURE 4.1: Main Startup, Hardware Init & Non-Blocking Super-Loop Flowchart
# =============================================================================
def build_fig_4_1():
    fig, ax = setup_canvas((11.0, 8.2), (0, 14.0), (0, 10.4))
    draw_header_footer(
        ax,
        "FIGURE 4.1  —  SYSTEM BOOT & FOREGROUND ARCHITECTURE",
        "Startup Sequence, Peripheral Initialization, and Non-Blocking FSM Super-Loop",
        "Deterministic bare-metal boot from 0x08000000 (Reset_Handler) to foreground 7-state dispatcher (src/main.s)",
        0, 14.0, 10.4, 0
    )

    # Two tidy swimlanes: Left = Boot & Peripheral Init, Right = Foreground Super-Loop & Drivers
    draw_lane(ax, 0.25, 0.65, 5.45, 8.35, "1. Bare-Metal Boot & Hardware Init", "src/startup & drivers")
    draw_lane(ax, 6.00, 0.65, 7.75, 8.35, "2. Non-Blocking Foreground Super-Loop", "src/main.s (Zero Blocking)")

    # --- Left Column (cx = 2.975) ---
    lx = 2.975
    bw, bh = 4.65, 0.80

    draw_terminal(ax, lx, 8.10, 3.60, 0.56, "RESET (0x08000004)", "MSP = 0x20020000 | CPSID i")
    draw_process(ax, lx, 7.00, bw, bh, "SRAM Startup Initialization",
                 "Copy .data (Flash->RAM) | Zero .bss | DSB/ISB", accent=NAVY)
    draw_process(ax, lx, 5.88, bw, bh, "rcc_gpio_init()",
                 "HSI 16MHz | PA1-5 LED/BZ | PB6-7 I2C1 | PB12-15", accent=BLUE_ACC)
    draw_process(ax, lx, 4.76, bw, bh, "timers_init()",
                 "TIM5 1us | TIM2 1MHz PWM | TIM3 1ms (UIF=0)", accent=BLUE_ACC)
    draw_process(ax, lx, 3.64, bw, bh, "i2c1_init()  &  lcd_init()",
                 "100kHz (CCR=0x50, TRISE=0x11) | HD44780 4-bit", accent=BLUE_ACC)
    draw_process(ax, lx, 2.52, bw, bh, "exti_nvic_init()",
                 "EXTICR4=0x1111 | FTSR | TIM3(P1) EXTI(P2) | CPSIE i", accent=AMBER)
    draw_process(ax, lx, 1.38, bw, 0.72, "Initialize FSM State",
                 "fsm_state = STATE_IDLE (0) | fsm_entry_flag = 1", accent=GREEN, fill=BG_GREEN)

    # Vertical connectors left column
    ys_l = [(7.82, 7.40), (6.60, 6.28), (5.48, 5.16), (4.36, 4.04), (3.24, 2.92), (2.12, 1.74)]
    for y1, y2 in ys_l:
        route_ortho(ax, [(lx, y1), (lx, y2)])

    # Bridge from Left bottom to Right top
    route_ortho(ax, [(lx + bw / 2, 1.38), (5.85, 1.38), (5.85, 8.10), (7.05, 8.10)],
                color=NAVY, lw=1.4)

    # --- Right Column: Super-loop (cx = 9.55) ---
    rx = 9.55
    draw_process(ax, rx, 8.10, 5.00, 0.68, "main_fsm_loop: Read fsm_state",
                 "LDRB r0, [fsm_state]  ->  O(1) State Dispatch", accent=NAVY)

    # Dispatch decision diamond
    draw_decision(ax, rx, 6.80, 3.60, 1.00, "Dispatch Active\nfsm_state (0..6)?")

    route_ortho(ax, [(rx, 7.76), (rx, 7.30)])

    # 7 state handler mini-blocks in a crisp 2-column grid inside the right lane
    states = [
        (7.75, 5.42, "S0: IDLE", "Attract LEDs, seed TIM5"),
        (11.35, 5.42, "S1: GEN_PATTERN", "LFSR -> pattern_buf[L-1]"),
        (7.75, 4.42, "S2: SHOW_PATTERN", "Non-blocking LED + PWM"),
        (11.35, 4.42, "S3: WAIT_INPUT", "5000ms timeout + RT us"),
        (7.75, 3.42, "S4: CHECK_INPUT", "Compare vs pattern_buf"),
        (11.35, 3.42, "S5: LEVEL_UP", "Update HI, 3-note chime"),
    ]
    sw, sh = 3.10, 0.72
    for sx, sy, stitle, sdet in states:
        draw_process(ax, sx, sy, sw, sh, stitle, sdet, accent=BLUE_ACC, title_size=7.6, detail_size=6.3)
    # S6 centered below with clean breathing room above footer callout
    draw_process(ax, rx, 2.38, 4.30, 0.72, "S6: GAME_OVER",
                 "220Hz Error Tone (600ms) | 800ms Lockout -> IDLE",
                 border=CRIMSON, fill=BG_RED, accent=CRIMSON, title_size=7.8, detail_size=6.4)

    # Clean bus drop from Decision to State Grid
    route_ortho(ax, [(rx, 6.30), (rx, 6.02)], arrow=False)
    ax.plot([7.75, 11.35], [6.02, 6.02], color=SLATE_DK, lw=1.25, zorder=2)
    route_ortho(ax, [(7.75, 6.02), (7.75, 5.78)])
    route_ortho(ax, [(11.35, 6.02), (11.35, 5.78)])
    # Center vertical spine connecting rows cleanly
    ax.plot([rx, rx], [6.02, 2.74], color=SLATE_DK, lw=1.1, linestyle=":", zorder=1)
    route_ortho(ax, [(rx, 4.42), (9.30, 4.42)])
    route_ortho(ax, [(rx, 4.42), (9.80, 4.42)])
    route_ortho(ax, [(rx, 3.42), (9.30, 3.42)])
    route_ortho(ax, [(rx, 3.42), (9.80, 3.42)])
    route_ortho(ax, [(rx, 3.00), (rx, 2.74)])

    # Return super-loop rail on far right back to main_fsm_loop
    route_ortho(
        ax,
        [(rx, 2.02), (rx, 1.22), (13.38, 1.22), (13.38, 8.10), (12.05, 8.10)],
        color=GREEN, lw=1.45,
        label="Non-Blocking Return (Next Iteration)",
        label_pos=(11.45, 1.22), label_color=GREEN, label_bg=WHITE
    )

    # Asynchronous ISR side callout badge (cleanly separated bottom-left inside right lane)
    isr_note = FancyBboxPatch((6.20, 0.86), 2.95, 0.72,
                              boxstyle="round,pad=0,rounding_size=0.08",
                              facecolor=BG_DEC, edgecolor=AMBER, lw=1.0, zorder=3)
    ax.add_patch(isr_note)
    ax.text(7.675, 1.36, "Async Hardware ISRs", fontsize=7.2, fontweight="bold",
            color=AMBER, fontfamily=FONT_SANS, ha="center", va="center", zorder=4)
    ax.text(7.675, 1.06, "TIM3 (1ms) & EXTI15_10\nupdate volatile SRAM flags", fontsize=6.2,
            color=SLATE_MD, fontfamily=FONT_MONO, ha="center", va="center", zorder=4)

    return fig


# =============================================================================
# FIGURE 4.2: 7-State Non-Blocking Color Memory Pattern FSM Diagram
# =============================================================================
def build_fig_4_2():
    fig, ax = setup_canvas((12.0, 7.8), (0, 15.6), (0, 10.1))
    draw_header_footer(
        ax,
        "FIGURE 4.2  —  FINITE STATE MACHINE (7-STATE NON-BLOCKING)",
        "Color Memory Pattern Game Engine State Transition Diagram",
        "Event-driven transitions governed by TIM3 ms_tick deadlines, debounced EXTI12..15 inputs, and 32-byte SRAM pattern_buf",
        0, 15.6, 10.1, 0
    )

    cw, ch = 2.98, 2.02

    # Top Row (y = 7.25): generous gutters for clean horizontal transition labels
    y_top = 7.25
    xs_top = [1.95, 5.82, 9.68, 13.65]

    draw_state_card(ax, xs_top[0], y_top, cw, ch, "S0", "IDLE", [
        "LCD: 'COLOR MEMORY' + HI",
        "Non-blocking 350ms LED chase",
        "Wait any debounced button",
        "[Seed LFSR = TIM5->CNT]"
    ], header_bg=NAVY)

    draw_state_card(ax, xs_top[1], y_top, cw, ch, "S1", "GEN_PATTERN", [
        "Step 32-bit Galois LFSR (2x)",
        "Write color (0..3) to SRAM",
        "LCD: 'WATCH PATTERN' + LVL",
        "[pattern_buf[level-1]]"
    ], header_bg=BLUE_ACC)

    draw_state_card(ax, xs_top[2], y_top, cw, ch, "S2", "SHOW_PATTERN", [
        "Playback pattern_buf[0..L-1]",
        "T_ON = 450..200ms + PWM tone",
        "150ms OFF gap between steps",
        "[Flush stale btn_event]"
    ], header_bg=BLUE_ACC)

    draw_state_card(ax, xs_top[3], y_top, cw, ch, "S3", "WAIT_INPUT", [
        "LCD: 'YOUR TURN!' STEP X/L",
        "Arm 5000ms wrap-safe timer",
        "Snapshot TIM5->CNT (RT us)",
        "[Poll btn_event_valid]"
    ], header_bg=AMBER, border=AMBER, fill="#FFFDFA")

    # Bottom Row (y = 2.65): S6 GAME_OVER (left), S5 LEVEL_UP (mid), S4 CHECK_INPUT (right)
    y_bot = 2.65
    x_go, x_lu, x_ci = 3.05, 8.20, 13.65

    draw_state_card(ax, x_go, y_bot, 3.60, ch, "S6", "GAME_OVER", [
        "All 4 LEDs ON + 220Hz Error",
        "LCD: 'GAME OVER!' SCR & HI",
        "800ms lockout -> 'RETRY?'",
        "[TIM2 ARR=4544, 600ms]"
    ], header_bg=CRIMSON, border=CRIMSON, fill=BG_RED)

    draw_state_card(ax, x_lu, y_bot, 3.60, ch, "S5", "LEVEL_UP", [
        "Update high_score = max()",
        "LCD: 'LEVEL UP!' SCR & HI",
        "3-note chime (659/784/1047Hz)",
        "[level++ (cap/wrap at 32)]"
    ], header_bg=GREEN, border=GREEN, fill=BG_GREEN)

    draw_state_card(ax, x_ci, y_bot, cw, ch, "S4", "CHECK_INPUT", [
        "Compare btn vs pattern_buf",
        "Match: 200ms LED + tone",
        "Increment seq_idx",
        "[seq_idx == game_level?]"
    ], header_bg=NAVY)

    # --- Orthogonal Transitions ---
    # Power-on entry arrow into S0
    route_ortho(ax, [(0.18, y_top), (xs_top[0] - cw / 2, y_top)], color=NAVY, lw=1.4)
    ax.plot(0.18, y_top, "o", color=NAVY, markersize=6, zorder=5)

    # S0 -> S1
    route_ortho(ax, [(xs_top[0] + cw / 2, y_top), (xs_top[1] - cw / 2, y_top)],
                color=NAVY, lw=1.35, label="Any Button\n(level=1)",
                label_pos=((xs_top[0] + xs_top[1]) / 2, y_top + 0.42), label_size=6.5)

    # S1 -> S2
    route_ortho(ax, [(xs_top[1] + cw / 2, y_top), (xs_top[2] - cw / 2, y_top)],
                color=BLUE_ACC, lw=1.35, label="400ms\nPre-Pause",
                label_pos=((xs_top[1] + xs_top[2]) / 2, y_top + 0.42), label_size=6.5)

    # S2 -> S3
    route_ortho(ax, [(xs_top[2] + cw / 2, y_top), (xs_top[3] - cw / 2, y_top)],
                color=BLUE_ACC, lw=1.35, label="seq_idx\n== level",
                label_pos=((xs_top[2] + xs_top[3]) / 2, y_top + 0.42), label_size=6.5)

    # S3 -> S4 (down right side, slight left offset)
    route_ortho(ax, [(x_ci - 0.55, y_top - ch / 2), (x_ci - 0.55, y_bot + ch / 2)],
                color=NAVY, lw=1.35, label="Button\nPressed",
                label_pos=(x_ci - 1.15, 4.95), label_size=6.6)

    # S4 -> S3 (up right side, slight right offset — more steps remain)
    route_ortho(ax, [(x_ci + 0.55, y_bot + ch / 2), (x_ci + 0.55, y_top - ch / 2)],
                color=GREEN, lw=1.35, label="Match &\nseq < level",
                label_pos=(x_ci + 1.25, 4.95), label_size=6.6)

    # S4 -> S5 (left along bottom row — round complete)
    route_ortho(ax, [(x_ci - cw / 2, y_bot), (x_lu + 1.80, y_bot)],
                color=GREEN, lw=1.45, label="Match &\nseq == level",
                label_pos=(10.95, y_bot + 0.40), label_size=6.7)

    # S5 -> S1 (clean orthogonal climb through middle corridor y=5.05 -> S1 bottom)
    route_ortho(ax, [(x_lu, y_bot + ch / 2), (x_lu, 5.35), (xs_top[1], 5.35), (xs_top[1], y_top - ch / 2)],
                color=GREEN, lw=1.45, label="Chime Done (Next Level)",
                label_pos=(7.05, 5.35), label_size=6.8)

    # S3 -> S6 (5000 ms Timeout — drops cleanly in open corridor x=11.65 between S2 & S3)
    route_ortho(ax, [(xs_top[3] - cw / 2, y_top - 0.55), (11.68, y_top - 0.55),
                     (11.68, 4.65), (x_go + 0.70, 4.65), (x_go + 0.70, y_bot + ch / 2)],
                color=CRIMSON, lw=1.35, dashed=True,
                label="5000 ms Timeout Expired",
                label_pos=(6.15, 4.65), label_size=6.8)

    # S4 -> S6 (Wrong Button Mismatch — clean lower rail at y = 0.92)
    route_ortho(ax, [(x_ci, y_bot - ch / 2), (x_ci, 0.96), (x_go, 0.96), (x_go, y_bot - ch / 2)],
                color=CRIMSON, lw=1.45,
                label="Wrong Color Mismatch (btn != pattern_buf[seq_idx])",
                label_pos=(8.25, 0.96), label_size=6.9)

    # S6 -> S0 (Retry after 800 ms lockout — left side vertical climb)
    route_ortho(ax, [(x_go - 0.95, y_bot + ch / 2), (x_go - 0.95, y_top - ch / 2)],
                color=NAVY, lw=1.4, label=">800ms &\nAny Button",
                label_pos=(x_go - 1.65, 4.95), label_size=6.6)

    return fig


# =============================================================================
# FIGURE 4.3: Dual-ISR Non-Blocking Architecture (EXTI15_10 & TIM3)
# =============================================================================
def build_fig_4_3():
    fig, ax = setup_canvas((11.6, 8.6), (0, 14.8), (0, 11.0))
    draw_header_footer(
        ax,
        "FIGURE 4.3  —  INTERRUPT SERVICE ROUTINES & 20 ms DEBOUNCE",
        "Zero-Blocking Dual-ISR Architecture (EXTI15_10 & TIM3 Shared SRAM Handshake)",
        "Leaf ISRs using hardware-stacked r0-r3, r12 only (<2 us latency). Zero I2C, zero LCD, zero spin-wait loops.",
        0, 14.8, 11.0, 0
    )

    # Three crisp vertical swimlanes: Left = EXTI15_10, Center = Shared SRAM, Right = TIM3
    draw_lane(ax, 0.25, 0.65, 4.45, 9.00, "EXTI15_10_IRQHandler", "IRQ #40 | 0xE0 | Prio 2")
    draw_lane(ax, 4.95, 2.35, 3.15, 5.75, "Shared SRAM", ".bss Volatile", border=AMBER, fill=BG_DEC)
    draw_lane(ax, 8.35, 0.65, 6.20, 9.00, "TIM3_IRQHandler (1.000 ms)", "IRQ #29 | 0xB4 | Prio 1")

    # --- Left Lane: EXTI15_10_IRQHandler (cx = 2.475) ---
    ex = 2.475
    draw_terminal(ax, ex, 8.85, 3.60, 0.54, "EXTI15_10 Entry", "Falling Edge SW1..SW4 (PB12..15)")
    draw_decision(ax, ex, 7.65, 3.20, 0.96, "EXTI_PR &\n0xF000 != 0?")
    draw_process(ax, ex, 6.20, 3.70, 0.78, "Write-1-to-Clear EXTI_PR",
                 "STR r1, [EXTI_PR]  (RM0383 10.3.6)", accent=CRIMSON)
    draw_decision(ax, ex, 4.82, 3.20, 0.96, "debounce_state\n== 0 (IDLE)?")
    draw_process(ax, ex, 3.25, 3.75, 0.94, "Arm 20 ms Debounce Window",
                 "1) debounce_timer = 20  (FIRST!)\n2) debounce_state = 1   (Race-Safe)",
                 accent=GREEN, fill=BG_GREEN)
    draw_terminal(ax, ex, 1.45, 3.30, 0.54, "DSB  ->  BX lr", "Exit < 1 us (Zero Push)", bg=SLATE_DK)

    route_ortho(ax, [(ex, 8.58), (ex, 8.13)])
    route_ortho(ax, [(ex, 7.17), (ex, 6.59)], label="YES", label_pos=(ex - 0.35, 6.90), label_color=GREEN)
    route_ortho(ax, [(ex, 5.81), (ex, 5.30)])
    route_ortho(ax, [(ex, 4.34), (ex, 3.72)], label="YES", label_pos=(ex - 0.35, 4.05), label_color=GREEN)
    route_ortho(ax, [(ex, 2.78), (ex, 1.72)])
    # NO branches to clean left bypass rail at x = 0.52
    route_ortho(ax, [(ex - 1.60, 7.65), (0.52, 7.65), (0.52, 1.45), (ex - 1.65, 1.45)],
                color=SLATE_MD, label="NO", label_pos=(0.72, 7.35))
    route_ortho(ax, [(ex - 1.60, 4.82), (0.52, 4.82)], color=SLATE_MD, arrow=False,
                label="NO", label_pos=(0.72, 4.52))

    # --- Center Lane: Shared SRAM Variables (cx = 6.525) ---
    mx = 6.525
    mw, mh = 2.72, 0.72
    draw_process(ax, mx, 6.90, mw, mh, "ms_tick (uint32)", "1 ms monotonic counter", accent=BLUE_ACC, title_size=7.4, detail_size=6.2)
    draw_process(ax, mx, 5.95, mw, mh, "tone_timer_ms", "Auto-mute countdown", accent=BLUE_ACC, title_size=7.4, detail_size=6.2)
    draw_process(ax, mx, 4.80, mw, 0.86, "debounce_state\ndebounce_timer", "0=IDLE, 1=PRESS, 2=REL", accent=AMBER, title_size=7.3, detail_size=6.1)
    draw_process(ax, mx, 3.45, mw, 0.86, "btn_event_valid\nbtn_event_code", "Latched (0..3) -> Main", accent=GREEN, fill=BG_GREEN, title_size=7.3, detail_size=6.1)

    # Dashed data-flow arrows between EXTI/TIM3 and SRAM
    route_ortho(ax, [(ex + 1.875, 3.45), (4.82, 3.45), (4.82, 4.80), (mx - mw / 2, 4.80)],
                color=AMBER, lw=1.15, dashed=True)

    # --- Right Lane: TIM3_IRQHandler ---
    tx = 11.45
    draw_terminal(ax, tx, 8.85, 4.10, 0.54, "TIM3_IRQHandler Entry", "PSC=15, ARR=999 -> 1.000 ms Tick")
    draw_process(ax, tx, 7.80, 5.45, 0.76, "1. Clear TIM3_SR.UIF = 0   |   2. ms_tick++",
                 "Immediate UIF clear prevents tail-chaining infinite loop", accent=CRIMSON)
    draw_process(ax, tx, 6.72, 5.45, 0.76, "3. Service Non-Blocking tone_timer_ms",
                 "If >0: dec; on 0 -> TIM2_CCR1=0 + EGR=UG (inline mute)", accent=BLUE_ACC)
    draw_decision(ax, tx, 5.42, 2.60, 0.94, "4. Check\ndebounce_state?", fontsize=7.1)

    route_ortho(ax, [(tx, 8.58), (tx, 8.18)])
    route_ortho(ax, [(tx, 7.42), (tx, 7.10)])
    route_ortho(ax, [(tx, 6.34), (tx, 5.89)])

    # State 1 (left branch inside right lane, x = 9.75) & State 2 (right branch, x = 13.15)
    s1x, s2x = 9.75, 13.15
    draw_process(ax, s1x, 3.92, 2.52, 1.05, "State 1: Press Valid.",
                 "debounce_timer--\nAt 0: ~GPIOB_IDR\nRBIT+CLZ -> 0..3",
                 accent=GREEN, fill=BG_GREEN, title_size=7.3, detail_size=6.0)
    draw_process(ax, s1x, 2.52, 2.52, 0.84, "Latch & Lockout",
                 "Valid: ev=1, st=2\nGlitch: st=0 (IDLE)",
                 accent=GREEN, title_size=7.3, detail_size=6.0)

    draw_process(ax, s2x, 3.92, 2.52, 1.05, "State 2: Release Wait",
                 "GPIOB_IDR & 0xF000\nHeld -> timer = 20\nReleased -> timer--",
                 accent=AMBER, fill=BG_DEC, title_size=7.3, detail_size=6.0)
    draw_process(ax, s2x, 2.52, 2.52, 0.84, "Unlock Next Press",
                 "At timer == 0:\ndebounce_state = 0",
                 accent=AMBER, title_size=7.3, detail_size=6.0)

    draw_terminal(ax, tx, 1.32, 3.70, 0.54, "DSB  ->  BX lr", "Exit ~2 us (Zero I2C / Zero Delays)", bg=SLATE_DK)

    # Branches cleanly exit diamond left/right tips outside the diamond!
    route_ortho(ax, [(tx - 1.30, 5.42), (s1x, 5.42), (s1x, 4.445)],
                color=GREEN, label="st == 1", label_pos=(s1x, 4.86), label_size=6.5)
    route_ortho(ax, [(tx + 1.30, 5.42), (s2x, 5.42), (s2x, 4.445)],
                color=AMBER, label="st == 2", label_pos=(s2x, 4.86), label_size=6.5)
    # State 0 (IDLE) straight down open center corridor to exit
    route_ortho(ax, [(tx, 4.95), (tx, 1.59)],
                color=SLATE_MD, dashed=True, label="st == 0\n(IDLE)",
                label_pos=(tx, 3.25), label_size=6.4)

    route_ortho(ax, [(s1x, 3.395), (s1x, 2.94)], color=GREEN)
    route_ortho(ax, [(s2x, 3.395), (s2x, 2.94)], color=AMBER)
    route_ortho(ax, [(s1x, 2.10), (s1x, 1.32), (tx - 1.85, 1.32)], color=SLATE_DK)
    route_ortho(ax, [(s2x, 2.10), (s2x, 1.32), (tx + 1.85, 1.32)], color=SLATE_DK)

    # Data-flow links between TIM3 and Shared SRAM
    route_ortho(ax, [(tx - 2.725, 7.80), (8.18, 7.80), (8.18, 6.90), (mx + mw / 2, 6.90)],
                color=BLUE_ACC, lw=1.05, dashed=True)
    route_ortho(ax, [(tx - 2.725, 6.72), (8.18, 6.72), (8.18, 5.95), (mx + mw / 2, 5.95)],
                color=BLUE_ACC, lw=1.05, dashed=True)
    route_ortho(ax, [(s1x - 1.26, 2.52), (8.18, 2.52), (8.18, 3.45), (mx + mw / 2, 3.45)],
                color=GREEN, lw=1.15, dashed=True)

    return fig


# =============================================================================
# FIGURE 4.4: Timeout-Guarded I2C1 Master TX Protocol (i2c1_write_byte)
# =============================================================================
def build_fig_4_4():
    fig, ax = setup_canvas((10.8, 8.6), (0, 13.6), (0, 10.9))
    draw_header_footer(
        ax,
        "FIGURE 4.4  —  I2C1 MASTER TX WITH BUS-HANG & NACK RECOVERY",
        "Timeout-Guarded I2C1 Byte Transfer Protocol (PB6=SCL, PB7=SDA @ 100 kHz)",
        "Every hardware flag poll is bounded by I2C_TIMEOUT_LOOPS = 50,000 (~12 ms) to guarantee non-hanging operation",
        0, 13.6, 10.9, 0
    )

    draw_lane(ax, 0.30, 0.68, 7.35, 8.88, "Normal Master TX Path (Success -> r0 = 0)", "PCF8574AP @ 0x7E (7-bit 0x3F)")
    draw_lane(ax, 7.95, 0.68, 5.35, 8.88, "Fault Isolation & Recovery", "Return r0 = 1", border=CRIMSON, fill="#FFFBFB")

    mx = 3.975
    bw, bh = 5.95, 0.72

    draw_terminal(ax, mx, 8.75, 4.10, 0.52, "i2c1_write_byte(r0 = byte)", "PUSH {r4-r6, lr}  |  PB6/PB7 AF4 OD")
    draw_process(ax, mx, 7.72, bw, bh, "1. Wait Bus Free  (SR2.BUSY == 0)",
                 "Timeout guard: 50,000 iterations -> SWRST on stall", accent=BLUE_ACC)
    draw_process(ax, mx, 6.66, bw, bh, "2. Generate START & Wait SR1.SB == 1",
                 "CR1 |= START (bit 8)  ->  poll SR1.SB (bit 0)", accent=BLUE_ACC)
    draw_process(ax, mx, 5.60, bw, bh, "3. Send Slave Write Address (0x7E)",
                 "DR = 0x7E  ->  poll SR1.ADDR (bit 1) OR SR1.AF (bit 10)", accent=AMBER)
    draw_process(ax, mx, 4.54, bw, bh, "4. Clear ADDR Flag (Mandatory Sequence)",
                 "LDR r1, [I2C1_SR1]  followed by  LDR r1, [I2C1_SR2]", accent=NAVY)
    draw_process(ax, mx, 3.48, bw, bh, "5. Wait SR1.TXE == 1 & Write Payload",
                 "Poll SR1.TXE (bit 7) / AF  ->  STR payload to I2C1_DR", accent=BLUE_ACC)
    draw_process(ax, mx, 2.42, bw, bh, "6. Wait SR1.BTF == 1 & Generate STOP",
                 "Poll SR1.BTF (bit 2) / AF  ->  CR1 |= STOP (bit 9)", accent=GREEN, fill=BG_GREEN)
    draw_terminal(ax, mx, 1.32, 3.60, 0.52, "Return r0 = 0 (ACK OK)", "POP {r4-r6, pc}", bg=GREEN)

    # Vertical main path arrows
    ys = [(8.49, 8.08), (7.36, 7.02), (6.30, 5.96), (5.24, 4.90), (4.18, 3.84), (3.12, 2.78), (2.06, 1.58)]
    for y1, y2 in ys:
        route_ortho(ax, [(mx, y1), (mx, y2)], color=NAVY)

    # --- Fault Recovery Lane (cx = 10.625) ---
    fx = 10.625
    fw = 4.45
    draw_process(ax, fx, 7.15, fw, 0.96, "Timeout / Stuck Bus Handler",
                 "Assert STOP (if active)\nCall i2c1_init() -> CR1.SWRST\nRestore CR2=16, CCR=0x50, TRISE=0x11",
                 border=CRIMSON, fill=BG_RED, accent=CRIMSON, title_size=7.8, detail_size=6.2)

    draw_process(ax, fx, 4.35, fw, 0.96, "NACK (SR1.AF == 1) Handler",
                 "BIC SR1.AF (bit 10) -> clear flag\nCR1 |= STOP (bit 9) -> release bus\n(Unplugged LCD / 0x4E fallback)",
                 border=AMBER, fill=BG_DEC, accent=AMBER, title_size=7.8, detail_size=6.2)

    draw_terminal(ax, fx, 1.32, 3.80, 0.52, "Return r0 = 1 (Recovered)", "Main FSM continues uninterrupted", bg=CRIMSON)

    # Clean orthogonal timeout & NACK taps into Fault Lane
    # Timeout taps from steps 1, 2 -> Timeout handler
    route_ortho(ax, [(mx + bw / 2, 7.72), (7.78, 7.72), (7.78, 7.35), (fx - fw / 2, 7.35)],
                color=CRIMSON, dashed=True, label="Timeout", label_pos=(7.78, 8.02), label_size=6.4)
    route_ortho(ax, [(mx + bw / 2, 6.66), (7.78, 6.66), (7.78, 6.95), (fx - fw / 2, 6.95)],
                color=CRIMSON, dashed=True)

    # NACK (AF) taps from steps 3, 5, 6 -> NACK handler
    route_ortho(ax, [(mx + bw / 2, 5.60), (7.78, 5.60), (7.78, 4.55), (fx - fw / 2, 4.55)],
                color=AMBER, dashed=True, label="AF / NACK", label_pos=(7.78, 5.10), label_size=6.4)
    route_ortho(ax, [(mx + bw / 2, 3.48), (7.78, 3.48), (7.78, 4.35), (fx - fw / 2, 4.35)],
                color=AMBER, dashed=True)
    route_ortho(ax, [(mx + bw / 2, 2.42), (7.78, 2.42), (7.78, 4.15), (fx - fw / 2, 4.15)],
                color=AMBER, dashed=True)

    # Both fault handlers -> Return r0 = 1
    route_ortho(ax, [(fx, 3.87), (fx, 1.58)], color=CRIMSON)
    route_ortho(ax, [(fx + fw / 2, 7.15), (13.05, 7.15), (13.05, 1.32), (fx + 1.90, 1.32)],
                color=CRIMSON)

    return fig


def main():
    builders = [
        ("fig4_1_main_flowchart", build_fig_4_1),
        ("fig4_2_fsm_state_diagram", build_fig_4_2),
        ("fig4_3_isr_debounce_flowchart", build_fig_4_3),
        ("fig4_4_i2c1_tx_flowchart", build_fig_4_4),
    ]
    combined_pdf = os.path.join(OUT_DIR, "Bab4_All_Flowcharts.pdf")
    with PdfPages(combined_pdf) as pdf:
        for name, fn in builders:
            fig = fn()
            png_path = os.path.join(OUT_DIR, f"{name}.png")
            pdf_path = os.path.join(OUT_DIR, f"{name}.pdf")
            fig.savefig(png_path, dpi=300, facecolor=WHITE)
            fig.savefig(pdf_path, facecolor=WHITE)
            pdf.savefig(fig, facecolor=WHITE)
            plt.close(fig)
            print(f"Generated: {png_path} & {pdf_path}")
    print(f"Generated combined PDF: {combined_pdf}")


if __name__ == "__main__":
    main()
