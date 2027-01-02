# --backfill prints history as victoriametrics json lines instead of serving
import gzip
import json
import os
import re
import struct
import subprocess
import sys
import threading
import time
from collections import defaultdict
from datetime import datetime, timedelta
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from zoneinfo import ZoneInfo

from powerfails import online, powerfails, read_nbt

ROOT = Path(sys.argv[1])
WORLD = ROOT / "World1"
MACHINES = json.loads((Path(__file__).parent / "machines.json").read_text())
PLAYERS = {"Xhoser": "faa7b5e0-12e5-409a-bb47-28c6259f867b", "Dyse225": "4a8bd3d9-64d2-4803-b08b-144a1be7b6ea"}
PORT = 9225
FIFO = "/run/minecraft.stdin"
LOCAL = ZoneInfo("America/Toronto")
# a new series has to be scraped at 0 before its first event shows up as an increase
DEBUT = 90
DAYS = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

DIMENSIONS = {
    0: "Overworld", -1: "Nether", 1: "End", 2: "Spectre", 7: "Twilight Forest", 25: "Makemake", 28: "Moon",
    29: "Mars", 30: "Asteroids", 31: "Centauri Bb", 32: "Barnarda C", 33: "Kuiper Belt", 35: "Europa", 36: "Io",
    37: "Mercury", 38: "Phobos", 39: "Venus", 40: "Deimos", 41: "Enceladus", 42: "Ceres", 43: "Ganymede",
    44: "Titan", 45: "Callisto", 46: "Oberon", 47: "Proteus", 48: "Triton", 49: "Pluto", 51: "Uranus",
    55: "Dream", 56: "Torment", 60: "Bedrock", 69: "Pocket Plane", 70: "Mirror", 71: "Jupiter", 74: "Neptune",
    77: "Saturn", 81: "Barnarda E", 82: "Barnarda F", 83: "Haumea", 84: "Vega B", 85: "T Ceti E", 86: "Miranda",
    100: "Deep Dark", 112: "Last Millenium",
}
NAMES = {"gt.blockores": "GregTech ore", "gt.blockmachines": "GregTech machine"}


def dimension(dim):
    return DIMENSIONS.get(dim, f"Dimension {dim}")


def pretty(name):
    name = name.split(":")[-1]
    if name in NAMES:
        return NAMES[name]
    if name.startswith("gt.meta"):
        return "GregTech part"
    name = re.sub(r"^(tile|item)\.", "", name)
    name = re.sub(r"(?<=[a-z])(?=[A-Z])", " ", name).replace("_", " ").replace(".", " ").strip()
    return name[:1].upper() + name[1:]


class Metrics:
    def __init__(self):
        self.series = {}

    def add(self, name, value, **labels):
        key = ("minecraft_" + name, tuple(sorted(labels.items())))
        self.series[key] = self.series.get(key, 0) + value

    def render(self):
        out, last = [], None
        for (name, labels), value in sorted(self.series.items()):
            if name != last:
                out.append(f"# TYPE {name} {'counter' if name.endswith('_total') else 'gauge'}")
                last = name
            text = ",".join(f"{k}={json.dumps(str(v), ensure_ascii=False)}" for k, v in labels)
            out.append(f"{name}{{{text}}} {value}" if text else f"{name} {value}")
        return "\n".join(out) + "\n"


LINE = re.compile(r"\[(\d\d):(\d\d):(\d\d)\] \[Server thread/(?:INFO|WARN)\]: (.*)")
WHO = "|".join(PLAYERS)
EVENTS = [
    ("start", re.compile(r"(Starting) minecraft server version()")),
    ("stop", re.compile(r"(Stopping) server()$")),
    ("backup", re.compile(r"(Turned off) world auto-saving()")),
    ("lag", re.compile(r"(Can't keep up)!.* Running (\d+)ms behind")),
    ("tick", re.compile(r"Dim (0) : Mean tick time: ([\d.]+) ms")),
    ("join", re.compile(rf"({WHO}) joined the game()$")),
    ("leave", re.compile(rf"({WHO}) left the game()$")),
    ("achievement", re.compile(rf"({WHO}) has just earned the achievement \[(.*)\]$")),
    ("chat", re.compile(rf"<({WHO})> ()")),
    ("death", re.compile(rf"({WHO}) (?!lost connection|moved )(.+?)(?: using \[.*\])?$")),
]


