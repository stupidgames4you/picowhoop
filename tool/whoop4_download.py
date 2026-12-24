#!/usr/bin/env python3
"""Pull a WHOOP 4's stored history onto this computer and keep every raw byte.

The band erases a burst once it is acknowledged, so a burst is acknowledged only
after (1) every notification of it is committed with a forced disk write and read
back, and (2) as many packets arrived as the band says it sent. A short burst gets
the failure result, which makes the band send it again. Nothing is ever written to
the band except the history commands the app itself uses.

    python whoop4_download.py --address AA:BB:.. --db C:/path/band.sqlite [--bursts N]

Tables: `notif` holds raw notifications in arrival order, `frame` the CRC-valid
frames built from them, `burst` one row per acknowledged burst.
"""
import argparse, asyncio, os, sqlite3, struct, time, zlib

SVC = "6108000{}-8d6d-82b8-614a-1c8cb0f8dcc6"
WRITE, NOTIFY = SVC.format(2), [SVC.format(i) for i in (3, 4, 5)]
ABORT, SEND_HISTORY, RESULT, DATA_RANGE = 20, 22, 23, 34
RECORD, META = 47, 49
COUNTED = {RECORD, 48, 50, 53, 54, 55}  # what the band's expected count covers
START, END, COMPLETE = 1, 2, 3
MAX_REFUSALS = 8

SCHEMA = """
CREATE TABLE IF NOT EXISTS notif(id INTEGER PRIMARY KEY, session INTEGER, recv_ms INTEGER, ch TEXT, data BLOB);
CREATE TABLE IF NOT EXISTS frame(id INTEGER PRIMARY KEY, session INTEGER, recv_ms INTEGER, type INTEGER, hex TEXT UNIQUE);
CREATE TABLE IF NOT EXISTS burst(id INTEGER PRIMARY KEY, session INTEGER, acked_ms INTEGER, token TEXT, expected INTEGER, received INTEGER);
"""


def crc8(data):
    c = 0
    for b in data:
        c ^= b
        for _ in range(8):
            c = ((c << 1) ^ 7) & 0xFF if c & 0x80 else (c << 1) & 0xFF
    return c


def command(cmd, seq, payload=b"\x00"):
    inner = bytes([35, seq & 0xFF, cmd]) + payload
    ln = struct.pack("<H", len(inner) + 4)
    return b"\xaa" + ln + bytes([crc8(ln)]) + inner + struct.pack("<I", zlib.crc32(inner))


class Frames:
    """Reassemble one characteristic's notifications into CRC-valid inner packets."""

    def __init__(self):
        self.buf, self.bad = bytearray(), 0

    def feed(self, data):
        self.buf += data
        out = []
        while True:
            i = self.buf.find(0xAA)
            if i < 0:
                self.buf.clear()
                return out
            del self.buf[:i]
            if len(self.buf) < 4:
                return out
            ln = self.buf[1] | self.buf[2] << 8
            if crc8(self.buf[1:3]) != self.buf[3] or not 7 <= ln <= 4096:
                del self.buf[0]
                continue
            if len(self.buf) < ln + 4:
                return out
            raw = bytes(self.buf[: ln + 4])
            if zlib.crc32(raw[4:-4]) == struct.unpack("<I", raw[-4:])[0]:
                out.append(raw)
                del self.buf[: ln + 4]
            else:
                self.bad += 1
                del self.buf[0]


class Drain:
    """Burst bookkeeping, free of Bluetooth so it can be tested."""

    def __init__(self, db, session):
        self.db, self.session = db, session
        self.rx = {}
        self.notifs, self.frames = [], []
        self.open, self.count, self.records = False, 0, 0
        self.last_acked, self.done = None, False

    def feed(self, ch, data):
        """Returns the actions due: ('ack', token) / ('fail', None) / ('complete', None)."""
        now = int(time.time() * 1000)
        self.notifs.append((self.session, now, ch[4:8], bytes(data)))
        actions = []
        for raw in self.rx.setdefault(ch, Frames()).feed(data):
            inner = raw[4:-4]
            self.frames.append((self.session, now, inner[0], raw.hex()))
            if inner[0] in COUNTED:
                self.count += 1
                self.records += inner[0] == RECORD
            elif inner[0] == META and len(inner) > 2:
                actions += self._marker(inner)
        return actions

    def _marker(self, inner):
        if inner[2] == START:
            self.open, self.count = True, 0
        elif inner[2] == COMPLETE:
            self.save()
            self.done = True
            return [("complete", None)]
        elif inner[2] == END and len(inner) >= 21:
            expected, token = struct.unpack_from("<I", inner, 9)[0], inner[13:21]
            if not self.open:
                # A re-offer: our acknowledgement was lost. Anything else is stray.
                return [("ack", token)] if token == self.last_acked else []
            self.open = False
            self.save()  # raises if it is not on disk, so no acknowledgement follows
            if self.count < expected:
                print(f"  short burst {self.count}/{expected}: refused, band will resend", flush=True)
                return [("fail", None)]
            self.db.execute(
                "INSERT INTO burst(session,acked_ms,token,expected,received) VALUES(?,?,?,?,?)",
                (self.session, int(time.time() * 1000), token.hex(), expected, self.count))
            self.db.commit()
            self.last_acked = token
            return [("ack", token)]
        return []

    def save(self):
        n = len(self.notifs)
        before = self.db.execute("SELECT COALESCE(MAX(id),0) FROM notif").fetchone()[0]
        self.db.executemany("INSERT INTO notif(session,recv_ms,ch,data) VALUES(?,?,?,?)", self.notifs)
        self.db.executemany("INSERT OR IGNORE INTO frame(session,recv_ms,type,hex) VALUES(?,?,?,?)", self.frames)
        self.db.commit()
        got = self.db.execute("SELECT data FROM notif WHERE id>? ORDER BY id", (before,)).fetchall()
        if [r[0] for r in got] != [r[3] for r in self.notifs]:
            raise RuntimeError(f"read-back mismatch ({len(got)}/{n})")
        self.notifs, self.frames = [], []


