#!/usr/bin/env bash
# Re-run the isolation + inference checks against the running sandbox.
# Usage: ./verify.sh
set -uo pipefail
if [[ -z "${DOCKER:-}" ]]; then
  if docker info >/dev/null 2>&1; then
    DOCKER=docker
  elif sudo -n docker info >/dev/null 2>&1; then
    DOCKER="sudo -n docker"
  else
    echo "docker needs a password. Run 'sudo -v' first, or join the docker group." >&2
    exit 1
  fi
fi
NAME=inkling-sandbox
API=http://127.0.0.1:1337

echo "=== containers ==="
$DOCKER ps --filter "name=inkling-" --format '{{.Names}}  {{.Status}}  {{.Ports}}'

echo
echo "=== hardening flags ==="
$DOCKER inspect --type container "$NAME" | python3 -c '
import json,sys
c=json.load(sys.stdin)[0]; h=c["HostConfig"]
print("  user            :", c["Config"].get("User"))
print("  read-only rootfs:", h.get("ReadonlyRootfs"))
print("  cap_drop        :", h.get("CapDrop"))
print("  security_opt    :", h.get("SecurityOpt"))
print("  privileged      :", h.get("Privileged"))
print("  memory limit    :", h.get("Memory"))
print("  cpu limit       :", h.get("NanoCpus"))
print("  pids limit      :", h.get("PidsLimit"))
print("  networks        :", list(c["NetworkSettings"]["Networks"]))
'

echo
echo "=== mounts (model must be rw=false) ==="
$DOCKER inspect --type container "$NAME" --format '{{range .Mounts}}  {{.Destination}}  rw={{.RW}}  {{.Source}}
{{end}}'

echo "=== no-new-privileges ==="
$DOCKER exec "$NAME" grep NoNewPrivs /proc/1/status

echo "=== root filesystem write (must fail) ==="
$DOCKER exec "$NAME" sh -c 'touch /should_fail 2>/dev/null && echo "WRITABLE (BAD)" || echo "read-only (good)"'

echo "=== /tmp write (must succeed) ==="
$DOCKER exec "$NAME" sh -c 'touch /tmp/ok && echo "tmpfs writable (good)"'

echo "=== outbound internet from the internal network (must fail) ==="
$DOCKER run --rm --network llm-setup_ollama_net busybox \
  sh -c 'wget -T 4 -q -O- https://example.com >/dev/null 2>&1 && echo "OUTBOUND OK (BAD)" || echo "no outbound (good)"'

echo "=== published listener (must be 127.0.0.1 only) ==="
ss -ltnp 2>/dev/null | grep 1337 || echo "  nothing listening on 1337"

echo "=== model list through the loopback API ==="
curl -fsS --max-time 10 "$API/api/tags" | python3 -c '
import json,sys
for m in json.load(sys.stdin)["models"]:
    d=m["details"]
    print("  {}  {}  {}  {:.1f} GB".format(m["name"], d["parameter_size"], d["quantization_level"], m["size"]/1e9))
'

echo "=== inference ==="
curl -fsS --max-time 900 "$API/api/generate" -d '{
  "model": "inkling-uncensored",
  "prompt": "Reply with exactly: sandbox online",
  "stream": false,
  "options": {"num_predict": 24, "temperature": 0}
}' | python3 -c '
import json,sys
r=json.load(sys.stdin)
print("  response:", (r.get("response") or "")[:160])
print("  eval: {} tokens in {:.1f}s".format(r.get("eval_count"), r.get("eval_duration",0)/1e9))
'