# lines only carry a time, and every file covers a single day
def parse_log(path):
    if path.suffix == ".gz":
        day = path.name[:10]
        lines = gzip.open(path, "rt", errors="replace").read().splitlines()
        # the server ran in utc before it moved to enrai
        zone = ZoneInfo("UTC") if day < "2026-03" else LOCAL
        day = datetime.fromisoformat(day)
    else:
        with path.open(errors="replace") as f:
            stat = os.fstat(f.fileno())
            lines = f.read().rpartition("\n")[0].splitlines()
        zone = LOCAL
        day = datetime.fromtimestamp(stat.st_mtime)
    when = None
    for line in lines:
        m = LINE.match(line)
        if not m:
            continue
        when = day.replace(hour=int(m[1]), minute=int(m[2]), second=int(m[3]), microsecond=0, tzinfo=zone).timestamp()
        for kind, pattern in EVENTS:
            if e := pattern.match(m[4]):
                yield when, kind, e[1], e[2]
                break
    # playtime counts up to here if the server crashed
    if when and path.suffix == ".gz":
        yield when, "last", "", ""


class History:
    def __init__(self):
        self.now = 0
        self.files, self.done = set(), set()
        self.online = {}
        self.play = {(p, d, h): 0 for p in PLAYERS for d in range(7) for h in range(24)}
        self.together = 0
        self.sessions = dict.fromkeys(PLAYERS, 0)
        self.longest = dict.fromkeys(PLAYERS, 0)
        self.seen = {}
        self.counts = defaultdict(int)
        self.first = {}
        self.lag = {(k, c): 0 for k in ("spikes", "seconds") for c in ("backup", "other")}
        self.backup = 0
        self.tick = None
        self.recent = []

    def unread(self):
        events = []
        for path in (ROOT / "logs").glob("????-??-??-*.log.gz"):
            if path.name not in self.files:
                try:
                    events += parse_log(path)
                    self.files.add(path.name)
                except (EOFError, gzip.BadGzipFile):
                    pass  # still being rotated
        events += parse_log(ROOT / "logs/latest.log")
        # stable sort, so a second's events stay in log order
        return [e for e in sorted(dict.fromkeys(events), key=lambda e: e[0]) if e not in self.done]

    def advance(self, until):
        while self.online and self.now < until:
            at = datetime.fromtimestamp(self.now, LOCAL)
            step = min(until, self.now - at.minute * 60 - at.second + 3600) - self.now
            for player in self.online:
                self.play[player, at.weekday(), at.hour] += step
            if len(self.online) == len(PLAYERS):
                self.together += step
            self.now += step
        self.now = max(self.now, until)
        for player, since in self.online.items():
            self.seen[player] = self.now
            self.longest[player] = max(self.longest[player], self.now - since)

    def feed(self, event):
        self.done.add(event)
        when, kind, who, what = event
        if kind == "start":
            self.online.clear()
        self.advance(when)
        if kind == "stop":
            self.online.clear()
        elif kind == "join":
            self.online.setdefault(who, when)
            self.sessions[who] += 1
        elif kind == "leave":
            self.online.pop(who, None)
        elif kind == "backup":
            self.backup = when
        elif kind == "tick":
            self.tick = when, float(what)
        elif kind == "lag":
            cause = "backup" if when - self.backup < 90 else "other"
            self.lag["spikes", cause] += 1
            self.lag["seconds", cause] += int(what) / 1000
        elif kind in ("death", "achievement", "chat"):
            self.counts[kind, who, what] += 1
            self.first.setdefault((kind, who, what), when)
            if kind != "chat":
                self.recent = [*self.recent, (when, who, kind, what)][-30:]

    def counters(self, m, everything=True):
        m.add("together_seconds_total", self.together)
        for player, n in self.sessions.items():
            m.add("sessions_total", n, player=player)
        for (what, cause), n in self.lag.items():
            m.add(f"lag_{what}_total", n, cause=cause)
        if not everything:
            return
        for (player, day, hour), seconds in self.play.items():
            m.add("playtime_seconds_total", seconds, player=player, weekday=f"{day + 1} {DAYS[day]}", hour=f"{hour:02}")
        for (kind, player, what), n in self.counts.items():
            if self.now - self.first[kind, player, what] < DEBUT:
                n = 0
            if kind == "death":
                m.add("deaths_total", n, player=player, cause=what)
            else:
                m.add({"achievement": "achievements_total", "chat": "chat_messages_total"}[kind], n, player=player)

    def gauges(self, m, up):
        for player in PLAYERS:
            here = up and player in self.online
            m.add("online", int(here), player=player)
            m.add("longest_session_seconds", self.longest[player], player=player)
            if here:
                m.add("session_start_timestamp", self.online[player], player=player)
            if player in self.seen:
                m.add("last_seen_timestamp", self.seen[player], player=player)
        if self.backup:
            m.add("last_snapshot_timestamp", self.backup)
        if up and self.tick and self.now - self.tick[0] < 180:
            m.add("tick_milliseconds", self.tick[1])
            m.add("tps", min(20, 1000 / max(self.tick[1], 0.001)))