def open_db(path):
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    db = sqlite3.connect(path)
    db.executescript(SCHEMA)
    db.execute("PRAGMA journal_mode=WAL")
    db.execute("PRAGMA synchronous=FULL")
    return db


async def session(args, db, number, deadline):
    from bleak import BleakClient, BleakScanner
    dev = await BleakScanner.find_device_by_address(args.address, timeout=20)
    if dev is None:
        print("band not found", flush=True)
        return "lost", 0
    d, q, seq = Drain(db, number), asyncio.Queue(), 10
    bursts = refusals = 0
    async with BleakClient(dev, timeout=30) as c:
        async def send(cmd, payload=b"\x00"):
            nonlocal seq
            seq += 1
            await c.write_gatt_char(WRITE, command(cmd, seq, payload), response=True)
        for u in NOTIFY:
            await c.start_notify(u, lambda s, data, u=u: q.put_nowait((u, bytes(data))))
        print(f"connected, mtu={c.mtu_size}", flush=True)
        await send(DATA_RANGE)
        await asyncio.sleep(0.5)
        await send(SEND_HISTORY)
        last_print = quiet = time.time()
        kicks, outcome = 0, "time"
        try:
            while time.time() < deadline:
                try:
                    u, data = await asyncio.wait_for(q.get(), 5)
                except asyncio.TimeoutError:
                    if not c.is_connected:
                        outcome = "dropped"
                        break
                    if time.time() - quiet > 20:
                        if kicks == 3:
                            outcome = "idle"
                            break
                        kicks, quiet = kicks + 1, time.time()
                        await send(SEND_HISTORY)
                    continue
                before = d.count
                for action, token in d.feed(u, data):
                    if action == "ack":
                        await send(RESULT, b"\x01" + token)
                        bursts += 1
                        refusals = 0
                    elif action == "fail":
                        refusals += 1
                        if refusals >= MAX_REFUSALS:
                            outcome = "short"
                            break
                        await send(RESULT, b"\x00")
                if d.count != before:
                    quiet, kicks = time.time(), 0
                if d.done:
                    outcome = "complete"
                    break
                if outcome == "short" or (args.bursts and bursts >= args.bursts):
                    outcome = outcome if outcome == "short" else "limit"
                    break
                if time.time() - last_print > 20:
                    last_print = time.time()
                    print(f"  records={d.records} bursts={bursts} waiting={q.qsize()}", flush=True)
        finally:
            d.save()  # unacknowledged tail: kept here, and still on the band
            if c.is_connected and outcome != "complete":
                try:
                    await send(ABORT)
                except Exception as e:
                    print("abort not sent:", e, flush=True)
    bad = sum(r.bad for r in d.rx.values())
    print(f"session {number}: {outcome} records={d.records} bursts={bursts} bad_frames={bad}", flush=True)
    return outcome, d.records


async def main():
    p = argparse.ArgumentParser()
    p.add_argument("--address", required=True)
    p.add_argument("--db", required=True)
    p.add_argument("--bursts", type=int, default=0, help="stop after this many (0 = all)")
    p.add_argument("--minutes", type=float, default=60)
    args = p.parse_args()
    db = open_db(args.db)
    deadline, empty = time.time() + args.minutes * 60, 0
    while time.time() < deadline and empty < 4:
        n = db.execute("SELECT COALESCE(MAX(session),0)+1 FROM notif").fetchone()[0]
        try:
            outcome, records = await session(args, db, n, deadline)
        except Exception as e:
            print(f"session {n} error: {type(e).__name__}: {e}", flush=True)
            outcome, records = "error", 0
        if outcome in ("complete", "limit", "short", "time"):
            break
        empty = 0 if records else empty + 1
        await asyncio.sleep(3)
    print("stored:", db.execute("SELECT type,COUNT(*) FROM frame GROUP BY type").fetchall(), flush=True)


if __name__ == "__main__":
    asyncio.run(main())
