# P1 — Home Lab Build
## 1. Purpose

This lab is where I learn cybersecurity in the safest possible way. It is a place where breaking things is allowed, built so that nothing vulnerable can be reached from outside and nothing inside can reach out.

## 2. Architecture

```
MacBook Air M1 (macOS host)
└── UTM (default shared network, not bridged)
    └── Kali Linux VM  ── 4 GB RAM · 4 CPU cores · 60 GB disk
        ├── My tools (terminal, Firefox, curl, Docker)
        └── labnet  ── internal Docker network, 172.30.0.0/24, no route out
            ├── OWASP Juice Shop  172.30.0.2:3000
            └── Temporary test containers (busybox, used for isolation tests)
```

The Mac runs one virtual machine, Kali Linux, in UTM. UTM uses its default shared network, so Kali can reach the internet for updates but is not directly visible to other devices on my home Wi-Fi. Inside Kali, the vulnerable target (OWASP Juice Shop) runs as a Docker container on `labnet`, an internal network with no route to the outside. Kali can reach the target, but the target cannot reach the internet, and nothing outside Kali, including my Mac, can reach the target. Juice Shop does not publish any ports.

## 3. Components and versions

| Component | Version | How I checked |
|---|---|---|
| Host | MacBook Air M1, 8 GB RAM, macOS 27.0 (Golden Gate) | Apple menu → About This Mac |
| Hypervisor | UTM 5.0.9 (132) | UTM → About UTM |
| VM hardware | QEMU 10.0 ARM virtual machine (virt-10.0), ARM64 | UTM VM settings |
| Kali Linux | 2026.3 (kali-rolling), kernel 7.2.15+kali-arm64 | `grep VERSION /etc/os-release`, `uname -r` |
| Docker | 28.5.2 | `docker --version` |
| Target | OWASP Juice Shop (image `bkimminich/juice-shop`) | `curl -s http://172.30.0.2:3000/rest/admin/application-version` |

## 4. Design decisions

**Hypervisor: UTM instead of VMware Fusion.** Both are free for personal use, but UTM is a direct download with no Broadcom account or approval wait, supports snapshots, and has an official Kali installation guide.

**Memory: 4 GB for Kali instead of 6 GB.** My Mac has 8 GB. Giving Kali 6 GB would leave macOS too little and cause memory pressure. 4 GB is enough for Kali, Docker and Juice Shop together. If macOS shows red memory pressure in Activity Monitor, I close Mac apps first, then lower Kali to 3 GB.

**CPU: 4 of 8 cores instead of all 8.** Kali gets enough power for tools and containers, and macOS keeps the rest so the Mac stays responsive.

**Disk: 60 GB instead of 30 GB.** Kali already uses about 15 GB, and Docker images, updates and the targets added in later chapters will need more space. 60 GB leaves room to grow without rebuilding the VM.

**Network: internal Docker network instead of publishing a port (`-p 3000:3000`).** Publishing the port would expose the vulnerable app on Kali's network interfaces, and the container could still reach the internet. An internal network blocks both directions: inbound isolation stops anyone else from attacking my vulnerable app, and outbound isolation stops a compromised target from downloading more malware or attacking others.

**UTM networking: shared (default) instead of bridged.** Bridged mode would put Kali directly on my home Wi-Fi, visible to every device. Shared mode keeps it behind my Mac.

## 5. Isolation tests

| Test | Command | Expected | Actual | Result | Proves |
|---|---|---|---|---|---|
| T1 Kali → target | `curl -s -o /dev/null -w "%{http_code}\n" http://172.30.0.2:3000` | `200` | `200` | Pass | The lab works |
| T2a Control: normal Docker network → internet | `docker run --rm busybox wget -q -T 5 -O- http://example.com \| head -3` | HTML page | `<!doctype html>` `<html>` `<head>` | Pass | The test method itself works |
| T2b labnet → internet | `docker run --rm --network labnet busybox wget -q -T 5 -O- http://example.com` | Failure | `wget: bad address 'example.com'` | Pass | A compromised target cannot download tools or attack others |
| T3 Mac → target (run in macOS Terminal) | `curl -m 5 http://172.30.0.2:3000` | Timeout | `curl: (28) Connection timed out after 5003 milliseconds` | Pass | No device outside Kali can reach the target |
| T4a Published ports | `docker port juice` | No output | No output | Pass | Juice Shop is not published on any interface |
| T4b labnet is internal | `docker network inspect -f '{{.Internal}}' labnet` | `true` | `true` | Pass | The configuration matches the design |