class Save:
    def __init__(self):
        self.ids = {}
        self.quests = None
        self.sizes = {}
        self.sized = 0

    # vanilla stats use numeric ids, level.dat maps them to names
    def name(self, kind, key):
        if key.startswith("autogen."):
            return pretty(key[8:])
        if key.isdigit():
            if not self.ids:
                for entry in read_nbt(WORLD / "level.dat")["FML"]["ItemData"]:
                    self.ids[entry["K"][0], entry["V"]] = entry["K"][1:]
            key = self.ids.get(("\x01" if kind == "mineBlock" else "\x02", int(key))) or self.ids.get(("\x01", int(key)), key)
        return pretty(key)

    def stats(self, m):
        groups = {
            "mineBlock": ("blocks_mined_total", "block"),
            "craftItem": ("items_crafted_total", "item"),
            "killEntity": ("mobs_killed_total", "mob"),
        }
        distances = {"walk": "Walking", "fly": "Flying", "horse": "Horse", "swim": "Swimming", "dive": "Diving", "climb": "Climbing", "fall": "Falling"}
        plain = {
            "jump": "Jumps", "drop": "Items dropped", "animalsBred": "Animals bred", "blockChiseled": "Blocks chiseled",
            "playerKills": "Friends killed", "fishCaught": "Fish caught",
            "ae2.ItemsInserted": "AE2 items inserted", "ae2.ItemsExtracted": "AE2 items extracted",
        }
        for player, uuid in PLAYERS.items():
            stats = json.loads((WORLD / f"stats/{uuid}.json").read_text())
            m.add("afk_seconds_total", stats.get("serverutilities.stat.time_afk", 0) / 20, player=player)
            for key, value in stats.items():
                if not key.startswith("stat.") or not isinstance(value, int):
                    continue
                key = key[5:]
                kind, _, rest = key.partition(".")
                if kind in groups and value:
                    metric, label = groups[kind]
                    name = pretty(rest.split(".")[-1]) if kind == "killEntity" else self.name(kind, rest)
                    m.add(metric, value, player=player, **{label: name})
                elif key.endswith("OneCm") and key[:-5] in distances:
                    m.add("distance_meters_total", value / 100, player=player, mode=distances[key[:-5]])
                elif key in plain:
                    m.add("stat_total", value, player=player, stat=plain[key])

    def players(self, m):
        for player, uuid in PLAYERS.items():
            data = read_nbt(WORLD / f"playerdata/{uuid}.dat")
            m.add("health", data.get("HealF", data.get("Health", 0)), player=player)
            m.add("food", data["foodLevel"], player=player)
            m.add("xp_level", data["XpLevel"], player=player)
            m.add("dimension", data["Dimension"], player=player)
            m.add("location", 1, player=player, dimension=dimension(data["Dimension"]))
            for axis, value in zip("xyz", data["Pos"]):
                m.add("position", round(value), player=player, axis=axis)

    # {chapter: quest ids}, {quest id: name}, {quest id: first completion}
    def quest_log(self):
        def quest(entry):
            return entry["questIDHigh:4"], entry["questIDLow:4"]

        def label(entry):
            return re.sub("§.", "", entry["properties:10"]["betterquesting:10"]["name:8"]).strip()

        path = WORLD / "betterquesting/QuestDatabase.json"
        stamp = path.stat().st_mtime
        if not self.quests or self.quests[0] != stamp:
            db = json.loads(path.read_text())
            chapters = {label(line): {quest(q) for q in line["quests:9"].values()} for line in db["questLines:9"].values()}
            self.quests = stamp, chapters, {quest(q): label(q) for q in db["questDatabase:9"].values()}
        _, chapters, names = self.quests
        done = {}
        for uuid in PLAYERS.values():
            progress = json.loads((WORLD / f"betterquesting/QuestProgress/{uuid}.json").read_text())
            for entry in progress["questProgress:9"].values():
                for completion in entry.get("completed:9", {}).values():
                    when = completion["timestamp:4"] / 1000 or float("inf")
                    done[quest(entry)] = min(when, done.get(quest(entry), float("inf")))
        # a few have no time, count those from the beginning
        done = {q: 0 if t == float("inf") else t for q, t in done.items() if q in names}
        return chapters, names, done

    def disk(self, m):
        if time.time() - self.sized > 600:
            self.sizes, self.sized = defaultdict(int), time.time()
            for path in WORLD.rglob("*"):
                part = path.relative_to(WORLD).parts[0]
                if path.name.startswith("DistantHorizons.sqlite"):
                    part = "Distant Horizons"
                elif part == "region":
                    part = "Overworld"
                elif d := re.fullmatch(r"DIM(-?\d+)", part):
                    part = dimension(int(d[1]))
                else:
                    part = "Other"
                try:
                    if path.is_file():
                        self.sizes[part] += path.stat().st_size
                except FileNotFoundError:
                    pass
        for part, size in self.sizes.items():
            if size > 1 << 20:
                m.add("world_bytes", size, part=part)


