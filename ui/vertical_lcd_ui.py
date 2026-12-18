"""Widescreen Studio Desktop UI for STM32F411 Color Memory (115200 baud UART).

Zero external dependencies on Windows (uses stdlib tkinter + win32 kernel32 COM API).
"""
import ctypes
from ctypes import wintypes
import json
import queue
import threading
import tkinter as tk
from tkinter import font as tkfont
from tkinter import ttk
import winreg


GENERIC_READ = 0x80000000
GENERIC_WRITE = 0x40000000
OPEN_EXISTING = 3
INVALID_HANDLE = ctypes.c_void_p(-1).value

BG = "#eef1f5"
SURFACE = "#ffffff"
RECESSED = "#f5f7fa"
BORDER = "#d8dee6"
INK = "#1a1e24"
MUTED = "#5f6672"

COLOR_NAMES = ["Biru", "Hijau", "Kuning", "Merah"]
DIFF_NAMES = ["Easy", "Normal", "Hard", "Impossible"]
# (rest_bg, active_bg, active_fg, tint_bg)
PAD_PALETTE = [
    ("#eef4fe", "#1a73e8", "#ffffff", "#d2e3fc"),
    ("#edf8f0", "#1e9e49", "#ffffff", "#ceead6"),
    ("#fef7e0", "#f9ab00", "#1a1e24", "#feefc3"),
    ("#fceeed", "#d93025", "#ffffff", "#fad2cf"),
]


class DCB(ctypes.Structure):
    _fields_ = [
        ("DCBlength", wintypes.DWORD), ("BaudRate", wintypes.DWORD),
        ("fFlags", wintypes.DWORD), ("wReserved", wintypes.WORD),
        ("XonLim", wintypes.WORD), ("XoffLim", wintypes.WORD),
        ("ByteSize", wintypes.BYTE), ("Parity", wintypes.BYTE),
        ("StopBits", wintypes.BYTE), ("XonChar", ctypes.c_char),
        ("XoffChar", ctypes.c_char), ("ErrorChar", ctypes.c_char),
        ("EofChar", ctypes.c_char), ("EvtChar", ctypes.c_char),
        ("wReserved1", wintypes.WORD),
    ]


class COMMTIMEOUTS(ctypes.Structure):
    _fields_ = [
        ("ReadIntervalTimeout", wintypes.DWORD),
        ("ReadTotalTimeoutMultiplier", wintypes.DWORD),
        ("ReadTotalTimeoutConstant", wintypes.DWORD),
        ("WriteTotalTimeoutMultiplier", wintypes.DWORD),
        ("WriteTotalTimeoutConstant", wintypes.DWORD),
    ]


class WinSerialPort:
    def __init__(self, port_name: str, baud: int = 115200):
        self.k32 = ctypes.windll.kernel32
        self.handle = self.k32.CreateFileW(
            f"\\\\.\\{port_name}", GENERIC_READ | GENERIC_WRITE, 0, None, OPEN_EXISTING, 0, None
        )
        if self.handle == INVALID_HANDLE:
            raise OSError(f"Gagal membuka {port_name}")
        dcb = DCB()
        dcb.DCBlength = ctypes.sizeof(DCB)
        self.k32.GetCommState(self.handle, ctypes.byref(dcb))
        dcb.BaudRate = baud
        dcb.ByteSize = 8
        dcb.Parity = 0
        dcb.StopBits = 0
        dcb.fFlags = 0x0001
        self.k32.SetCommState(self.handle, ctypes.byref(dcb))
        timeouts = COMMTIMEOUTS(20, 0, 50, 0, 50)
        self.k32.SetCommTimeouts(self.handle, ctypes.byref(timeouts))

    def read_chunk(self, size: int = 256) -> bytes:
        buf = ctypes.create_string_buffer(size)
        read_n = wintypes.DWORD(0)
        ok = self.k32.ReadFile(self.handle, buf, size, ctypes.byref(read_n), None)
        return buf.raw[: read_n.value] if ok else b""

    def write_bytes(self, data: bytes) -> None:
        written = wintypes.DWORD(0)
        self.k32.WriteFile(self.handle, data, len(data), ctypes.byref(written), None)

    def close(self) -> None:
        if self.handle and self.handle != INVALID_HANDLE:
            self.k32.CloseHandle(self.handle)
            self.handle = None


