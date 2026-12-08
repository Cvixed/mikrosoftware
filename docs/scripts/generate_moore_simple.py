"""
Generate a clean, classic textbook-style Moore Finite State Machine diagram
(circles + smooth curved arrows, white background, plain human-readable labels)
for Color Pattern Memorization (STM32F411CEUx).
"""

import math
import os
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import Circle, FancyArrowPatch, PathPatch
from matplotlib.path import Path

OUT_DIR = os.path.join(os.path.dirname(os.path.dirname(__file__)), "diagrams")
os.makedirs(OUT_DIR, exist_ok=True)


def edge_points(c1, r1, c2, r2, rad=0.0):
    """Compute arrow start/end points on circle boundaries accounting for arc3 curvature."""
    dx = c2[0] - c1[0]
    dy = c2[1] - c1[1]
    base_ang = math.atan2(dy, dx)
    ang1 = base_ang - rad * 1.15
    ang2 = base_ang + math.pi + rad * 1.15
    p1 = (c1[0] + r1 * math.cos(ang1), c1[1] + r1 * math.sin(ang1))
    p2 = (c2[0] + r2 * math.cos(ang2), c2[1] + r2 * math.sin(ang2))
    return p1, p2


def draw_curved_arrow(ax, c1, r1, c2, r2, rad=0.0, label="", lpos=(0, 0),
                      lha="center", lva="center"):
    p1, p2 = edge_points(c1, r1, c2, r2, rad=rad)
    arr = FancyArrowPatch(
        p1, p2,
        connectionstyle=f"arc3,rad={rad}",
        arrowstyle="-|>,head_length=7,head_width=4.2",
        color="#111111",
        lw=1.25,
        shrinkA=0,
        shrinkB=0,
        zorder=2,
    )
    ax.add_patch(arr)
    if label:
        ax.text(
            lpos[0], lpos[1], label,
            fontsize=8.5,
            color="#111111",
            fontfamily="DejaVu Sans",
            ha=lha, va=lva,
            bbox=dict(boxstyle="round,pad=0.14", facecolor="#FFFFFF", edgecolor="none", alpha=0.92),
            zorder=5,
        )


def draw_bezier_arrow(ax, c1, r1, ang1_deg, c2, r2, ang2_deg, ctrl1, ctrl2, label="", lpos=(0, 0)):
    """Draw smooth cubic Bezier arrow with exact circle-edge tangents."""
    a1 = math.radians(ang1_deg)
    a2 = math.radians(ang2_deg)
    p0 = (c1[0] + r1 * math.cos(a1), c1[1] + r1 * math.sin(a1))
    p3 = (c2[0] + r2 * math.cos(a2), c2[1] + r2 * math.sin(a2))

    verts = [p0, ctrl1, ctrl2, p3]
    codes = [Path.MOVETO, Path.CURVE4, Path.CURVE4, Path.CURVE4]
    path = Path(verts, codes)
    patch = PathPatch(path, facecolor="none", edgecolor="#111111", lw=1.25, zorder=2)
    ax.add_patch(patch)

    dx = p3[0] - ctrl2[0]
    dy = p3[1] - ctrl2[1]
    d = math.hypot(dx, dy)
    ux, uy = dx / d, dy / d
    p_pre = (p3[0] - 0.18 * ux, p3[1] - 0.18 * uy)
    head = FancyArrowPatch(
        p_pre, p3,
        arrowstyle="-|>,head_length=7,head_width=4.2",
        color="#111111", lw=1.25, shrinkA=0, shrinkB=0, zorder=4
    )
    ax.add_patch(head)

    if label:
        ax.text(
            lpos[0], lpos[1], label,
            fontsize=8.5, color="#111111", fontfamily="DejaVu Sans",
            ha="center", va="center",
            bbox=dict(boxstyle="round,pad=0.14", facecolor="#FFFFFF", edgecolor="none", alpha=0.92),
            zorder=5,
        )


