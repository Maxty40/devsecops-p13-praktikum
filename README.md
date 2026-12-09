# Starter Kit Security Monitoring — Pertemuan 13

Starter kit praktikum Security Monitoring & Observability (ELK Stack, Prometheus, Grafana) yang sudah diperbaiki.
Starter kit asli tidak bisa jalan apa adanya di Docker Compose/WSL2 (lihat bagian *Perbaikan dari starter*).
Di versi ini seluruh stack sudah jalan: log dan metrik masuk, target Prometheus UP, dan notifikasi Alertmanager terkirim.

**Bagian yang menjadi tugas sengaja dikosongkan.** Lihat [Tugas untuk kelompok](#tugas-untuk-kelompok) dan checklist lengkap di [`TODO.txt`](TODO.txt).

## Arsitektur

```
                         ┌──────────── attacker (profile "attack") ───────────┐
                         │ traffic normal, scan, 401 spike, 5xx, brute force  │
                         ▼                                                    ▼
   Nginx (reverse proxy, rate limit) ──► demo-app (Python)               ssh-server (sshd)
        │ access/error log                 │ /metrics                         │ auth.log
        ▼                                  │                                  ▼
   Filebeat ──► Logstash (grok, GeoIP, UA, tagging) ──► Elasticsearch ──► Kibana SIEM
                                           │                 │            (rules: TODO)
   node-exporter, nginx-exporter,          ▼                 ▼
   blackbox-exporter, demo-app ──► Prometheus ──► Alertmanager ──► webhook demo-app
                                           │
                                           └──► Grafana (dashboard + unified alert: TODO)
```

| Service | Port host | Keterangan |
|---|---|---|
| Elasticsearch | 127.0.0.1:9200 | single node, security aktif |
| Kibana | 127.0.0.1:5601 | login `elastic` / `$ELASTIC_PASSWORD` |
| Prometheus | 127.0.0.1:9090 | 7 job scrape, 11 alert rules |
| Alertmanager | 127.0.0.1:9093 | receiver webhook demo-app |
| Grafana | 127.0.0.1:3000 | login `admin` / `$GRAFANA_PASSWORD` |
| Nginx | 8080 | aplikasi target |
| sshd | 127.0.0.1:2222 | target brute force (lab) |

## Menjalankan

```bash
cp .env.example .env          # lalu ganti semua CHANGE_ME
sudo sysctl -w vm.max_map_count=262144
docker compose up -d --build  # ES -> setup -> Kibana/Logstash -> Filebeat, dst.
docker compose ps             # tunggu semua (healthy)

# simulasi traffic + serangan (default 180 detik)
docker compose --profile attack run --rm attacker all 180
#   mode lain: normal | scan | unauth | errors | weblogin | ssh | burst

# Kibana SIEM: data view + konfigurasi Security app (detection rule: TODO)
set -a; . ./.env; set +a; ./scripts/kibana-setup.sh
```

Kebutuhan memori dihemat untuk mesin 8 GB / WSL2 ±5 GB: heap ES 512 MB, Logstash 256 MB,
Kibana `--max-old-space-size=800`, plus `mem_limit` per container.

## Isi

| Path | Isi |
|---|---|
| `docker-compose.yml` | 14 service + `setup` one-shot + `attacker` (profile) |
| `setup/setup.sh` | password `kibana_system`, user least-privilege `logstash_internal` & `grafana_reader`, index template `security-logs` |
| `logstash/pipeline/security.conf` | parsing nginx access/error + sshd, GeoIP, user-agent, tag keamanan |
| `filebeat/filebeat.yml` | input nginx access, nginx error, sshd auth.log |
| `prometheus/prometheus.yml` | job: prometheus, node-exporter, nginx, app-custom, alertmanager, blackbox-http, blackbox-exporter |
| `prometheus/rules/security_rules.yml` | SSHBruteForceDetected, WebLoginBruteForce, UnauthorizedAPISpike, HighHTTP5xxErrorRate, HighEndpointLatencyP95, EndpointProbeFailed, ContainerCrashLoop, ServiceDown, DiskSpaceCritical, HighCPUUsage, HighMemoryUsage |
| `grafana/dashboards/security.json` | 5 panel pendukung (Prometheus & Elasticsearch) + baris TODO untuk 6 panel wajib |
| `grafana/provisioning/alerting/alerting.yml` | TODO: contact point, notification policy, alert rule |
| `app/` | demo-app: `http_requests_total`, `http_req_duration_seconds`, `auth_failed_total`, penerima webhook (`/alerts`) |
| `ssh-server/`, `attacker/` | target SSH & generator serangan simulasi |
| `scripts/kibana-setup.sh` | data view `security-logs-*`, default index Security app, index alert (detection rule: TODO) |
| `.github/workflows/deploy-monitoring.yml` | CI: promtool/amtool, deploy, simulasi, verifikasi target/index/dashboard/alert |

## Tugas untuk kelompok

Stack sudah jalan; yang dikerjakan tiap kelompok:

1. **Dashboard Grafana: 6 panel wajib** di `grafana/dashboards/security.json` (atau buat di UI lalu export):
   HTTP 5xx Error Rate, Failed Logins / min (Stat + Alert), Active Connections (Gauge),
   CPU Usage per Node, Disk Usage % (Bar gauge), Endpoint Latency P95.
   Metrik yang tersedia: `http_requests_total`, `http_req_duration_seconds_bucket`, `auth_failed_total`,
   `nginx_connections_active`, `node_cpu_seconds_total`, `node_filesystem_*`.
2. **Grafana alerting**: minimal 1 contact point + alert rule (`grafana/provisioning/alerting/alerting.yml` atau UI).
   Webhook penerima tersedia di `http://demo-app:8000/webhook/grafana`.
3. **Kibana SIEM: minimal 1 detection rule** (Security → Rules → Create new rule), index `security-logs-*`.
4. **Bukti dan analisis**: jalankan simulasi serangan, ambil screenshot sendiri
   (index ES ≥ 100 dokumen, SIEM overview + rule, target Prometheus UP, dashboard Grafana, alert firing + notifikasi),
   lalu analisis minimal 1 security event di laporan.
5. **(Bonus) CI/CD**: fork repo ini, jalankan workflow GitHub Actions, dan aktifkan cek detection rule
   di langkah *Configure Kibana SIEM* setelah rule dibuat lewat API.

Notifikasi webhook yang diterima demo-app bisa dilihat dengan
`docker compose exec demo-app wget -qO- 127.0.0.1:8000/alerts`.

## Tag keamanan dari pipeline Logstash

`ssh_brute_force_candidate`, `ssh_invalid_user`, `ssh_successful_login`, `ssh_penalty_drop`,
`web_login_failed`, `http_unauthorized`, `http_5xx_error`, `http_4xx_error`, `rate_limited`,
`scanner_detected`, `suspicious_path`.

KQL contoh di Kibana Discover:

```
ssh_message: "Failed password" and src_ip: *
response >= 500
tags: scanner_detected and geoip.country_name: *
```

## Perbaikan dari starter

| Masalah di starter | Perbaikan |
|---|---|
| node-exporter `rslave` gagal di WSL2 → `compose up` batal | mount `/:/host:ro` tanpa `rslave` |
| Kibana memakai superuser `elastic` → FATAL | user `kibana_system`, password di-set container `setup`; encryption key untuk Alerting/SIEM |
| Grafana legacy + unified alerting aktif bersamaan → crash loop | hanya unified alerting |
| Logstash ECS v8: field grok berbeda, perbandingan `response` null → crash | `pipeline.ecs_compatibility=disabled`, field `agent`/`host` Beats dibuang sebelum grok |
| Filebeat mengambil log semua container (feedback loop) | hanya nginx + sshd |
| Tidak ada sumber log SSH | container `ssh-server` + volume `auth.log` |
| `limit_req` tidak pernah berlaku (lokasi memakai `return`) | request di-proxy ke demo-app, status 429 |
| Metrik `node_failed_login_total`, `nginx_http_requests_total{status}`, `http_req_duration_bucket`, `auth_failed_total`, `kube_pod_*` tidak ada | demo-app mengekspos metrik HTTP/auth; rule & panel memakai metrik yang ada |
| Receiver Alertmanager `localhost:5001` (dirinya sendiri) | webhook `demo-app:8000/webhook/*` |
| Password hardcoded di datasource & workflow, `.env` di repo | `.env.example` + `.gitignore`, password via env, user least-privilege |
| Workflow: deploy & verify beda runner, `promtool` tanpa `--entrypoint` | satu job, `--entrypoint promtool`, cek count > 0 |
| Memori: total stack > RAM WSL 3,7 GB | heap diperkecil + `mem_limit` |
