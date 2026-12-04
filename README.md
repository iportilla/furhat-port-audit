# Furhat SDK port audit

What network ports the Furhat SDK opens on a Mac, and what it connects to on the internet.

- **Measured:** Dec 4, 2026, on macOS (Apple Silicon), Furhat SDK 2.9.3 (`~/.furhat/launcher/SDK/2.9.3`), skill `Creator-limited-march.skill`
- **Method:** Activity Monitor → Inspect Process → *Open Files and Ports*, one snapshot after each step
- **Data:** [`data/listening-ports.csv`](data/listening-ports.csv), [`data/outgoing-connections.csv`](data/outgoing-connections.csv)
- **Re-check yourself:** [`scripts/check-ports.sh`](scripts/check-ports.sh)

## Key findings

1. **8 listening ports.** 6 accept connections from **any network interface** (8080, 8083, 1932, 9000, 3087, 7973), so anyone on the same Wi-Fi can reach them unless the macOS firewall blocks incoming connections to `java`. Only 30001 and 30002 are limited to localhost.
2. **The skill talks to the broker over the network IP**, not localhost (`172.25.224.18:49790 → :1932`).
3. **Outgoing traffic to 4 cloud providers:** MySQL (port 3306) to AWS Ireland, HTTPS to AWS Frankfurt, Google (probably speech recognition), and a Microsoft/Azure address the skill uses for its LLM. The skill keeps an LLM log at `$TMPDIR/furhat/LLM/llmlog_<date>.jsonl`.
4. **Open question:** the SDK connects to local port **9001** over IPv6, but neither java process listens there. Find the owner with `sudo lsof -nP -iTCP:9001 -sTCP:LISTEN`.

## Diagram

```mermaid
flowchart TB
  subgraph NET["Internet: cloud services"]
    AWSIE["AWS Ireland<br/>MySQL :3306"]
    AWSDE["AWS Frankfurt<br/>HTTPS :443"]
    GOOG["Google speech<br/>HTTPS :443"]
    AZ["Microsoft / Azure AI<br/>HTTPS :443"]
  end

  subgraph MAC["Your Mac"]
    BROWSER["Web browser"]
    subgraph SDK["Furhat SDK (java, PID 1693)"]
      P8080(["8080 web interface"]):::open
      P8083(["8083 live link to UI"]):::open
      P1932(["1932 skill broker"]):::open
      P9000(["9000 SDK service"]):::open
      P3087(["3087 SDK service"]):::open
      P30001(["30001 internal"]):::local
      P30002(["30002 internal"]):::local
    end
    subgraph SKILL["Skill: Creator-limited-march (java, PID 1930)"]
      P7973(["7973 skill + AI Creator"]):::open
    end
    FACE["Virtual Furhat (robot face)"]
    P9001(["9001 owner not found"]):::unknown
  end

  LAN["Other laptops and phones<br/>on the same Wi-Fi"]

  BROWSER --> P8080
  BROWSER --> P8083
  BROWSER -->|opens AI Creator| P7973
  P7973 -->|registers| P1932
  P30001 <--> P30002
  SDK -.-> P9001
  SDK -->|MySQL + HTTPS| AWSIE & AWSDE & GOOG
  SKILL -->|LLM requests| AZ
  LAN -.->|can connect| P8080 & P8083 & P1932 & P9000 & P3087 & P7973

  classDef open fill:#ffd8b8,stroke:#c9733a,color:#000
  classDef local fill:#cfeccf,stroke:#4a9a4a,color:#000
  classDef unknown fill:#ffffff,stroke:#4a9a4a,stroke-dasharray:4 3,color:#000
```

Orange = open to the network · Green = this Mac only · Dashed = not confirmed

## What each step added

| Step | New listening ports | New outgoing connections |
|---|---|---|
| 1. Start SDK | 8080, 8083, 1932, 9000, 3087, 30001, 30002 | AWS Ireland (MySQL), AWS Frankfurt, Google |
| 2. Open web interface | none (browser → 8080, 8083) | none |
| 3. Load skill | **7973** (skill, PID 1930) | Microsoft/Azure (LLM) |
| 4. Open AI Creator | none (browser → 7973) | more AWS Frankfurt and Google, second Azure connection, local link to 9001 |

## Listening ports

| Port | Network-reachable | Process | Role |
|---|---|---|---|
| 8080 | yes | SDK (1693) | Web interface |
| 8083 | yes | SDK (1693) | Live connection used by the web interface |
| 1932 | yes | SDK (1693) | Skill broker |
| 9000 | yes | SDK (1693) | SDK service, role not identified |
| 3087 | yes | SDK (1693) | SDK service, role not identified |
| 7973 | yes | Skill (1930) | Skill server and AI Creator interface |
| 30001 | no (localhost) | SDK (1693) | Internal messaging |
| 30002 | no (localhost) | SDK (1693) | Internal messaging |
| 9001 | no (IPv6 localhost) | not identified | Something the SDK connects to |

## Caveats

- Activity Monitor shows service names from `/etc/services`, not numbers. These were converted (e.g. `ctt-broker` = 1932, `http-alt` = 8080). 8080 is confirmed by browser traffic.
- "Likely purpose" for cloud connections is inferred from host names and the libraries the SDK loads, not from inspecting traffic.
- Snapshots, not continuous monitoring: short-lived connections between snapshots would be missed.
- On macOS, `netstat -plnt` (Linux syntax) does not work. Use `sudo lsof -iTCP -sTCP:LISTEN -n -P`.

## Hardening tips for classroom use

- Turn on the macOS firewall (System Settings → Network → Firewall) and block incoming connections for `java` when you don't need a physical robot or other machines to connect.
- Check the skill's LLM log before running it with students, to see what conversation data leaves the machine.

## Shared versions

- Spreadsheet: https://claude.ai/artifact/6RnGMtCnKfbmQPFirQNDKW
- Whiteboard diagram: https://claude.ai/artifact/RH3Kqupth87L4RzRV7iakN
