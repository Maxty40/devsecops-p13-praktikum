#!/usr/bin/env bash
# =============================================================
# Konfigurasi Kibana SIEM via API (idempotent):
#  - data view security-logs-*
#  - securitySolution:defaultIndex + security-logs-*
#  - index alert detection engine
#  (detection rules dibuat sendiri, lihat TODO di bawah)
# Pakai: set -a; . ./.env; set +a; ./scripts/kibana-setup.sh
# =============================================================
set -euo pipefail
KB=${KIBANA_URL:-http://localhost:5601}
AUTH="elastic:${ELASTIC_PASSWORD:?set ELASTIC_PASSWORD}"
k() { # cetak 200 karakter pertama respons
  local out; out=$(curl -s -u "$AUTH" -H 'kbn-xsrf: true' -H 'Content-Type: application/json' "$@")
  echo "${out:0:200}"
}

echo "== data view"
k -X POST "$KB/api/data_views/data_view" -d '{
  "data_view": {"id": "security-logs", "title": "security-logs-*", "name": "Security Logs", "timeFieldName": "@timestamp"},
  "override": true}'

echo "== default index Security app"
k -X POST "$KB/api/kibana/settings" -d '{"changes": {"securitySolution:defaultIndex":
  ["security-logs-*", "apm-*-transaction*", "auditbeat-*", "endgame-*", "filebeat-*", "logs-*", "packetbeat-*", "traces-apm*", "winlogbeat-*", "-*elastic-cloud-logs-*"]}}'

echo "== detection engine index"
k -X POST "$KB/api/detection_engine/index"

# -------------------------------------------------------------
# TODO: Detection rules (minimal 1) — buat di Kibana
#   Security -> Rules -> Detection rules (SIEM) -> Create new rule
#   atau via API: POST $KB/api/detection_engine/rules
#   Index: security-logs-*. Tag keamanan dari Logstash bisa dipakai
#   di query, mis. tags:ssh_brute_force_candidate (lihat README).
# -------------------------------------------------------------
echo "== selesai"
