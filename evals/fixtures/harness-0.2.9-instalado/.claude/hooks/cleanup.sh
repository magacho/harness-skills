#!/usr/bin/env bash
# harness-generated: 0.2.9 sha=446abf23e7ec5c8e
# SessionEnd — limpa o rastreamento da sessão.
sid=$(jq -r '.session_id // "sem-sessao"' <<<"$(cat)")
rm -f /tmp/cc-touched-"$sid"-*.txt /tmp/cc-tries-"$sid" /tmp/cc-scope-"$sid".txt
exit 0