def list_com_ports() -> list[str]:
    ports = []
    try:
        key = winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, r"HARDWARE\DEVICEMAP\SERIALCOMM")
        i = 0
        while True:
            _, val, _ = winreg.EnumValue(key, i)
            ports.append(val)
            i += 1
    except OSError:
        pass
    return sorted(ports)


def fmt_clock(ms: int) -> str:
    sec = max(0, int(ms) // 1000)
    return f"{sec // 60:02d}:{sec % 60:02d}"


class ColorMemoryStudioApp:
    def __init__(self, root: tk.Tk):
        self.root = root
        self.root.title("Color Memory Studio (STM32F411 UART)")
        self.root.geometry("1080x640")
        self.root.minsize(940, 560)
        self.root.configure(bg=BG)
        self.ui_font = "Google Sans" if "Google Sans" in tkfont.families() else "Segoe UI"

        self.ser: WinSerialPort | None = None
        self.stop_ev = threading.Event()
        self.rx_q: queue.Queue[dict] = queue.Queue()
        self.iter_count = 0

        self._configure_ttk()
        self._build_ui()
        self._poll_queue()

    def _configure_ttk(self) -> None:
        style = ttk.Style()
        style.theme_use("clam")
        style.configure("Studio.Horizontal.TProgressbar", troughcolor=RECESSED, background="#1a73e8", bordercolor=BORDER, thickness=10)
        style.configure("Step.Horizontal.TProgressbar", troughcolor=RECESSED, background="#1e9e49", bordercolor=BORDER, thickness=10)
        style.configure("Timer.Horizontal.TProgressbar", troughcolor=RECESSED, background="#f9ab00", bordercolor=BORDER, thickness=10)

    def _build_ui(self) -> None:
        topbar = tk.Frame(self.root, bg=SURFACE, highlightbackground=BORDER, highlightthickness=1, padx=20, pady=12)
        topbar.pack(fill="x", padx=18, pady=(14, 10))

        title_col = tk.Frame(topbar, bg=SURFACE)
        title_col.pack(side="left")
        tk.Label(title_col, text="Color Memory Studio", fg=INK, bg=SURFACE, font=(self.ui_font, 15, "bold")).pack(anchor="w")
        tk.Label(title_col, text="STM32F411 USART1 · 115200 bps", fg=MUTED, bg=SURFACE, font=(self.ui_font, 9)).pack(anchor="w")

        conn = tk.Frame(topbar, bg=SURFACE)
        conn.pack(side="right")
        self.port_var = tk.StringVar()
        self.cmb = ttk.Combobox(conn, textvariable=self.port_var, width=10, state="readonly")
        self.cmb.pack(side="left", padx=(0, 6))
        tk.Button(conn, text="Refresh", command=self._refresh_ports, bg=RECESSED, fg=INK,
                  font=(self.ui_font, 9, "bold"), relief="solid", bd=1, padx=10, pady=4).pack(side="left", padx=4)
        self.btn_conn = tk.Button(conn, text="Hubungkan Serial", command=self._toggle_conn, bg="#1a73e8", fg="#ffffff",
                                  font=(self.ui_font, 9, "bold"), relief="flat", padx=14, pady=5)
        self.btn_conn.pack(side="left", padx=4)
        tk.Button(conn, text="Reset", command=lambda: self._send(b"r"), bg=RECESSED, fg="#d93025",
                  font=(self.ui_font, 9, "bold"), relief="solid", bd=1, padx=12, pady=4).pack(side="left", padx=(8, 0))
        self._refresh_ports()

        body = tk.Frame(self.root, bg=BG)
        body.pack(fill="both", expand=True, padx=18, pady=(0, 16))
        body.columnconfigure(0, weight=5)
        body.columnconfigure(1, weight=7)
        body.rowconfigure(0, weight=1)

        left = tk.Frame(body, bg=SURFACE, highlightbackground=BORDER, highlightthickness=1, padx=16, pady=16)
        left.grid(row=0, column=0, sticky="nsew", padx=(0, 10))

        tk.Label(left, text="Pilih warna atau difficulty", fg=INK, bg=SURFACE, font=(self.ui_font, 11, "bold")).pack(anchor="w")
        tk.Label(left, text="Tekan pad warna di board atau klik langsung dari sini", fg=MUTED, bg=SURFACE, font=(self.ui_font, 9)).pack(anchor="w", pady=(2, 12))

        grid = tk.Frame(left, bg=SURFACE)
        grid.pack(fill="both", expand=True)
        grid.columnconfigure(0, weight=1)
        grid.columnconfigure(1, weight=1)
        grid.rowconfigure(0, weight=1)
        grid.rowconfigure(1, weight=1)

        self.pad_btns: list[tk.Button] = []
        pad_subs = ["Easy · <=3 warna", "Normal · <=4 warna", "Hard · <=6 warna", "Impossible · <=6 cepat"]
        for i, cname in enumerate(COLOR_NAMES):
            rest_bg, act_bg, _, _ = PAD_PALETTE[i]
            btn = tk.Button(
                grid,
                text=f"{cname}\n{pad_subs[i]}",
                bg=rest_bg,
                fg=INK,
                activebackground=act_bg,
                activeforeground=PAD_PALETTE[i][2],
                font=(self.ui_font, 12, "bold"),
                relief="solid",
                bd=2,
                highlightbackground=act_bg,
                command=lambda cmd=str(i + 1).encode(): self._send(cmd),
            )
            btn.grid(row=i // 2, column=i % 2, sticky="nsew", padx=5, pady=5)
            self.pad_btns.append(btn)

        self.diff_strip = tk.Frame(left, bg=RECESSED, padx=10, pady=8)
        self.diff_strip.pack(fill="x", pady=(12, 0))
        self.lbl_diff = tk.Label(self.diff_strip, text="Mode aktif: menunggu pilihan difficulty", fg=MUTED, bg=RECESSED, font=(self.ui_font, 9, "bold"))
        self.lbl_diff.pack(anchor="w")

        right = tk.Frame(body, bg=BG)
        right.grid(row=0, column=1, sticky="nsew", padx=(10, 0))
        right.rowconfigure(3, weight=1)
        right.columnconfigure(0, weight=1)

        self.banner = tk.Frame(right, bg=SURFACE, highlightbackground=BORDER, highlightthickness=1, padx=18, pady=14)
        self.banner.grid(row=0, column=0, sticky="ew")
        self.lbl_main = tk.Label(self.banner, text="Pilih difficulty untuk mulai", fg=INK, bg=SURFACE, font=(self.ui_font, 16, "bold"))
        self.lbl_main.pack(anchor="w")
        self.lbl_sub = tk.Label(self.banner, text="Biru Easy, Hijau Normal, Kuning Hard, atau Merah Impossible", fg=MUTED, bg=SURFACE, font=(self.ui_font, 9))
        self.lbl_sub.pack(anchor="w", pady=(3, 0))

        metrics = tk.Frame(right, bg=BG)
        metrics.grid(row=1, column=0, sticky="ew", pady=10)
        for c in range(4):
            metrics.columnconfigure(c, weight=1)
        self.v_lvl = self._metric_card(metrics, 0, "Level", "1 / 5", "#1a73e8")
        self.v_rt = self._metric_card(metrics, 1, "Kecepatan", "- ms", "#1e9e49")
        self.v_avg = self._metric_card(metrics, 2, "Rata-rata", "- ms", INK)
        self.v_tot = self._metric_card(metrics, 3, "Total waktu", "00:00", "#b06000")

        pcard = tk.Frame(right, bg=SURFACE, highlightbackground=BORDER, highlightthickness=1, padx=16, pady=12)
        pcard.grid(row=2, column=0, sticky="ew")
        self.lbl_p_lvl = tk.Label(pcard, text="Progress level: 0 / 5 (0%)", fg=INK, bg=SURFACE, font=(self.ui_font, 9, "bold"))
        self.lbl_p_lvl.pack(anchor="w")
        self.pb_lvl = ttk.Progressbar(pcard, maximum=100, style="Studio.Horizontal.TProgressbar")
        self.pb_lvl.pack(fill="x", pady=(3, 8))

        self.lbl_p_step = tk.Label(pcard, text="Progress kombinasi: 0 / 0", fg=INK, bg=SURFACE, font=(self.ui_font, 9, "bold"))
        self.lbl_p_step.pack(anchor="w")
        self.pb_step = ttk.Progressbar(pcard, maximum=100, style="Step.Horizontal.TProgressbar")
        self.pb_step.pack(fill="x", pady=(3, 8))

        self.lbl_p_rem = tk.Label(pcard, text="Batas waktu input: -", fg=INK, bg=SURFACE, font=(self.ui_font, 9, "bold"))
        self.lbl_p_rem.pack(anchor="w")
        self.pb_rem = ttk.Progressbar(pcard, maximum=5000, value=0, style="Timer.Horizontal.TProgressbar")
        self.pb_rem.pack(fill="x", pady=(3, 0))

        lcard = tk.Frame(right, bg=SURFACE, highlightbackground=BORDER, highlightthickness=1, padx=16, pady=12)
        lcard.grid(row=3, column=0, sticky="nsew", pady=(10, 0))
        tk.Label(lcard, text="Riwayat kecepatan tiap iterasi", fg=INK, bg=SURFACE, font=(self.ui_font, 10, "bold")).pack(anchor="w")
        self.log_list = tk.Listbox(lcard, bg=RECESSED, fg=INK, font=("Consolas", 10), bd=0, highlightthickness=0, selectbackground="#d2e3fc")
        self.log_list.pack(fill="both", expand=True, pady=(8, 0))

    def _metric_card(self, parent: tk.Frame, col: int, title: str, init: str, fg: str) -> tk.Label:
        padx = (0, 6) if col < 3 else (0, 0)
        f = tk.Frame(parent, bg=SURFACE, highlightbackground=BORDER, highlightthickness=1, padx=12, pady=10)
        f.grid(row=0, column=col, sticky="ew", padx=padx)
        tk.Label(f, text=title, fg=MUTED, bg=SURFACE, font=(self.ui_font, 8, "bold")).pack(anchor="w")
        v = tk.Label(f, text=init, fg=fg, bg=SURFACE, font=(self.ui_font, 15, "bold"))
        v.pack(anchor="w", pady=(2, 0))
        return v

    def _refresh_ports(self) -> None:
        ports = list_com_ports()
        self.cmb["values"] = ports
        if ports and not self.port_var.get():
            self.port_var.set(ports[0])

    def _toggle_conn(self) -> None:
        if self.ser:
            self.stop_ev.set()
            self.ser.close()
            self.ser = None
            self.btn_conn.config(text="Hubungkan Serial", bg="#1a73e8")
            return
        port = self.port_var.get()
        if not port:
            return
        try:
            self.ser = WinSerialPort(port, 115200)
            self.stop_ev.clear()
            self.btn_conn.config(text=f"Terhubung ({port})", bg="#1e9e49")
            threading.Thread(target=self._rx_loop, daemon=True).start()
        except OSError as exc:
            self.lbl_sub.config(text=str(exc))

    def _rx_loop(self) -> None:
        buf = b""
        while not self.stop_ev.is_set() and self.ser:
            chunk = self.ser.read_chunk(256)
            if not chunk:
                continue
            buf += chunk
            while b"\n" in buf:
                line, buf = buf.split(b"\n", 1)
                s = line.decode("utf-8", errors="ignore").strip()
                if s.startswith("{"):
                    try:
                        self.rx_q.put(json.loads(s))
                    except json.JSONDecodeError:
                        pass

    def _send(self, data: bytes) -> None:
        if self.ser:
            self.ser.write_bytes(data)

    def _poll_queue(self) -> None:
        while not self.rx_q.empty():
            self._apply(self.rx_q.get_nowait())
        self.root.after(25, self._poll_queue)

    def _apply(self, p: dict) -> None:
        lvl, maxl, step, pat = p.get("lvl", 1), p.get("maxl", 5), p.get("step", 0), p.get("pat", 0)
        st, ev, col = p.get("st", "SELECT"), p.get("ev", ""), p.get("col", -1)
        tot, rt, avg, rem = p.get("tot", 0), p.get("rt", 0), p.get("avg", 0), p.get("rem", 0)
        diff = p.get("diff", 0)

        self.v_lvl.config(text=f"Lvl {lvl} / {maxl}")
        self.v_tot.config(text=fmt_clock(tot))
        self.v_avg.config(text=f"{avg} ms" if avg else "- ms")
        dname = p.get("dname") or (DIFF_NAMES[diff] if 0 <= diff < 4 else "-")
        self.lbl_diff.config(text=f"Mode aktif: {dname}" if st != "SELECT" else "Mode aktif: menunggu pilihan difficulty")

        done_lvls = maxl if st == "VICTORY" else (lvl if st == "LVL_OK" else max(0, lvl - 1))
        lvl_pct = int(done_lvls * 100 / max(1, maxl))
        self.pb_lvl["value"] = lvl_pct
        self.lbl_p_lvl.config(text=f"Progress level: {done_lvls} / {maxl} ({lvl_pct}%)")

        step_pct = int(step * 100 / pat) if pat > 0 else 0
        self.pb_step["value"] = step_pct
        self.lbl_p_step.config(text=f"Progress kombinasi: {step} / {pat}")
        self.pb_rem["value"] = rem if st == "WAIT" else 0
        self.lbl_p_rem.config(text=f"Batas waktu input: {rem / 1000:.1f} s" if st == "WAIT" else "Batas waktu input: -")

        for i, btn in enumerate(self.pad_btns):
            rest_bg, act_bg, act_fg, tint_bg = PAD_PALETTE[i]
            lit = (ev in ("SHOW", "HIT_OK") and col == i) or ev == "VICTORY" or (ev in ("WRONG", "TIMEOUT") and i == 3)
            selected = (st != "SELECT" and diff == i)
            btn.config(
                bg=act_bg if lit else (tint_bg if selected else rest_bg),
                fg=act_fg if lit else INK,
            )

        if ev == "START":
            self.iter_count = 0
            self.log_list.delete(0, "end")
        if ev in ("HIT_OK", "LVL_CLEAR", "VICTORY"):
            self.iter_count += 1
            self.v_rt.config(text=f"{rt} ms")
            cname = COLOR_NAMES[col] if 0 <= col < 4 else "-"
            self.log_list.insert(0, f"#{self.iter_count:02d}  Lvl {lvl} ({step}/{pat})  {cname:<6}  {rt:4d} ms  Benar")
        elif ev in ("WRONG", "TIMEOUT"):
            self.iter_count += 1
            self.v_rt.config(text=f"{rt} ms")
            cname = COLOR_NAMES[col] if 0 <= col < 4 else "-"
            tag = "Timeout" if ev == "TIMEOUT" else "Salah"
            self.log_list.insert(0, f"#{self.iter_count:02d}  Lvl {lvl} ({min(step + 1, pat)}/{pat})  {cname:<6}  {rt:4d} ms  {tag}")

        msg_map = {
            "SELECT": ("Pilih difficulty untuk mulai", "Tekan pad Biru, Hijau, Kuning, atau Merah di board atau klik pad", SURFACE),
            "SHOW": (f"Perhatikan urutan warna ({dname})", f"Level {lvl} dari {maxl} · {pat} warna", "#eef4fe"),
            "WAIT": (f"Tepat sekali ({rt} ms)" if p.get("ok") == 1 else "Giliran kamu menebak", f"Tebakan ke-{step + 1} dari {pat}", "#edf8f0" if p.get("ok") == 1 else SURFACE),
            "LVL_OK": (f"Level {lvl} selesai", f"Jeda lihat statistik ({rem / 1000:.1f} dtk)", "#edf8f0"),
            "VICTORY": ("Menang, semua level tuntas", f"5 level selesai dalam {fmt_clock(tot)}. Tekan Reset (PB10) lalu pilih difficulty", "#fef7e0"),
            "GAMEOVER": ("Kalah, waktu input habis" if ev == "TIMEOUT" else "Kalah, urutan salah", f"Berhenti di Level {lvl}/{maxl} · Total waktu {fmt_clock(tot)}. Tekan Reset (PB10) lalu pilih difficulty", "#fceeed"),
        }
        main_t, sub_t, bg = msg_map.get(st, (st, dname, SURFACE))
        self.banner.config(bg=bg)
        self.lbl_main.config(text=main_t, bg=bg)
        self.lbl_sub.config(text=sub_t, bg=bg)


if __name__ == "__main__":
    root = tk.Tk()
    ColorMemoryStudioApp(root)
    root.mainloop()
