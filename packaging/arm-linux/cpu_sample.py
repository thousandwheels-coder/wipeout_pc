# Writes to the log who uses the CPU, every few seconds: processes, then the busiest threads.
# 100% = one core fully busy.
import os, time

HZ = os.sysconf("SC_CLK_TCK")
PERIOD = 10


def read(path):
    with open(path, errors="replace") as f:
        text = f.read()
    name = text[text.index("(") + 1:text.rindex(")")]
    fields = text[text.rindex(")") + 2:].split()
    return name, int(fields[11]) + int(fields[12]), fields[36]  # utime + stime, last core


def snapshot():
    procs, threads = {}, {}
    for pid in filter(str.isdigit, os.listdir("/proc")):
        try:
            name, ticks, _ = read(f"/proc/{pid}/stat")
            procs[pid] = (name, ticks)
            for tid in os.listdir(f"/proc/{pid}/task"):
                tname, tticks, core = read(f"/proc/{pid}/task/{tid}/stat")
                threads[tid] = (f"{name}/{tname}", tticks, core)
        except (OSError, ValueError):
            pass  # gone, or not ours
    return procs, threads


def top(old, new, seconds, count):
    used = [((new[k][1] - old[k][1]) * 100 / HZ / seconds, k) for k in new if k in old]
    return [(p, k) for p, k in sorted(used, reverse=True)[:count] if p >= 1]


old_procs, old_threads = snapshot()
start = time.monotonic()
while True:
    time.sleep(PERIOD)
    now = time.monotonic()
    procs, threads = snapshot()
    print("CPU processes: " + ", ".join(
        f"{procs[k][0]} {p:.0f}%" for p, k in top(old_procs, procs, now - start, 6)))
    print("CPU threads: " + ", ".join(
        f"{threads[k][0]}#{k} {p:.0f}% c{threads[k][2]}"
        for p, k in top(old_threads, threads, now - start, 12)), flush=True)
    old_procs, old_threads, start = procs, threads, now