def main():
    fig, ax = plt.subplots(figsize=(13.6, 6.6), dpi=300)
    fig.patch.set_facecolor("#FFFFFF")
    ax.set_facecolor("#FFFFFF")
    ax.set_xlim(0.0, 15.6)
    ax.set_ylim(0.0, 7.5)
    ax.set_aspect("equal")
    ax.axis("off")
    plt.subplots_adjust(left=0.01, right=0.99, top=0.98, bottom=0.02)

    ax.text(7.8, 7.15, "Moore FSM - Color Pattern Memorization",
            fontsize=11.5, color="#111111", fontfamily="DejaVu Sans",
            ha="center", va="center")

    # Plain human-readable state names & Moore outputs (no code identifiers)
    nodes = {
        "IDLE":      (1.35, 3.55, 0.78, "Idle",         "LED/Buz Mati"),
        "WAIT_RAND": (3.95, 3.55, 0.82, "Tunggu Acak",  "Jeda 1-3 dtk"),
        "GEN":       (6.55, 3.55, 0.78, "Buat Pola",    "+1 Warna"),
        "SHOW":      (9.15, 3.55, 0.80, "Tampil Pola",  "LED + Nada"),
        "WAIT_IN":   (12.10, 3.55, 0.84, "Tunggu Input","Batas 5 dtk"),
        "CHECK":     (12.10, 5.90, 0.80, "Cek Input",   "Cek + Beep"),
        "LVL_UP":    (6.55, 5.90, 0.84, "Level Up",     "Skor/Level Naik"),
        "GAME_OVER": (7.35, 1.25, 0.86, "Game Over",    "Merah + 220Hz"),
    }

    for key, (x, y, r, name, out) in nodes.items():
        circ = Circle((x, y), r, facecolor="#D9D9D9", edgecolor="#111111", lw=1.25, zorder=3)
        ax.add_patch(circ)
        ax.text(x, y + 0.13, name, fontsize=9.2, fontweight="bold", color="#111111",
                fontfamily="DejaVu Sans", ha="center", va="center", zorder=4)
        ax.text(x, y - 0.17, out, fontsize=7.1, color="#333333",
                fontfamily="DejaVu Sans", ha="center", va="center", zorder=4)

    # Power-on entry arrow into Idle
    entry = FancyArrowPatch((0.12, 3.55), (1.35 - 0.78, 3.55),
                            arrowstyle="-|>,head_length=7,head_width=4.2",
                            color="#111111", lw=1.25, shrinkA=0, shrinkB=0, zorder=2)
    ax.add_patch(entry)
    ax.plot(0.12, 3.55, "o", color="#111111", markersize=5, zorder=4)

    # Main forward chain (middle row)
    draw_curved_arrow(ax, (1.35, 3.55), 0.78, (3.95, 3.55), 0.82, rad=0.0,
                      label="tombol start", lpos=(2.63, 3.81))
    draw_curved_arrow(ax, (3.95, 3.55), 0.82, (6.55, 3.55), 0.78, rad=0.0,
                      label="jeda selesai", lpos=(5.25, 3.81))
    draw_curved_arrow(ax, (6.55, 3.55), 0.78, (9.15, 3.55), 0.80, rad=0.0,
                      label="pola siap", lpos=(7.85, 3.81))
    draw_curved_arrow(ax, (9.15, 3.55), 0.80, (12.10, 3.55), 0.84, rad=0.0,
                      label="pola selesai", lpos=(10.60, 3.81))

    # Tunggu Input <-> Cek Input (smooth opposing arcs)
    draw_curved_arrow(ax, (12.10, 3.55), 0.84, (12.10, 5.90), 0.80, rad=-0.26,
                      label="tombol warna", lpos=(10.90, 4.72))
    draw_curved_arrow(ax, (12.10, 5.90), 0.80, (12.10, 3.55), 0.84, rad=-0.26,
                      label="benar (next warna)", lpos=(13.28, 4.72))

    # Cek Input -> Level Up -> Tunggu Acak
    draw_curved_arrow(ax, (12.10, 5.90), 0.80, (6.55, 5.90), 0.84, rad=0.0,
                      label="benar (next level)", lpos=(9.32, 6.16))
    draw_curved_arrow(ax, (6.55, 5.90), 0.84, (3.95, 3.55), 0.82, rad=0.20,
                      label="jeda 800 ms", lpos=(4.52, 5.18))

    # Tunggu Input -> Game Over (clean inner arc)
    draw_curved_arrow(ax, (12.10, 3.55), 0.84, (7.35, 1.25), 0.86, rad=-0.16,
                      label="waktu habis (5 dtk)", lpos=(9.55, 2.55))

    # Cek Input -> Game Over (wide outer Bezier arc clear of label)
    draw_bezier_arrow(
        ax,
        (12.10, 5.90), 0.80, -10,
        (7.35, 1.25), 0.86, -18,
        ctrl1=(15.85, 5.35),
        ctrl2=(15.05, 1.00),
        label="salah warna",
        lpos=(14.40, 2.22),
    )

    # Game Over -> Idle (tombol reset)
    draw_curved_arrow(ax, (7.35, 1.25), 0.86, (1.35, 3.55), 0.78, rad=-0.22,
                      label="tombol reset", lpos=(3.75, 1.56))

    ax.text(0.20, 0.28,
            "* Penekanan tombol Reset saat Tunggu Acak, Tampil Pola, Tunggu Input, atau Level Up langsung kembali ke Idle.",
            fontsize=7.8, color="#444444", fontfamily="DejaVu Sans", ha="left", va="center")

    png_path = os.path.join(OUT_DIR, "fig4_2_moore_fsm_simple.png")
    pdf_path = os.path.join(OUT_DIR, "fig4_2_moore_fsm_simple.pdf")
    fig.savefig(png_path, dpi=300, facecolor="#FFFFFF")
    fig.savefig(pdf_path, facecolor="#FFFFFF")
    plt.close(fig)
    print(f"Generated: {png_path} & {pdf_path}")


if __name__ == "__main__":
    main()