## 6. Problems and fixes

**Problem 1: "Read-only file system" when deleting a file for the snapshot test**
- **What happened:** I ran `sudo rm /usr/bin/nano` (Exercise 6.2) and got `Read-only file system`.
- **Cause:** I was in the macOS Terminal, not in Kali. macOS System Integrity Protection (SIP) keeps system folders read-only, even for root.
- **Fix:** I ran the command inside Kali instead, and confirmed with `uname -a` (Linux, not Darwin).
- **Lesson:** Always check which machine I am on before running `sudo`. SIP is a good example of defence in depth: root alone is not enough to change macOS system files.

**Problem 2: Kali's root filesystem stuck read-only**
- **What happened:** Inside Kali, file changes also failed with `Read-only file system`.
- **Evidence:** `findmnt /` showed `ro,relatime`. `dmesg` showed the disk mounted read-only at boot with no EXT4 errors. `df -h /` showed 38 GB free, and `/proc/cmdline` showed a normal (not live) boot. So the disk was healthy, but the normal switch from read-only to read-write after boot did not happen.
- **Temporary fix:** `sudo mount -o remount,rw /`, which was safe because there were no disk errors.
- **Permanent fix:** I took a snapshot, backed up /etc/fstab, corrected the line, checked it with findmnt --verify, and rebooted. findmnt / now shows rw after boot. New baseline snapshot: 03-fixed-rw.
- **Lesson:** Collect evidence before changing anything. Forcing a disk to read-write is only safe after ruling out disk errors.

**Problem 3: Bugs in my `lab.sh` control script**
- **What happened:** `./lab.sh down` did nothing, and `./lab.sh status` showed a Docker error.
- **Cause:** The `down)` branch had no command. A missing space in `'{{.Internal}}'labnet` made bash join two words into one, so Docker received no network name.
- **Fix:** Added `docker stop juice` to `down)` and the missing space. `bash -x ./lab.sh status` shows each command before it runs, which makes this kind of bug easy to see.
- **Lesson:** Test every branch of a script, not just the first one.

## 7. Operating rules

**Daily routine**
1. Start the Kali VM in UTM.
2. `./lab.sh up` when I need the target, and `./lab.sh status` to confirm `labnet internal: true`.
3. Work.
4. `./lab.sh down`, then `sudo poweroff`.
5. Shut down the VM before bed.

**Snapshot policy**
- Always keep `03-fixed-rw` as the clean baseline.
- Before risky work or a new chapter, take a snapshot (for example `03-before-ch7`).
- Keep the baseline plus the two most recent snapshots, and delete older ones to save disk space.
- Snapshots are for undo, not backup. Notes and scripts go to GitHub.

**Lab rules**
- Only attack machines in this lab or platforms that explicitly allow it (TryHackMe, PortSwigger Web Security Academy).
- Never publish target ports with `-p`.
- Never switch UTM to bridged networking.
- Re-run tests T1–T4 after any network change.

## 8. Next steps

- **Chapters 7–8:** Linux skills practised inside this VM.
- **Chapters 9–12:** capture and analyse traffic, and scan the lab with Nmap. Lab only.
- **Chapters 19–23:** attack and fix vulnerabilities in Juice Shop.
- **Stage 5:** add more vulnerable targets to `labnet` and update this file and the tests.

Script: [`lab.sh`](lab.sh) starts, stops and checks the lab.
