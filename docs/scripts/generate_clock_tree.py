"""
Generate crisp IEEE-style Clock Tree diagram (Figure 2.1) for Bab II Subbab 2.1:
STM32F411CEUx Internal HSI 16 MHz -> AHB (/1) -> APB1 (/1) & APB2 (/1).
Outputs 300-DPI PNG and vector PDF to docs/diagrams/fig2_1_clock_tree.{png,pdf}.
"""

import os
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import FancyBboxPatch, Rectangle, FancyArrowPatch

OUT_DIR = os.path.join(os.path.dirname(os.path.dirname(__file__)), "diagrams")
os.makedirs(OUT_DIR, exist_ok=True)

NAVY     = "#0F2942"
SLATE_DK = "#1E293B"
SLATE_MD = "#475569"
SLATE_LT = "#CBD5E1"
BLUE_ACC = "#1D4ED8"
AMBER    = "#B45309"
GREEN    = "#15803D"
BG_CARD  = "#F8FAFC"
BG_BLUE  = "#EFF6FF"
BG_AMBER = "#FFFBEB"
BG_GREEN = "#F0FDF4"
WHITE    = "#FFFFFF"


def box(ax, cx, cy, w, h, title, sub, accent=NAVY, fill=BG_CARD, border=SLATE_DK):
    p = FancyBboxPatch((cx - w/2, cy - h/2), w, h,
                       boxstyle="round,pad=0,rounding_size=0.09",
                       facecolor=fill, edgecolor=border, lw=1.2, zorder=3)
    ax.add_patch(p)
    ax.add_patch(Rectangle((cx - w/2 + 0.01, cy - h/2 + 0.06), 0.10, h - 0.12,
                           facecolor=accent, edgecolor="none", zorder=4))
    ax.text(cx + 0.05, cy + h*0.18, title, fontsize=8.1, fontweight="bold",
            color=NAVY, fontfamily="DejaVu Sans", ha="center", va="center", zorder=5)
    ax.text(cx + 0.05, cy - h*0.20, sub, fontsize=6.7, color=SLATE_MD,
            fontfamily="DejaVu Sans Mono", ha="center", va="center",
            linespacing=1.22, zorder=5)


def ortho(ax, pts, color=SLATE_DK, label=None, lpos=None, lcolor=None):
    if len(pts) > 2:
        ax.plot([p[0] for p in pts[:-1]], [p[1] for p in pts[:-1]],
                color=color, lw=1.35, solid_joinstyle="miter", zorder=2)
    arr = FancyArrowPatch(pts[-2], pts[-1],
                          arrowstyle="-|>,head_length=5.5,head_width=3.2",
                          color=color, lw=1.35, shrinkA=0, shrinkB=0, zorder=4)
    ax.add_patch(arr)
    if label and lpos:
        ax.text(lpos[0], lpos[1], label, fontsize=6.8, fontweight="bold",
                color=lcolor or color, fontfamily="DejaVu Sans Mono",
                ha="center", va="center",
                bbox=dict(boxstyle="round,pad=0.18", facecolor=WHITE, edgecolor="none"),
                zorder=6)


