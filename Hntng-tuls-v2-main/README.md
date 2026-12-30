# 🎯 Bug Bounty Toolkit (`hun8g-tul`)

[![Kali Linux](https://img.shields.io/badge/Kali-Linux-557C94?style=for-the-badge&logo=kalilinux&logoColor=white)](https://www.kali.org/)
[![Debian](https://img.shields.io/badge/Debian-Supported-A81D33?style=for-the-badge&logo=debian&logoColor=white)](https://www.debian.org/)
[![Bash](https://img.shields.io/badge/Bash-5.x-4EAA25?style=for-the-badge&logo=gnubash&logoColor=white)](https://www.gnu.org/software/bash/)
[![Rust](https://img.shields.io/badge/Rust-Cargo-000000?style=for-the-badge&logo=rust&logoColor=white)](https://www.rust-lang.org/)
[![Go](https://img.shields.io/badge/Go-1.21+-00ADD8?style=for-the-badge&logo=go&logoColor=white)](https://go.dev/)
[![Python](https://img.shields.io/badge/Python-3.11+-3776AB?style=for-the-badge&logo=python&logoColor=white)](https://www.python.org/)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg?style=for-the-badge)](https://opensource.org/licenses/MIT)

> **Self-healing automated bug bounty toolkit installer for Kali Linux & Debian.**  
> Installs **95+ recon & offensive security tools** in **Rust → Go → Python → APT → GitHub** priority order, configures wordlists & resolvers (with zero-disk online streaming tips), creates standalone CLI wrappers, and provisions your API keys cleanly across tools.

---

## ⚡ Quick Setup

```bash
# 1. Clone the repository
git clone https://github.com/cybr-ad/Hntng-tuls-v2-main.git
cd Hntng-tuls-v2-main

# 2. (Optional) Add any API keys you have — blank entries are skipped
nano api_keys.txt

# 3. Make scripts executable & run the installer
chmod +x install_tools.sh api_setup.sh
sudo ./install_tools.sh

# 4. Reload your shell environment
source ~/.bashrc   # or: source /etc/profile.d/bugbounty.sh
```

### Common Run Options

| Command | What It Does |
| :--- | :--- |
| `sudo ./install_tools.sh` | Full install (all stages `[0/9]`–`[9/9]`, including API keys) |
| `sudo ./install_tools.sh --skip-wordlists` | Full install, skips cloning multi-GB wordlist repos |
| `sudo ./install_tools.sh --only-rust` | Preflight + Rust/Cargo tools + verification |
| `sudo ./install_tools.sh --only-go` | Preflight + Go toolchain check + Go tools + verification |
| `sudo ./install_tools.sh --only-python` | Preflight + Python tools (`pipx` + `/opt/tools/.venv`) + verification |
| `sudo ./install_tools.sh --only-clones` | Preflight + GitHub clones/wrappers + post-install + verification |
| `sudo ./api_setup.sh` | Configure API keys **standalone** anytime (auto-uses `./api_keys.txt`) |
| `sudo ./api_setup.sh /path/to/keys.txt` | Configure API keys standalone from a custom file |

> [!TIP]
> Everything is **idempotent** — you can safely re-run `install_tools.sh` or `api_setup.sh` anytime. Already-installed tools are skipped automatically.

### Prerequisites
- **OS:** Kali Linux (2023.x+ recommended), Debian 12+, or Ubuntu LTS
- **Privileges:** `sudo` / root (for `install_tools.sh`; `api_setup.sh` also works non-root for user-level configs)
- **Disk Space:** 10 GB+ free recommended (or much less with `--skip-wordlists`)
- **Network:** Active internet connection

---

## 📑 Table of Contents

- [Installation Stages](#-installation-stages)
- [Key Features](#-key-features)
- [API Key Setup (`api_setup.sh`)](#-api-key-setup)
- [Complete Tool List](#-complete-tool-list)
  - [1. Subdomain & DNS Recon](#1--subdomain--dns-recon)
  - [2. Web Crawling, Spidering & JS Analysis](#2--web-crawling-spidering--js-analysis)
  - [3. Web Fuzzing & Content Discovery](#3--web-fuzzing--content-discovery)
  - [4. Vulnerability Scanning & Parameter Fuzzing](#4--vulnerability-scanning--parameter-fuzzing)
  - [5. CMS & Framework Auditing](#5--cms--framework-auditing)
  - [6. Cloud, CORS & Secrets Extraction](#6--cloud-cors--secrets-extraction)
  - [7. Network & Port Scanning](#7--network--port-scanning)
  - [8. Wordlists & Payloads](#8--wordlists--payloads)
- [Using Wordlists Online (Zero/Low Disk)](#-using-wordlists-online-zerolow-disk)
- [Where Everything Is Installed](#-where-everything-is-installed)
- [Troubleshooting](#-troubleshooting)
- [Legal Disclaimer](#%EF%B8%8F-legal-disclaimer)
- [License](#-license)

---

## 🔄 Installation Stages

```
[0/9] Preflight & auto-repair     APT locks, dpkg audit, disk space, DNS repair, git tuning
[1/9] Base dependencies           Compilers, Rust/Cargo, Go, Python/pipx, Ruby, Node, headers
[2/9] Go toolchain check          Ensures Go ≥ 1.21 (auto-upgrades from go.dev, amd64/arm64)
[3/9] Rust / Cargo tools          findomain, rustscan, feroxbuster, x8, jwt-hack, monocle
[4/9] Go tools                    ProjectDiscovery suite, ffuf, gobuster, gitleaks, trufflehog, kr, ...
[5/9] Python tools                pipx + dedicated venv (/opt/tools/.venv) — PEP 668 safe
[6/9] APT security tools          nmap, sqlmap, massdns, amass, nikto, wpscan, theharvester, ...
[7/9] GitHub clones & wrappers    Repos in /opt/tools + CLI wrappers in /usr/local/bin
[8/9] API key distribution        Runs api_setup.sh using api_keys.txt (skipped on --only-*)
[9/9] Post-install fixes          Safe venv reqs, Gf-Patterns, nuclei templates, resolvers, man page
```

---

## ✨ Key Features

- **Self-Healing Preflight:** Clears stale APT locks, fixes interrupted `dpkg`, cleans APT cache on low disk, and resets DNS (`1.1.1.1`, `8.8.8.8`, `9.9.9.9`) if `github.com` fails to resolve.
- **Reliable Go Installs:** Automatically uses official GitHub release binaries (with source-build fallback) for `trufflehog` and `kr` (`kiterunner`), and uses the canonical lowercase `github.com/brosck/mantra@latest` module path.
- **PEP 668 & Python 3.14 Safe:** Installs Python CLIs via `pipx` and cloned repo dependencies in `/opt/tools/.venv`. Automatically skips obsolete Python 2/stdlib backports (`wsgiref`, `enum34`, etc.), prevents legacy pins from downgrading existing packages, and retries unpinned if a pinned build fails.
- **Global CLI Wrappers:** Creates ready-to-run commands in `/usr/local/bin` for `corsy`, `paramspider`, `ssrfmap`, `sstimap`, `secretfinder`, `cloud_enum`, and `jwt_tool`.
- **Dual-Mode API Setup:** `api_setup.sh` runs automatically during `sudo ./install_tools.sh` **and** works cleanly standalone (`sudo ./api_setup.sh`).
- **Live Logging:** Color-coded progress (`✓`, `⚠`, `✗`, `🔧`) saved to `/var/log/tool_install.log`.

---

## 🔑 API Key Setup

1. Edit [`api_keys.txt`](api_keys.txt) and fill in only the keys you have (leave others blank; no quotes or spaces around `=`).
2. Either run `sudo ./install_tools.sh` (automatically runs Stage `[8/9]`) **or** run [`api_setup.sh`](api_setup.sh) directly:
   ```bash
   sudo ./api_setup.sh
   # or with a custom key file:
   sudo ./api_setup.sh /path/to/my_api_keys.txt
   ```

| Tool | Config / Env Written | Supported Keys |
| :--- | :--- | :--- |
| **Subfinder** | `~/.config/subfinder/provider-config.yaml` | Shodan, Censys, VirusTotal, SecurityTrails, Chaos, BinaryEdge, GitHub, FullHunt, IntelX, WhoisXML, Fofa, CertSpotter, DNSDB, BuiltWith, ZoomEye, Quake, ThreatBook, C99, BeVigil, PassiveTotal, Facebook, BufferOver, Chinaz, Robtex, DNSRepo, RedHuntLabs |
| **Amass** | `~/.config/amass/config.ini` | Shodan, Censys, VirusTotal, SecurityTrails, Chaos, BinaryEdge, GitHub, FullHunt, IntelX, WhoisXML, Fofa, CertSpotter, DNSDB, ZoomEye, Quake, ThreatBook, PassiveTotal, BufferOver |
| **theHarvester** | `~/.theHarvester/api-keys.yaml` *(+ `/etc/theHarvester/` as root)* | Shodan, Censys, VirusTotal, SecurityTrails, BinaryEdge, GitHub, Hunter.io, IntelX, WhoisXML, FullHunt, HIBP, Tomba, CertSpotter, BuiltWith, RouteViews, BeVigil, PassiveTotal |
| **Shodan CLI** | `~/.shodan/api_key` + `shodan init` | Shodan |
| **Chaos** | `CHAOS_KEY` *(+ `/etc/profile.d/chaos.sh` as root)* | Chaos |
| **Nuclei / PDCP** | `PDCP_API_KEY` + `~/.pdcp/credentials.yaml` | PDCP (falls back to `CHAOS_API_KEY`) |
| **GitHub Search** | `GITHUB_TOKEN` *(+ `/etc/profile.d/github.sh` as root)* | GitHub |
| **Metabigor** | `~/.config/metabigor/config.yaml` | Shodan, Censys |
| **Uncover** | `~/.config/uncover/provider-config.yaml` | Shodan, Censys, Fofa, ZoomEye, Quake |
| **AlienVault OTX** | `OTX_API_KEY` *(+ `/etc/profile.d/alienvault.sh` as root)* | AlienVault OTX |

> [!NOTE]
> At the end of `api_setup.sh`, live timeout-protected checks (`timeout -k 3`) run sequentially for **subfinder**, **chaos**, and **shodan** (showing progress for each check, max 45s total).

---

## 🛠️ Complete Tool List

### 1. 🔍 Subdomain & DNS Recon

| Tool | Source | Purpose | Command |
| :--- | :--- | :--- | :--- |
| **[Subfinder](https://github.com/projectdiscovery/subfinder)** | Go | Fast passive subdomain enumeration | `subfinder` |
| **[Amass](https://github.com/owasp-amass/amass)** | APT | Attack surface mapping & asset discovery | `amass` |
| **[PureDNS](https://github.com/d3mondev/puredns)** | Go | Fast DNS resolver & bruteforcer (MassDNS) | `puredns` |
| **[MassDNS](https://github.com/blechschmidt/massdns)** | APT | High-performance DNS stub resolver | `massdns` |
| **[DNSX](https://github.com/projectdiscovery/dnsx)** | Go | Multi-purpose DNS toolkit with wildcard filtering | `dnsx` |
| **[ShuffleDNS](https://github.com/projectdiscovery/shuffledns)** | Go | Go MassDNS wrapper for subdomain bruteforcing | `shuffledns` |
| **[AlterX](https://github.com/projectdiscovery/alterx)** | Go | Subdomain permutation generator | `alterx` |
| **[Findomain](https://github.com/Findomain/Findomain)** | Rust / APT | Fast passive subdomain & CT monitor | `findomain` |
| **[AltDNS](https://github.com/infosec-au/altdns)** | pipx | Subdomain alteration & mutation discovery | `altdns` |
| **[ASNmap](https://github.com/projectdiscovery/asnmap)** | Go | Maps domains/orgs to ASN & CIDR ranges | `asnmap` |
| **[Monocle](https://bgpkit.com/tools/monocle/)** | Rust | Fast ASN, IP, BGP prefix & RPKI CLI | `monocle` |
| **[MapCIDR](https://github.com/projectdiscovery/mapcidr)** | Go | CIDR manipulation & expansion utility | `mapcidr` |
| **[TLSX](https://github.com/projectdiscovery/tlsx)** | Go | Fast TLS/SSL certificate & SAN enumeration | `tlsx` |
| **[CDNCheck](https://github.com/projectdiscovery/cdncheck)** | Go | Detects CDN/WAF IPs before port scanning | `cdncheck` |
| **[Uncover](https://github.com/projectdiscovery/uncover)** | Go | Searches Shodan, Censys, Fofa, ZoomEye & Quake | `uncover` |
| **[BBOT](https://github.com/blacklanternsecurity/bbot)** | pipx | Recursive OSINT & recon automation framework | `bbot` |
| **[Assetfinder](https://github.com/tomnomnom/assetfinder)** | Go | Finds related domains & subdomains | `assetfinder` |
| **[Sublist3r](https://github.com/aboul3la/Sublist3r)** | APT | Search-engine subdomain scraper | `sublist3r` |
| **[Subzy](https://github.com/LukaSikic/subzy)** | Go | Subdomain takeover scanner | `subzy` |
| **[Chaos Client](https://github.com/projectdiscovery/chaos-client)** | Go | ProjectDiscovery Chaos DNS client | `chaos` |
| **[DNSRecon](https://github.com/darkoperator/dnsrecon)** | APT | DNS enumeration & zone transfer checks | `dnsrecon` |
| **[Fierce](https://github.com/mschwager/fierce)** | APT | Non-contiguous IP space DNS recon | `fierce` |
| **[sub.sh](https://github.com/cihanmehmet/sub.sh)** | Git | Subdomain & takeover helper script | `/opt/tools/sub.sh` |

### 2. 🕷️ Web Crawling, Spidering & JS Analysis

| Tool | Source | Purpose | Command |
| :--- | :--- | :--- | :--- |
| **[Katana](https://github.com/projectdiscovery/katana)** | Go | Next-gen web crawling framework | `katana` |
| **[GoSpider](https://github.com/jaeles-project/gospider)** | Go | Fast Go web spider with JS parsing | `gospider` |
| **[Hakrawler](https://github.com/hakluke/hakrawler)** | Go | Fast endpoint, asset & JS crawler | `hakrawler` |
| **[hakcheckurl](https://github.com/hakluke/hakcheckurl)** | Go | Fast HTTP status checker for URL lists | `hakcheckurl` |
| **[Waybackurls](https://github.com/tomnomnom/waybackurls)** | Go | Fetch URLs from Wayback Machine | `waybackurls` |
| **[GAU](https://github.com/lc/gau)** | Go | Fetch URLs from Wayback, OTX, Common Crawl, URLScan | `gau` |
| **[Waymore](https://github.com/xnl-h4ck3r/waymore)** | pipx | Extended archive URL finder & downloader | `waymore` |
| **[getJS](https://github.com/003random/getJS)** | Go | Extract JS links from target domains | `getJS` |
| **[JSLeak](https://github.com/channyein1337/jsleak)** | pipx | Secrets & endpoints scanner for JS files | `jsleak` |
| **[jsluice](https://github.com/BishopFox/jsluice)** | Go | Static JS URL, endpoint & secret extractor | `jsluice` |
| **[SecretFinder](https://github.com/m4ll0k/SecretFinder)** | Git + Wrapper | Regex-based JS secret/token finder | `secretfinder` |
| **[gowitness](https://github.com/sensepost/gowitness)** | Go | Web screenshot utility & HTML reporter | `gowitness` |
| **[broken-link-checker](https://github.com/stevenvachon/broken-link-checker)** | Git | Broken link & takeover point finder | `/opt/tools/broken-link-checker` |

### 3. ⚡ Web Fuzzing & Content Discovery

| Tool | Source | Purpose | Command |
| :--- | :--- | :--- | :--- |
| **[ffuf](https://github.com/ffuf/ffuf)** | Go | High-speed web fuzzer (dirs, vhosts, params) | `ffuf` |
| **[Gobuster](https://github.com/OJ/gobuster)** | Go | Multi-threaded dir, DNS, vhost & S3 bruter | `gobuster` |
| **[Feroxbuster](https://github.com/epi052/feroxbuster)** | Rust / APT | Fast recursive content discovery | `feroxbuster` |
| **[Dirsearch](https://github.com/maurosoria/dirsearch)** | pipx | Web path/directory brute-forcer | `dirsearch` |
| **[Wfuzz](https://github.com/xmendez/wfuzz)** | APT | Versatile HTTP parameter/content fuzzer | `wfuzz` |
| **[DIRB](https://dirb.sourceforge.net/)** | APT | Classic dictionary web content scanner | `dirb` |
| **[httpx](https://github.com/projectdiscovery/httpx)** | Go | Fast HTTP toolkit & tech prober | `httpx` |
| **[WhatWeb](https://github.com/urbanadventurer/WhatWeb)** | APT | Web technology & CMS fingerprinter | `whatweb` |
| **[httprobe](https://github.com/tomnomnom/httprobe)** | Go | Probes domains for working HTTP/HTTPS | `httprobe` |

### 4. 🎯 Vulnerability Scanning & Parameter Fuzzing

| Tool | Source | Purpose | Command |
| :--- | :--- | :--- | :--- |
| **[Nuclei](https://github.com/projectdiscovery/nuclei)** | Go | Template-driven vulnerability scanner | `nuclei` |
| **[Nuclei Templates](https://github.com/projectdiscovery/nuclei-templates)** | Git | Official community Nuclei templates | `/opt/tools/nuclei-templates` |
| **[SQLmap](https://github.com/sqlmapproject/sqlmap)** | APT | Automated SQL injection testing | `sqlmap` |
| **[Dalfox](https://github.com/hahwul/dalfox)** | Go | Fast parameter analysis & XSS scanner | `dalfox` |
| **[XSStrike](https://github.com/s0md3v/XSStrike)** | pipx | Intelligent XSS payload & scanner suite | `xsstrike` |
| **[Gxss](https://github.com/KathanP19/Gxss)** | Go | Reflected parameter finder for XSS | `Gxss` |
| **[kxss](https://github.com/Emoe/kxss)** | Go | Checks unescaped characters in params | `kxss` |
| **[Arjun](https://github.com/s0md3v/Arjun)** | pipx | HTTP parameter discovery suite | `arjun` |
| **[x8](https://github.com/Sh1Yo/x8)** | Rust / APT | Fast hidden HTTP parameter discovery | `x8` |
| **[ParamSpider](https://github.com/devanshbatham/ParamSpider)** | Git + Wrapper | Archive parameter miner | `paramspider` |
| **[Commix](https://github.com/commixproject/commix)** | pipx | Automated command injection tester | `commix` |
| **[SSRFmap](https://github.com/swisskyrepo/SSRFmap)** | Git + Wrapper | Automated SSRF fuzzer & exploit tool | `ssrfmap` |
| **[SSTImap](https://github.com/vladko312/SSTImap)** | Git + Wrapper | Maintained Python 3 SSTI scanner | `sstimap` |
| **[Kiterunner](https://github.com/assetnote/kiterunner)** | Go (release / source) | Contextual API route brute-forcer | `kr` |
| **[Gitleaks](https://github.com/gitleaks/gitleaks)** | Go | Fast secret scanner for repos & files | `gitleaks` |
| **[TruffleHog](https://github.com/trufflesecurity/trufflehog)** | Go (release / source) | Deep secret scanner with verification | `trufflehog` |
| **[Mantra](https://github.com/brosck/mantra)** | Go | API key & secret hunter in JS URLs | `mantra` |
| **[CRLFuzz](https://github.com/dwisiswant0/crlfuzz)** | Go | Fast CRLF injection scanner | `crlfuzz` |
| **[JWT-HACK](https://github.com/hahwul/jwt-hack)** | Rust | Fast JWT decode, crack & attack CLI | `jwt-hack` |
| **[JWT Tool](https://github.com/ticarpi/jwt_tool)** | Git + Wrapper | JWT validation, forging & cracking | `jwt_tool` |
| **[uro](https://github.com/s0md3v/uro)** | pipx | Deduplicates noisy URL lists | `uro` |
| **[xnLinkFinder](https://github.com/xnl-h4ck3r/xnLinkFinder)** | pipx | Extracts endpoints & params from JS/HTML | `xnLinkFinder` |
| **[Nikto](https://github.com/sullo/nikto)** | APT | Web server misconfiguration scanner | `nikto` |
| **[gf](https://github.com/tomnomnom/gf)** | Go | Pattern-matching wrapper for recon output | `gf` |
| **[Gf-Patterns](https://github.com/1ndianl33t/Gf-Patterns)** | Git (`~/.gf/`) | Community `gf` JSON patterns (`xss`, `sqli`, etc.) | `gf <pattern>` |
| **[anew](https://github.com/tomnomnom/anew)** | Go | Appends unique lines for pipelines | `anew` |
| **[qsreplace](https://github.com/tomnomnom/qsreplace)** | Go | Replaces query string parameter values | `qsreplace` |
| **[Notify](https://github.com/projectdiscovery/notify)** | Go | Streams results to Slack, Discord, Telegram | `notify` |
| **[WafW00f](https://github.com/EnableSecurity/wafw00f)** | pipx | WAF fingerprinting & detection | `wafw00f` |
| **[Interactsh Client](https://github.com/projectdiscovery/interactsh)** | Go | Out-of-band (OAST) interaction client | `interactsh-client` |

### 5. 🧩 CMS & Framework Auditing

| Tool | Source | Purpose | Command |
| :--- | :--- | :--- | :--- |
| **[WPScan](https://github.com/wpscanteam/wpscan)** | APT | WordPress vulnerability scanner | `wpscan` |
| **[CMSeeK](https://github.com/Tuhinshubhra/CMSeeK)** | Git | CMS detection & auditing (170+ CMS) | `/opt/tools/CMSeeK/cmseek.py` |
| **[Droopescan](https://github.com/droope/droopescan)** | pipx | Drupal, SilverStripe, WP, Joomla scanner | `droopescan` |
| **[JoomScan](https://github.com/rezasp/joomscan)** | Git | OWASP Joomla security scanner | `/opt/tools/joomscan/joomscan.pl` |
| **[aem-hacker](https://github.com/0ang3el/aem-hacker)** | Git | Adobe Experience Manager audit toolkit | `/opt/tools/aem-hacker` |

### 6. ☁️ Cloud, CORS & Secrets Extraction

| Tool | Source | Purpose | Command |
| :--- | :--- | :--- | :--- |
| **[cloud_enum](https://github.com/initstring/cloud_enum)** | Git + Wrapper | Multi-cloud enumerator (AWS, Azure, GCP) | `cloud_enum` |
| **[Corsy](https://github.com/s0md3v/Corsy)** | Git + Wrapper | CORS misconfiguration scanner | `corsy` |
| **[CORScanner](https://github.com/chenjj/CORScanner)** | Git | Multi-origin CORS auditing engine | `/opt/tools/CORScanner` |
| **[s3-buckets-finder](https://github.com/gwen001/s3-buckets-finder)** | Git | Public/misconfigured S3 bucket finder | `/opt/tools/s3-buckets-finder` |
| **[CloudUnflare](https://github.com/greycatz/CloudUnflare)** | Git | Cloudflare origin IP discovery | `/opt/tools/CloudUnflare` |
| **[DumpsterDiver](https://github.com/securing/DumpsterDiver)** | Git | Entropy-based hardcoded secret finder | `/opt/tools/dumpsterdiver` |
| **[Git-Dumper](https://github.com/arthaud/git-dumper)** | pipx | Dumps exposed `.git` repositories | `git-dumper` |
| **[AWS CLI](https://aws.amazon.com/cli/)** | APT | Official AWS CLI | `aws` |
| **[Shodan CLI](https://github.com/achillean/shodan-python)** | pipx | Official Shodan CLI | `shodan` |
| **[theHarvester](https://github.com/laramies/theHarvester)** | APT | OSINT emails, subdomains & hosts | `theHarvester` |
| **[Metabigor](https://github.com/j3ssie/metabigor)** | Go | Keyless OSINT (IP/ASN/CIDR/org) | `metabigor` |

### 7. 🌐 Network & Port Scanning

| Tool | Source | Purpose | Command |
| :--- | :--- | :--- | :--- |
| **[RustScan](https://github.com/bee-san/RustScan)** | Rust / APT | Fast TCP port scanner with Nmap handoff | `rustscan` |
| **[Nmap](https://nmap.org/)** | APT | Network exploration & port scanner | `nmap` |
| **[Naabu](https://github.com/projectdiscovery/naabu)** | Go | Fast Go port scanner | `naabu` |
| **[Impacket](https://github.com/fortra/impacket)** | APT | Python network protocol audit suite | `impacket-*` |
| **[Whois](https://packages.debian.org/sid/whois)** | APT | Domain registration & WHOIS client | `whois` |
| **[Dnsutils](https://packages.debian.org/sid/dnsutils)** | APT | Core DNS tools (`dig`, `host`, `nslookup`) | `dig`, `host` |

### 8. 📚 Wordlists & Payloads

Skipped if you pass `--skip-wordlists`:

| Repository | Path |
| :--- | :--- |
| **[SecLists](https://github.com/danielmiessler/SecLists)** | `/opt/tools/SecLists` *(linked to `/usr/share/wordlists/seclists`, `/usr/share/seclists`, `/opt/SecLists`)* |
| **[PayloadsAllTheThings](https://github.com/swisskyrepo/PayloadsAllTheThings)** | `/opt/tools/PayloadsAllTheThings` |
| **[IntruderPayloads](https://github.com/1N3/IntruderPayloads)** | `/opt/tools/IntruderPayloads` |
| **[FuzzDB](https://github.com/fuzzdb-project/fuzzdb)** | `/opt/tools/fuzzdb` |
| **[Commonspeak2](https://github.com/assetnote/commonspeak2-wordlists)** | `/opt/tools/commonspeak2-wordlists` |
| **MassDNS Resolvers** | `/etc/massdns/resolvers.txt` *(linked to `~/.config/puredns/resolvers.txt`)* |

---

## 🌐 Using Wordlists Online (Zero/Low Disk)

If you ran `--skip-wordlists`, stream wordlists directly or auto-delete temp files:

```bash
# Direct stdin streaming (no disk file)
curl -sL "https://raw.githubusercontent.com/six2dez/OneListForAll/main/onelistforallmicro.txt" | ffuf -u https://target.com/FUZZ -w -
curl -sL "https://raw.githubusercontent.com/danielmiessler/SecLists/master/Discovery/DNS/subdomains-top1million-20000.txt" | dnsx -d target.com -w -

# Temp-file pattern (auto-deletes after scan)
curl -sL "https://raw.githubusercontent.com/six2dez/OneListForAll/main/onelistforallshort.txt" -o /tmp/wl.txt && feroxbuster -u https://target.com -w /tmp/wl.txt && rm -f /tmp/wl.txt
```

> [!TIP]
> After installation, run `<tool> -h` on wordlist tools (`ffuf`, `gobuster`, `dnsx`, `wfuzz`, `feroxbuster`, `dirsearch`, `dirb`, `puredns`, `shuffledns`, `altdns`, `arjun`, `x8`, `kr`, `findomain`, `amass`) or run `man wordlist-tips` anytime for copy-paste examples.

---

## 🗂️ Where Everything Is Installed

```
/root/go/bin/                  Go binaries (symlinked → /usr/local/bin)
/root/.cargo/bin/              Cargo binaries (symlinked → /usr/local/bin)
/root/.local/bin/              pipx binaries (symlinked → /usr/local/bin)
/opt/tools/                    Cloned GitHub repos & wordlists
/opt/tools/.venv/              Dedicated Python venv for cloned tools
/usr/local/bin/                Wrappers: corsy, paramspider, ssrfmap, sstimap,
                               secretfinder, cloud_enum, jwt_tool
/etc/massdns/resolvers.txt     DNS resolvers (linked → ~/.config/puredns/resolvers.txt)
/etc/profile.d/bugbounty.sh    Global PATH & MASSDNS_RESOLVERS
/var/log/tool_install.log      Full install log
```

---

## 🔧 Troubleshooting

- **`command not found`:** Reload your shell (`source ~/.bashrc` or open a new terminal).
- **Inspect failures:**
  ```bash
  tail -n 100 /var/log/tool_install.log
  grep -E "✗|⚠" /var/log/tool_install.log
  ```
- **Re-run a single stage:** Use `--only-rust`, `--only-go`, `--only-python`, or `--only-clones`.
- **Re-apply API keys only:** Edit `api_keys.txt` and run `sudo ./api_setup.sh`.

---

## ⚖️ Legal Disclaimer

> For **authorized security testing, bug bounty programs, and educational research only**. Testing targets without explicit permission is illegal. You are responsible for complying with all applicable laws.

## 📄 License

Distributed under the [MIT License](LICENSE). Individual tools and wordlists retain their respective licenses.
