"""Vertical LCD Desktop UI for STM32F411 Color Memory (115200 baud UART).

Zero external dependencies on Windows (uses stdlib tkinter + win32 kernel32 COM API).
"""
import ctypes
from ctypes import wintypes
import json
import queue
import threading
import tkinter as tk
from tkinter import ttk
import winreg


GENERIC_READ = 0x80000000
GENERIC_WRITE = 0x40000000
OPEN_EXISTING = 3
INVALID_HANDLE = ctypes.c_void_p(-1).value
COLOR_NAMES = ["BIRU", "HIJAU", "KUNING", "MERAH"]
PAD_HEX = [("#112240", "#2f8cff"), ("#0e2b20", "#22d67a"), ("#33280a", "#ffd233"), ("#331018", "#ff4757")]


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
        dcb.fFlags = 0x0001  # fBinary = 1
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


class VerticalLcdApp:
    def __init__(self, root: tk.Tk):
        self.root = root
        self.root.title("Color Memory — Vertical LCD UI")
        self.root.geometry("440x820")
        self.root.configure(bg="#070b12")
        self.ser: WinSerialPort | None = None
        self.stop_ev = threading.Event()
        self.rx_q: queue.Queue[dict] = queue.Queue()
        self.iter_count = 0
        self._build_ui()
        self._poll_queue()

    def _build_ui(self) -> None:
        hdr = tk.Frame(self.root, bg="#0c1320", pady=8, padx=12)
        hdr.pack(fill="x")
        tk.Label(hdr, text="COLOR MEMORY LCD", fg="#00e5ff", bg="#0c1320", font=("Segoe UI", 13, "bold")).pack(anchor="w")

        conn = tk.Frame(hdr, bg="#0c1320")
        conn.pack(fill="x", pady=(6, 0))
        self.port_var = tk.StringVar()
        self.cmb = ttk.Combobox(conn, textvariable=self.port_var, width=10, state="readonly")
        self.cmb.pack(side="left")
        tk.Button(conn, text="Refresh", command=self._refresh_ports, bg="#131e30", fg="#e6f0ff", relief="flat").pack(side="left", padx=4)
        self.btn_conn = tk.Button(conn, text="Connect", command=self._toggle_conn, bg="#12487a", fg="#fff", relief="flat", padx=10)
        self.btn_conn.pack(side="left", padx=4)
        tk.Button(conn, text="Menu (R)", command=lambda: self._send(b"r"), bg="#131e30", fg="#e6f0ff", relief="flat").pack(side="right")
        self._refresh_ports()

        self.banner = tk.Frame(self.root, bg="#132036", bd=1, relief="solid", pady=12, padx=10)
        self.banner.pack(fill="x", padx=12, pady=8)
        self.lbl_main = tk.Label(self.banner, text="PILIH DIFFICULTY", fg="#fff", bg="#132036", font=("Segoe UI", 16, "bold"))
        self.lbl_main.pack()
        self.lbl_sub = tk.Label(self.banner, text="Biru=Easy | Hijau=Normal | Kuning=Hard | Merah=Impossible", fg="#9ab0d1", bg="#132036", font=("Segoe UI", 9))
        self.lbl_sub.pack(pady=(3, 0))

        met = tk.Frame(self.root, bg="#070b12")
        met.pack(fill="x", padx=12)
        self.v_lvl = self._metric_box(met, "LEVEL", "1 / 5", "#00e5ff")
        self.v_rt = self._metric_box(met, "SPEED", "- ms", "#e6f0ff")
        self.v_tot = self._metric_box(met, "TOTAL TIMER", "0.0 s", "#ffd233")

        dcard = tk.Frame(self.root, bg="#0e1624", padx=10, pady=8)
        dcard.pack(fill="x", padx=12, pady=8)
        tk.Label(dcard, text="DIFFICULTY SELECTION", fg="#7f93b3", bg="#0e1624", font=("Segoe UI", 9, "bold")).pack(anchor="w")
        drow = tk.Frame(dcard, bg="#0e1624")
        drow.pack(fill="x", pady=(6, 0))
        self.diff_btns = []
        specs = [("EASY\n<=3 Normal", b"1"), ("NORMAL\n<=4 Normal", b"2"), ("HARD\n<=6 Normal", b"3"), ("IMPOSSIBLE\n<=6 Cepat!", b"4")]
        for i, (txt, cmd) in enumerate(specs):
            b = tk.Button(drow, text=txt, bg="#0b111c", fg="#e6f0ff", font=("Segoe UI", 8, "bold"),
                          relief="solid", bd=1, command=lambda c=cmd: self._send(c))
            b.pack(side="left", expand=True, fill="x", padx=2)
            self.diff_btns.append(b)

        pcard = tk.Frame(self.root, bg="#0e1624", padx=12, pady=10)
        pcard.pack(fill="x", padx=12)
        self.lbl_p_lvl = tk.Label(pcard, text="Progress Level: 0/5 (0%)", fg="#c5d6f0", bg="#0e1624", font=("Segoe UI", 9))
        self.lbl_p_lvl.pack(anchor="w")
        self.pb_lvl = ttk.Progressbar(pcard, maximum=100)
        self.pb_lvl.pack(fill="x", pady=(2, 8))

        self.lbl_p_step = tk.Label(pcard, text="Progress Kombinasi: 0/0", fg="#c5d6f0", bg="#0e1624", font=("Segoe UI", 9))
        self.lbl_p_step.pack(anchor="w")
        self.pb_step = ttk.Progressbar(pcard, maximum=100)
        self.pb_step.pack(fill="x", pady=(2, 8))

        self.lbl_p_rem = tk.Label(pcard, text="Timeout Input: 5.0 s", fg="#c5d6f0", bg="#0e1624", font=("Segoe UI", 9))
        self.lbl_p_rem.pack(anchor="w")
        self.pb_rem = ttk.Progressbar(pcard, maximum=5000, value=5000)
        self.pb_rem.pack(fill="x", pady=(2, 0))

        lrow = tk.Frame(self.root, bg="#070b12")
        lrow.pack(fill="x", padx=12, pady=10)
        self.led_lbls = []
        for i, cname in enumerate(COLOR_NAMES):
            lbl = tk.Label(lrow, text=cname, bg=PAD_HEX[i][0], fg="#9ab0d1", font=("Segoe UI", 9, "bold"), height=2, relief="ridge", bd=2)
            lbl.pack(side="left", expand=True, fill="x", padx=3)
            self.led_lbls.append(lbl)

        lcard = tk.Frame(self.root, bg="#0e1624", padx=10, pady=8)
        lcard.pack(fill="both", expand=True, padx=12, pady=(0, 10))
        lh = tk.Frame(lcard, bg="#0e1624")
        lh.pack(fill="x")
        tk.Label(lh, text="KECEPATAN PER ITERASI", fg="#7f93b3", bg="#0e1624", font=("Segoe UI", 9, "bold")).pack(side="left")
        self.lbl_avg = tk.Label(lh, text="AVG: - ms", fg="#00e5ff", bg="#0e1624", font=("Segoe UI", 9, "bold"))
        self.lbl_avg.pack(side="right")
        self.log_list = tk.Listbox(lcard, bg="#080d16", fg="#e6f0ff", font=("Consolas", 10), bd=0, highlightthickness=0)
        self.log_list.pack(fill="both", expand=True, pady=(6, 0))

    def _metric_box(self, parent: tk.Frame, title: str, init: str, fg: str) -> tk.Label:
        f = tk.Frame(parent, bg="#0e1624", padx=6, pady=8)
        f.pack(side="left", expand=True, fill="x", padx=3)
        tk.Label(f, text=title, fg="#7f93b3", bg="#0e1624", font=("Segoe UI", 8, "bold")).pack()
        v = tk.Label(f, text=init, fg=fg, bg="#0e1624", font=("Segoe UI", 14, "bold"))
        v.pack()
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
            self.btn_conn.config(text="Connect", bg="#12487a")
            return
        port = self.port_var.get()
        if not port:
            return
        try:
            self.ser = WinSerialPort(port, 115200)
            self.stop_ev.clear()
            self.btn_conn.config(text="Connected", bg="#11583a")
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

        self.v_lvl.config(text=f"{lvl} / {maxl}")
        self.v_tot.config(text=f"{tot / 1000:.1f} s")
        self.lbl_avg.config(text=f"AVG: {avg} ms" if avg else "AVG: - ms")
        for i, b in enumerate(self.diff_btns):
            b.config(bg=PAD_HEX[i][1] if i == p.get("diff", 0) else "#0b111c",
                     fg="#000" if i == p.get("diff", 0) else "#e6f0ff")

        done_lvls = maxl if st == "VICTORY" else (lvl if st == "LVL_OK" else max(0, lvl - 1))
        lvl_pct = int(done_lvls * 100 / max(1, maxl))
        self.pb_lvl["value"] = lvl_pct
        self.lbl_p_lvl.config(text=f"Progress Level: {done_lvls}/{maxl} ({lvl_pct}%)")

        step_pct = int(step * 100 / pat) if pat > 0 else 0
        self.pb_step["value"] = step_pct
        self.lbl_p_step.config(text=f"Progress Kombinasi: {step}/{pat}")
        self.pb_rem["value"] = rem if st == "WAIT" else 0
        self.lbl_p_rem.config(text=f"Timeout Input: {rem / 1000:.1f} s" if st == "WAIT" else "Timeout Input: -")

        for i, lbl in enumerate(self.led_lbls):
            active = (ev in ("SHOW", "HIT_OK") and col == i) or ev == "VICTORY" or (ev in ("WRONG", "TIMEOUT") and i == 3)
            lbl.config(bg=PAD_HEX[i][1] if active else PAD_HEX[i][0], fg="#000" if active else "#9ab0d1")

        if ev == "START":
            self.iter_count = 0
            self.log_list.delete(0, "end")
        if ev in ("HIT_OK", "LVL_CLEAR", "VICTORY"):
            self.iter_count += 1
            self.v_rt.config(text=f"{rt} ms")
            cname = COLOR_NAMES[col] if 0 <= col < 4 else "-"
            self.log_list.insert(0, f"#{self.iter_count:02d} L{lvl} ({step}/{pat}) {cname:<6} {rt:4d}ms [BENAR]")
        elif ev in ("WRONG", "TIMEOUT"):
            self.iter_count += 1
            self.v_rt.config(text=f"{rt} ms")
            cname = COLOR_NAMES[col] if 0 <= col < 4 else "-"
            self.log_list.insert(0, f"#{self.iter_count:02d} L{lvl} ({min(step+1,pat)}/{pat}) {cname:<6} {rt:4d}ms [SALAH]")

        msg_map = {
            "SELECT": ("PILIH DIFFICULTY", "Tekan Biru/Hijau/Kuning/Merah di board", "#132036"),
            "SHOW": (f"PERHATIKAN POLA ({p.get('dname', '')})", f"Level {lvl}/{maxl} - {pat} warna", "#132036"),
            "WAIT": (f"BENAR! ({rt} ms)" if p.get("ok") == 1 else "GILIRAN KAMU!", f"Tebakan ke-{step+1} dari {pat}", "#103824" if p.get("ok") == 1 else "#132036"),
            "LVL_OK": (f"LEVEL {lvl} SELESAI!", f"Jeda lihat stat... ({rem / 1000:.1f}s)", "#103824"),
            "VICTORY": ("MENANG! VICTORY!", f"5 Level Tuntas! Total Waktu: {tot / 1000:.1f}s (Tekan PB10)", "#3b300b"),
            "GAMEOVER": ("KALAH (TIME OUT)" if ev == "TIMEOUT" else "KALAH (SALAH TEBAK)", f"Level {lvl}/{maxl} | Total Waktu: {tot / 1000:.1f}s (Tekan PB10)", "#3b1018"),
        }
        main_t, sub_t, bg = msg_map.get(st, (st, p.get("dname", ""), "#132036"))
        self.banner.config(bg=bg)
        self.lbl_main.config(text=main_t, bg=bg)
        self.lbl_sub.config(text=sub_t, bg=bg)


if __name__ == "__main__":
    root = tk.Tk()
    VerticalLcdApp(root)
    root.mainloop()