def quest_counters(m, quests, until=float("inf"), everything=True):
    chapters, _, done = quests
    m.add("quests_completed_total", sum(t <= until for t in done.values()))
    for chapter, ids in chapters.items() if everything else ():
        m.add("chapter_quests_completed_total", sum(q in done and done[q] <= until for q in ids), chapter=chapter)


# gregtech forgets a machine once its alert is dismissed, so keep totals next to the world
class Powerfails:
    def __init__(self):
        self.path = ROOT / "powerfails.json"
        self.known = self.path.exists()
        self.state = json.loads(self.path.read_text()) if self.known else {}

    def update(self, save=True):
        before = json.dumps(self.state)
        for path in (WORLD / "gtnhteams").glob("*.json"):
            for (dim, x, y, z), count, machine, last in powerfails(path):
                key = f"{dim} {x} {y} {z} {machine}"
                old = self.state.get(key, {"total": 0, "count": 0, "last": 0, "born": time.time() if self.known else 0})
                if last > old["last"]:
                    new = count - old["count"] if count > old["count"] else count
                    self.state[key] = {**old, "total": old["total"] + new, "count": count, "last": last}
        if save and json.dumps(self.state) != before:
            tmp = self.path.with_suffix(".tmp")
            tmp.write_text(json.dumps(self.state))
            tmp.replace(self.path)
            self.known = True

    def metrics(self, m, until=float("inf"), gauges=True):
        for key, entry in self.state.items():
            dim, x, y, z, machine = key.split()
            labels = {"machine": MACHINES.get(machine) or f"Machine {machine}", "dimension": dimension(int(dim)), "place": f"{x} {y} {z}"}
            fresh = time.time() - entry["born"] < DEBUT
            m.add("powerfails_total", 0 if fresh or entry["last"] > until else entry["total"], **labels)
            if gauges:
                m.add("last_powerfail_timestamp", entry["last"], **labels)


def jvm(m):
    ticks = os.sysconf("SC_CLK_TCK")
    for path in Path("/tmp/hsperfdata_minecraft").glob("*"):
        try:
            stat = Path(f"/proc/{path.name}/stat").read_text().rpartition(")")[2].split()
        except FileNotFoundError:
            continue
        out = subprocess.run(["jstat", "-gc", path.name], capture_output=True, text=True, timeout=20, check=True).stdout
        gc = dict(zip(*(line.split() for line in out.splitlines()[:2])))
        used, size = (sum(float(gc[k]) for k in keys) * 1024 for keys in (("S0U", "S1U", "EU", "OU"), ("S0C", "S1C", "EC", "OC")))
        boot = next(int(line.split()[1]) for line in Path("/proc/stat").read_text().splitlines() if line.startswith("btime"))
        m.add("heap_used_bytes", used)
        m.add("heap_committed_bytes", size)
        m.add("gc_seconds_total", float(gc["GCT"]))
        m.add("cpu_seconds_total", (int(stat[11]) + int(stat[12])) / ticks)
        m.add("resident_bytes", int(stat[21]) * os.sysconf("SC_PAGE_SIZE"))
        m.add("start_timestamp", boot + int(stat[19]) / ticks)
        return