def main():
    fig, ax = plt.subplots(figsize=(11.2, 5.2), dpi=300)
    fig.patch.set_facecolor(WHITE)
    ax.set_facecolor(WHITE)
    ax.set_xlim(0, 14.4)
    ax.set_ylim(0, 6.7)
    ax.set_aspect("equal")
    ax.axis("off")
    plt.subplots_adjust(left=0.01, right=0.99, top=0.99, bottom=0.01)

    # Header & Footer
    ax.text(0.20, 6.48, "GAMBAR 2.1  —  DIAGRAM POHON CLOCK (CLOCK TREE)",
            fontsize=8.5, fontweight="bold", color=BLUE_ACC, fontfamily="DejaVu Sans", va="top")
    ax.text(0.20, 6.18, "Konfigurasi Distribusi Clock STM32F411CEUx (HSI 16 MHz, Prescaler = /1)",
            fontsize=12.0, fontweight="bold", color=NAVY, fontfamily="DejaVu Sans", va="top")
    ax.text(0.20, 5.82, "Seluruh bus AHB, APB1, APB2, dan TIMCLK beroperasi sinkron pada 16 MHz tanpa PLL (RM0383 §6.2–§6.3)",
            fontsize=8.0, color=SLATE_MD, fontfamily="DejaVu Sans", va="top")
    ax.plot([0.20, 14.20], [5.52, 5.52], color=SLATE_LT, lw=1.0)
    ax.plot([0.20, 14.20], [0.45, 0.45], color=SLATE_LT, lw=0.8)
    ax.text(0.20, 0.24, "Color Pattern Memorization  |  WeAct BlackPill V2.0 (STM32F411CEUx)",
            fontsize=7.0, color=SLATE_MD, fontfamily="DejaVu Sans", va="center")
    ax.text(14.20, 0.24, "RCC_CR.HSION=1 | RCC_CFGR=0x00000000",
            fontsize=7.0, color=SLATE_MD, fontfamily="DejaVu Sans Mono", ha="right", va="center")

    # Stage 1: HSI Source -> SYSCLK -> AHB
    box(ax, 1.55, 3.05, 2.55, 1.15, "HSI RC Internal", "16.000 MHz\nRCC_CR.HSION=1\n(No HSE / No PLL)",
        accent=NAVY, fill=BG_BLUE, border=NAVY)
    box(ax, 4.70, 3.05, 2.25, 1.00, "SYSCLK & AHB", "SW=00, HPRE=/1\nHCLK = 16 MHz",
        accent=BLUE_ACC, fill=BG_CARD)

    # Branch 1 (Top): AHB1 Direct Peripherals
    box(ax, 11.45, 4.65, 5.10, 0.92, "AHB1 Domain  (16 MHz)",
        "Cortex-M4 Core | GPIOA (PA1-PA5) | GPIOB (PB6-7, PB10, PB12-15)",
        accent=NAVY, fill=BG_CARD)

    # Branch 2 (Middle): APB1 Prescaler -> I2C1 & Timers
    box(ax, 7.65, 2.55, 2.00, 0.90, "APB1 Prescaler", "PPRE1 = /1\nPCLK1 = 16 MHz",
        accent=GREEN, fill=BG_GREEN, border=GREEN)
    box(ax, 11.75, 3.35, 4.50, 0.88, "I2C1 Standard Mode (100 kHz)",
        "CR2.FREQ=16 | CCR=0x50 (80) | TRISE=0x11 (17)",
        accent=BLUE_ACC, fill=BG_BLUE, border=BLUE_ACC)
    box(ax, 11.75, 2.15, 4.50, 1.00, "APB1 Timers  (x1 -> TIMCLK = 16 MHz)",
        "TIM2: PSC=15 (1 us)  |  TIM3: PSC=15, ARR=999 (1 ms)\nTIM4: PSC=15 (Passive Buzzer Half-Period PA5)",
        accent=GREEN, fill=BG_GREEN, border=GREEN)

    # Branch 3 (Bottom): APB2 Prescaler -> SYSCFG & EXTI
    box(ax, 7.65, 1.06, 2.00, 0.84, "APB2 Prescaler", "PPRE2 = /1\nPCLK2 = 16 MHz",
        accent=AMBER, fill=BG_AMBER, border=AMBER)
    box(ax, 11.75, 1.06, 4.50, 0.84, "APB2 Domain  (16 MHz)",
        "SYSCFG (EXTICR3/4)  |  EXTI10 & EXTI12..15",
        accent=AMBER, fill=BG_AMBER, border=AMBER)

    # Orthogonal Routing
    ortho(ax, [(2.825, 3.05), (3.575, 3.05)], color=NAVY)
    # HCLK distribution spine at x = 6.22
    ax.plot([5.825, 6.22], [3.05, 3.05], color=NAVY, lw=1.35, zorder=2)
    ax.plot([6.22, 6.22], [1.06, 4.65], color=NAVY, lw=1.35, zorder=2)
    ortho(ax, [(6.22, 4.65), (8.90, 4.65)], color=NAVY, label="HCLK = 16 MHz", lpos=(7.55, 4.86))
    ortho(ax, [(6.22, 2.55), (6.65, 2.55)], color=GREEN)
    ortho(ax, [(6.22, 1.06), (6.65, 1.06)], color=AMBER)

    # APB1 fan-out spine at x = 9.05
    ax.plot([8.65, 9.05], [2.55, 2.55], color=GREEN, lw=1.35, zorder=2)
    ax.plot([9.05, 9.05], [2.15, 3.35], color=GREEN, lw=1.35, zorder=2)
    ortho(ax, [(9.05, 3.35), (9.50, 3.35)], color=BLUE_ACC)
    ortho(ax, [(9.05, 2.15), (9.50, 2.15)], color=GREEN)

    # APB2 -> SYSCFG/EXTI (razor-straight)
    ortho(ax, [(8.65, 1.06), (9.50, 1.06)], color=AMBER)

    png_path = os.path.join(OUT_DIR, "fig2_1_clock_tree.png")
    pdf_path = os.path.join(OUT_DIR, "fig2_1_clock_tree.pdf")
    fig.savefig(png_path, dpi=300, facecolor=WHITE)
    fig.savefig(pdf_path, facecolor=WHITE)
    plt.close(fig)
    print(f"Generated: {png_path} & {pdf_path}")


if __name__ == "__main__":
    main()