def console(command):
    try:
        fd = os.open(FIFO, os.O_WRONLY | os.O_NONBLOCK)
        try:
            os.write(fd, command.encode() + b"\n")
        finally:
            os.close(fd)
    except OSError:
        pass


def catch_up(history, until):
    for event in history.unread():
        if event[0] <= until:
            history.feed(event)


def collect(history, save, fails):
    m = Metrics()
    count = online()
    up = count is not None
    m.add("up", int(up))
    m.add("players_online", count or 0)

    def log():
        # stay behind the log a little, so a restart replays to the same numbers
        until = int(time.time()) - 2
        catch_up(history, until)
        if up:
            history.advance(until)
        history.counters(m)
        history.gauges(m, up)

    def quests():
        chapters, names, done = book = save.quest_log()
        quest_counters(m, book)
        m.add("quests", len(names))
        for chapter, ids in chapters.items():
            m.add("chapter_quests", len(ids), chapter=chapter)
        for quest, when in sorted(done.items(), key=lambda q: q[1])[-30:]:
            recent.append((when, "Team", "quest", names[quest]))

    def powerfail():
        fails.update()
        fails.metrics(m)

    recent = []
    for part in (log, quests, powerfail, lambda: save.stats(m), lambda: save.players(m), lambda: save.disk(m), lambda: jvm(m)):
        try:
            part()
        except (OSError, EOFError, ValueError, KeyError, IndexError, struct.error, subprocess.SubprocessError) as e:
            print(type(e).__name__, e, flush=True)  # usually caught mid-save
    for when, who, kind, what in sorted(recent + history.recent)[-30:]:
        m.series["minecraft_recent_event_timestamp", (("event", what), ("kind", kind), ("player", who))] = when
    return m.render()


def serve():
    page = b""

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            self.send_response(200 if page else 503)
            self.send_header("Content-Type", "text/plain; version=0.0.4; charset=utf-8")
            self.end_headers()
            self.wfile.write(page)

        def log_message(self, *_):
            pass

    threading.Thread(target=ThreadingHTTPServer(("", PORT), Handler).serve_forever, daemon=True).start()
    history, save, fails = History(), Save(), Powerfails()
    turn = 0
    while True:
        page = collect(history, save, fails).encode()
        if turn % 2 == 0:
            console("forge tps 0")
        turn += 1
        time.sleep(30)


def backfill():
    history, quests, fails = History(), Save().quest_log(), Powerfails()
    fails.update(save=False)
    events = history.unread()
    now = int(time.time())
    first = max(int(events[0][0]), int((datetime.now() - timedelta(days=364)).timestamp())) // 3600 * 3600
    samples = defaultdict(lambda: ([], []))
    minutes = {p: ([], []) for p in PLAYERS}
    i = 0
    for minute in range(first, now, 60):
        while i < len(events) and events[i][0] <= minute:
            history.feed(events[i])
            i += 1
        # a crashed session ends at the last line, the next event says whether it did
        crashed = i < len(events) and events[i][1] == "start"
        if not crashed:
            history.advance(minute)
        for player, (stamps, values) in minutes.items():
            stamps.append(minute * 1000)
            values.append(int(player in history.online and not crashed))
        if minute % 300 == 0:
            m, hourly = Metrics(), minute % 3600 == 0
            history.counters(m, hourly)
            quest_counters(m, quests, minute, hourly)
            fails.metrics(m, minute, gauges=False)
            for key, value in m.series.items():
                stamps, values = samples[key]
                if not stamps and minute > first:
                    stamps.append((minute - 3600) * 1000)
                    values.append(0)
                stamps.append(minute * 1000)
                values.append(value)

    def line(name, labels, stamps, values):
        metric = {"__name__": name, "job": "minecraft", "instance": "enrai", **dict(labels)}
        print(json.dumps({"metric": metric, "values": values, "timestamps": stamps}, ensure_ascii=False))

    for player, points in minutes.items():
        samples["minecraft_online", (("player", player),)] = points
    for (name, labels), (stamps, values) in samples.items():
        for at in range(0, len(stamps), 50000):
            line(name, labels, stamps[at:at + 50000], values[at:at + 50000])


if __name__ == "__main__":
    backfill() if "--backfill" in sys.argv else serve()
